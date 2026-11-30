package com.iceibank.agencia.services;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Deque;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Service;

import com.fasterxml.jackson.databind.ObjectMapper;
import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.config.AgenciaConfig.Agencia;
import com.iceibank.agencia.model.BullyMensagem;

/**
 * Eleição de líder pelo algoritmo de Bully (Garcia-Molina, 1982).
 *
 * Regras:
 * 1. Quem inicia a eleição envia ELEICAO para todas as agências de ID maior.
 * 2. Se nenhuma responder dentro do timeout, ela vence e anuncia COORDENADOR
 *    para todas as outras.
 * 3. Se alguma maior responder (HTTP 200 = "OK"), quem perguntou só espera:
 *    a maior conduz a própria eleição e anunciará o resultado.
 * 4. Quem recebe ELEICAO de alguém menor responde 200 e inicia a sua própria
 *    eleição, pois também é candidata.
 *
 * O estado compartilhado (liderAtual) é acessado por threads HTTP do Tomcat e
 * pelas threads de eleição, por isso os acessos são synchronized.
 */
@Service
public class BullyService {

    private final int idAgencia;
    private final int timeoutMs;
    private final long intervaloHeartbeatMs;
    private final RelogioVetorial relogio;
    private final RegistroEventos registro;
    private final ObjectMapper objectMapper;
    private final HttpClient httpClient;

    /*
     * Threads para rodar eleições fora da thread HTTP: assim /bully/eleicao
     * responde 200 na hora (o "OK" do algoritmo) e a eleição própria
     * continua em paralelo.
     */
    private final ExecutorService executorEleicoes =
            Executors.newCachedThreadPool(runnable -> {
                Thread thread = new Thread(runnable, "bully-eleicao");
                thread.setDaemon(true);
                return thread;
            });

    /* Thread única do heartbeat periódico. */
    private final ScheduledExecutorService agendadorHeartbeat =
            Executors.newSingleThreadScheduledExecutor(runnable -> {
                Thread thread = new Thread(runnable, "bully-heartbeat");
                thread.setDaemon(true);
                return thread;
            });

    private final AtomicBoolean eleicaoEmAndamento =
            new AtomicBoolean(false);

    private Integer liderAtual = null;

    /*
     * Funcionalidade adicional (Sprint 3): últimas trocas de liderança vistas
     * por esta agência, expostas em GET /bully/status para o app.
     */
    private static final int TAMANHO_HISTORICO = 20;
    private final Deque<Map<String, Object>> historicoLideres =
            new ArrayDeque<>();

    public BullyService(
            @Value("${server.port:4093}") int porta,
            RelogioVetorial relogio,
            RegistroEventos registro,
            ObjectMapper objectMapper,
            @Value("${bully.timeout-ms:1000}") int timeoutMs,
            @Value("${bully.heartbeat-ms:3000}") long intervaloHeartbeatMs
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.timeoutMs = timeoutMs;
        this.intervaloHeartbeatMs = intervaloHeartbeatMs;
        this.relogio = relogio;
        this.registro = registro;
        this.objectMapper = objectMapper;
        this.httpClient = HttpClient.newBuilder()
                .version(HttpClient.Version.HTTP_1_1)
                .connectTimeout(Duration.ofMillis(timeoutMs))
                .build();
    }

    // =====================================================
    // Ciclo de vida
    // =====================================================

    @EventListener(ApplicationReadyEvent.class)
    public void aoSubir() {
        System.out.println(
                "[BULLY] Agência " + idAgencia
                        + " no ar. Iniciando eleição para descobrir a líder..."
        );
        dispararEleicaoAssincrona();
        iniciarHeartbeat();
    }

    // =====================================================
    // Heartbeat e failover
    // =====================================================

    public void iniciarHeartbeat() {
        System.out.println(
                "[BULLY] Heartbeat a cada " + intervaloHeartbeatMs
                        + " ms (timeout " + timeoutMs + " ms)."
        );
        agendadorHeartbeat.scheduleWithFixedDelay(
                this::verificarLiderComSeguranca,
                intervaloHeartbeatMs,
                intervaloHeartbeatMs,
                TimeUnit.MILLISECONDS
        );
    }

    private void verificarLiderComSeguranca() {
        // uma exceção não tratada cancelaria o agendamento para sempre
        try {
            verificarLider();
        } catch (Exception erro) {
            System.err.println("[BULLY] Erro no heartbeat: " + erro.getMessage());
        }
    }

    /**
     * Executado periodicamente: se não há líder conhecida, inicia eleição;
     * se a líder é outra agência, pergunta se ela continua viva. Se ela não
     * responder dentro do timeout, esquece a líder e inicia nova eleição.
     */
    public void verificarLider() {

        Integer lider = obterLiderAtual();

        if (lider == null) {
            iniciarEleicao();
            return;
        }

        if (lider == idAgencia) {
            return; // eu sou a líder, nada a verificar
        }

        Agencia agenciaLider = AgenciaConfig.AGENCIAS.get(lider);

        try {
            enviarGet(agenciaLider.url() + "/bully/lider");
        } catch (Exception erro) {

            int[] vetor = relogio.eventoLocal();
            registrar(
                    "LIDER_NAO_RESPONDEU",
                    vetor,
                    Map.of(
                            "liderAtual", lider,
                            "agencia", idAgencia
                    )
            );

            System.out.println(
                    "[BULLY] Líder " + lider
                            + " não respondeu ao heartbeat. Nova eleição!"
            );

            esquecerLiderSeAindaFor(lider);
            iniciarEleicao();
        }
    }

    // =====================================================
    // Estado
    // =====================================================

    public int obterIdAgencia() {
        return idAgencia;
    }

    public synchronized Integer obterLiderAtual() {
        return liderAtual;
    }

    private synchronized void definirLider(Integer novoLider) {
        if (!Objects.equals(liderAtual, novoLider)) {
            registrarTroca(liderAtual, novoLider);
        }
        liderAtual = novoLider;
    }

    private void registrarTroca(Integer anterior, Integer novo) {
        Map<String, Object> troca = new LinkedHashMap<>();
        troca.put("horario", Instant.now().toString());
        troca.put("de", anterior);
        troca.put("para", novo);
        historicoLideres.addFirst(troca);
        while (historicoLideres.size() > TAMANHO_HISTORICO) {
            historicoLideres.removeLast();
        }
    }

    /** Trocas de liderança mais recentes primeiro (null = sem líder). */
    public synchronized List<Map<String, Object>> obterHistorico() {
        return new ArrayList<>(historicoLideres);
    }

    public boolean eleicaoEmAndamento() {
        return eleicaoEmAndamento.get();
    }

    /*
     * Só apaga se a líder ainda for a mesma que falhou: um anúncio de
     * coordenador pode ter chegado enquanto o heartbeat esperava o timeout.
     */
    private synchronized void esquecerLiderSeAindaFor(Integer liderQueFalhou) {
        if (liderQueFalhou.equals(liderAtual)) {
            registrarTroca(liderAtual, null);
            liderAtual = null;
        }
    }

    // =====================================================
    // Eleição
    // =====================================================

    public void dispararEleicaoAssincrona() {
        executorEleicoes.submit(this::iniciarEleicao);
    }

    public void iniciarEleicao() {

        // evita duas eleições simultâneas iniciadas por esta mesma agência
        if (!eleicaoEmAndamento.compareAndSet(false, true)) {
            return;
        }

        boolean alguemRespondeu = false;

        try {
            int[] vetor = relogio.eventoLocal();
            registrar(
                    "ELEICAO_INICIADA",
                    vetor,
                    Map.of("idAgencia", idAgencia)
            );

            for (Agencia agencia : agenciasComIdMaior()) {

                int[] vetorEnvio = relogio.aoEnviar();

                try {
                    enviarPost(
                            agencia.url() + "/bully/eleicao",
                            new BullyMensagem(idAgencia, null, vetorEnvio)
                    );
                    alguemRespondeu = true;
                    System.out.println(
                            "[BULLY] Agência " + agencia.id()
                                    + " respondeu OK: ela conduz a eleição."
                    );
                } catch (Exception erro) {
                    // agência fora do ar ou não respondeu a tempo
                    System.out.println(
                            "[BULLY] Agência " + agencia.id()
                                    + " não respondeu à eleição."
                    );
                }
            }
        } finally {
            eleicaoEmAndamento.set(false);
        }

        if (!alguemRespondeu) {
            tornarMeLider();
        }
        // Se alguém maior respondeu, é ela quem vai anunciar o resultado via
        // /bully/coordenador. Se ela cair antes de anunciar, liderAtual
        // continua sem líder e o heartbeat dispara uma nova eleição.
    }

    private void tornarMeLider() {

        definirLider(idAgencia);

        int[] vetor = relogio.eventoLocal();
        registrar(
                "TORNOU_LIDER",
                vetor,
                Map.of("idAgencia", idAgencia)
        );

        System.out.println(
                "[BULLY] Agência " + idAgencia + " tornou-se a LÍDER."
        );

        for (Agencia agencia : AgenciaConfig.AGENCIAS) {

            if (agencia.id() == idAgencia) {
                continue;
            }

            int[] vetorEnvio = relogio.aoEnviar();

            try {
                enviarPost(
                        agencia.url() + "/bully/coordenador",
                        new BullyMensagem(null, idAgencia, vetorEnvio)
                );
            } catch (Exception erro) {
                // fora do ar: vai descobrir a líder quando voltar e eleger
                System.out.println(
                        "[BULLY] Não foi possível anunciar a liderança para a Agência "
                                + agencia.id()
                );
            }
        }
    }

    /**
     * Chamado quando chega POST /bully/eleicao de uma agência de ID menor.
     * O 200 da rota é o "OK" implícito; em seguida esta agência inicia a sua
     * própria eleição, porque também é candidata.
     */
    public void receberEleicao(Integer origemId, int[] vetorRecebido) {

        int[] vetor = relogio.aoReceber(vetorRecebido);

        registrar(
                "ELEICAO_RECEBIDA",
                vetor,
                Map.of(
                        "de", origemId,
                        "minhaId", idAgencia
                )
        );

        dispararEleicaoAssincrona();
    }

    /**
     * Chamado quando chega POST /bully/coordenador.
     *
     * Se o anúncio vier de uma agência de ID MENOR que o meu, ele não pode
     * valer: eu estou viva e tenho prioridade. Pelo Bully, eu "atropelo"
     * (bully) iniciando uma eleição, que vou vencer. Isso acontece, por
     * exemplo, na tempestade de eleições da subida, quando a Agência 0 se
     * declara líder antes da 2 terminar de subir.
     */
    public void receberCoordenador(Integer liderId, int[] vetorRecebido) {

        int[] vetor = relogio.aoReceber(vetorRecebido);

        if (liderId < idAgencia) {
            registrar(
                    "LIDER_ANUNCIADO_RECUSADO",
                    vetor,
                    Map.of(
                            "liderId", liderId,
                            "agencia", idAgencia
                    )
            );
            dispararEleicaoAssincrona();
            return;
        }

        definirLider(liderId);

        registrar(
                "LIDER_ANUNCIADO",
                vetor,
                Map.of(
                        "liderId", liderId,
                        "agencia", idAgencia
                )
        );

        System.out.println(
                "[BULLY] Agência " + idAgencia
                        + " reconheceu a Agência " + liderId + " como líder."
        );
    }

    // =====================================================
    // Auxiliares
    // =====================================================

    private List<Agencia> agenciasComIdMaior() {
        return AgenciaConfig.AGENCIAS.stream()
                .filter(agencia -> agencia.id() > idAgencia)
                .toList();
    }

    private void enviarPost(String url, BullyMensagem mensagem)
            throws IOException, InterruptedException {

        String json = objectMapper.writeValueAsString(mensagem);

        HttpRequest requisicao = HttpRequest.newBuilder()
                .uri(URI.create(url))
                .timeout(Duration.ofMillis(timeoutMs))
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(json))
                .build();

        HttpResponse<String> resposta = httpClient.send(
                requisicao,
                HttpResponse.BodyHandlers.ofString()
        );

        if (resposta.statusCode() < 200 || resposta.statusCode() >= 300) {
            throw new IOException("Resposta HTTP " + resposta.statusCode());
        }
    }

    private void enviarGet(String url)
            throws IOException, InterruptedException {

        HttpRequest requisicao = HttpRequest.newBuilder()
                .uri(URI.create(url))
                .timeout(Duration.ofMillis(timeoutMs))
                .GET()
                .build();

        HttpResponse<String> resposta = httpClient.send(
                requisicao,
                HttpResponse.BodyHandlers.ofString()
        );

        if (resposta.statusCode() < 200 || resposta.statusCode() >= 300) {
            throw new IOException("Resposta HTTP " + resposta.statusCode());
        }
    }

    private void registrar(
            String tipo,
            int[] vetor,
            Map<String, Object> detalhes
    ) {
        try {
            registro.registrar(tipo, vetor, detalhes);
        } catch (IOException erro) {
            System.err.println(
                    "[BULLY] Erro ao registrar evento: " + erro.getMessage()
            );
        }
    }
}
