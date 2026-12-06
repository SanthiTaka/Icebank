package com.iceibank.agencia.services;

import java.io.IOException;
import java.net.URI;
import java.time.Duration;
import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Coordenacao;
import com.iceibank.agencia.model.ParticipanteTx;

import software.amazon.awssdk.http.urlconnection.UrlConnectionHttpClient;
import software.amazon.awssdk.regions.Region;
import software.amazon.awssdk.services.sns.SnsClient;
import software.amazon.awssdk.services.sns.SnsClientBuilder;
import software.amazon.awssdk.services.sns.model.PublishRequest;

/**
 * Sprint 4 - Parte F (nuvem local): publica, num tópico SNS do LocalStack, o
 * resultado de cada transferência decidida. A coordenadora chama
 * publicarDecisao() logo depois de gravar a decisão.
 *
 * É uma notificação "melhor esforço", FORA do caminho crítico do 2PC:
 * - roda numa thread separada, então o coordenador não espera a nuvem;
 * - tem prazo curto (2 s no total, contando as novas tentativas do SDK);
 * - qualquer erro vira só um evento NUVEM_PUBLICACAO_FALHOU no log.
 * Se o LocalStack estiver fora do ar, a transferência conclui do mesmo jeito;
 * só o comprovante deixa de ser gerado.
 *
 * Só fica ativo se SNS_TOPIC_ARN estiver definido. O endpoint vem de
 * AWS_ENDPOINT_URL (no compose, http://localstack:4566); sem ele, o SDK usaria
 * a AWS real.
 */
@Component
public class EventosNuvem {

    private static final Duration PRAZO = Duration.ofSeconds(2);

    private final int idAgencia;
    private final String topico = System.getenv().getOrDefault("SNS_TOPIC_ARN", "");
    private final SnsClient cliente;
    private final RelogioVetorial relogio;
    private final RegistroEventos registro;
    private final ObjectMapper mapper = new ObjectMapper();

    /* Para o GET /saude: resultado da última tentativa de publicação. */
    private volatile String ultimaPublicacao; // null, "OK" ou "FALHOU"
    private volatile String ultimaPublicacaoEm;

    private final ExecutorService publicador = Executors.newSingleThreadExecutor(r -> {
        Thread t = new Thread(r, "nuvem-sns");
        t.setDaemon(true);
        return t;
    });

    public EventosNuvem(
            @Value("${server.port:4093}") int porta,
            RelogioVetorial relogio,
            RegistroEventos registro
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.relogio = relogio;
        this.registro = registro;
        this.cliente = topico.isBlank() ? null : criarCliente();
        System.out.println(topico.isBlank()
                ? "[NUVEM] SNS_TOPIC_ARN vazio: comprovantes na nuvem desativados."
                : "[NUVEM] Publicando decisões no tópico " + topico);
    }

    private static SnsClient criarCliente() {
        SnsClientBuilder builder = SnsClient.builder()
                .region(Region.of(System.getenv().getOrDefault("AWS_REGION", "us-east-1")))
                .httpClientBuilder(UrlConnectionHttpClient.builder()
                        .connectionTimeout(Duration.ofSeconds(1))
                        .socketTimeout(PRAZO))
                .overrideConfiguration(c -> c
                        .apiCallTimeout(PRAZO)
                        .apiCallAttemptTimeout(PRAZO));
        String endpoint = System.getenv("AWS_ENDPOINT_URL");
        if (endpoint != null && !endpoint.isBlank()) {
            builder.endpointOverride(URI.create(endpoint));
        }
        return builder.build();
    }

    public void publicarDecisao(Coordenacao coord) {
        if (cliente == null) {
            return;
        }

        ParticipanteTx debito = coord.participantes.stream()
                .filter(p -> "DEBITO".equals(p.operacao.tipo)).findFirst().orElseThrow();
        ParticipanteTx credito = coord.participantes.stream()
                .filter(p -> "CREDITO".equals(p.operacao.tipo)).findFirst().orElseThrow();

        Map<String, Object> evento = new LinkedHashMap<>();
        evento.put("txId", coord.txId);
        evento.put("resultado", coord.decisao); // COMMIT ou ABORT
        evento.put("idOrigem", debito.operacao.idConta);
        evento.put("idDestino", credito.operacao.idConta);
        evento.put("valor", debito.operacao.valor);
        evento.put("coordenador", idAgencia);
        evento.put("decididaEm", Instant.now().toString());

        publicador.submit(() -> {
            try {
                cliente.publish(PublishRequest.builder()
                        .topicArn(topico)
                        .message(mapper.writeValueAsString(evento))
                        .build());
                anotar("OK");
                registrar("NUVEM_EVENTO_PUBLICADO", Map.of("txId", coord.txId));
            } catch (Exception erro) {
                anotar("FALHOU");
                registrar("NUVEM_PUBLICACAO_FALHOU",
                        Map.of("txId", coord.txId, "erro", erro.getClass().getSimpleName()));
            }
        });
    }

    private void anotar(String resultado) {
        ultimaPublicacao = resultado;
        ultimaPublicacaoEm = Instant.now().toString();
    }

    public boolean ativa() {
        return cliente != null;
    }

    public String ultimaPublicacao() {
        return ultimaPublicacao;
    }

    public String ultimaPublicacaoEm() {
        return ultimaPublicacaoEm;
    }

    private void registrar(String tipo, Map<String, Object> detalhes) {
        try {
            registro.registrar(tipo, relogio.eventoLocal(), detalhes);
        } catch (IOException erro) {
            System.err.println("[NUVEM] Erro ao registrar evento: " + erro.getMessage());
        }
    }
}
