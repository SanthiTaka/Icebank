package com.iceibank.agencia.services;

import java.time.Duration;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;

/**
 * Regra de negócio da transferência, usada por POST /transferencias e pela
 * sincronização offline-first (POST /contas/{id}/sincronizar).
 *
 * Sprint 4: TODA transferência passa pelo Two-Phase Commit. Até o Sprint 3 a
 * agência de origem debitava e depois publicava o crédito no RabbitMQ; se a
 * agência caísse entre os dois passos, o dinheiro sumia. Agora:
 * - qualquer agência recebe o pedido do cliente;
 * - quem COORDENA o 2PC é sempre a líder eleita pelo Bully. Se esta agência
 *   não é a líder, encaminha o pedido para ela (POST /2pc/coordenar);
 * - o cliente recebe 200 (COMMIT), 422 (ABORT, com os motivos) ou 503 (sem
 *   líder ou coordenador inacessível: nada foi aplicado, ou o 2PC resolve
 *   sozinho na recuperação).
 */
@Service
public class TransferenciasService {

    /** Resultado HTTP de uma operação: status + corpo JSON. */
    public record Resultado(HttpStatus status, Map<String, Object> corpo) {

        static Resultado erro(HttpStatus status, String mensagem) {
            Map<String, Object> corpo = new LinkedHashMap<>();
            corpo.put("erro", mensagem);
            return new Resultado(status, corpo);
        }
    }

    /* espera da agência que encaminha: as duas fases cabem com folga */
    private static final Duration TIMEOUT_ENCAMINHAMENTO = Duration.ofSeconds(15);

    private final int idAgencia;
    private final BullyService bully;
    private final Coordenador2PC coordenador;
    private final ClienteInterno clienteInterno;

    public TransferenciasService(
            @Value("${server.port:4093}") int porta,
            BullyService bully,
            Coordenador2PC coordenador,
            ClienteInterno clienteInterno
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.bully = bully;
        this.coordenador = coordenador;
        this.clienteInterno = clienteInterno;
    }

    /** Pedido vindo de um cliente (frontend, app ou PowerShell). */
    public Resultado transferir(Long origem, Long destino, double valor) {

        if (valor <= 0) {
            return Resultado.erro(HttpStatus.BAD_REQUEST, "O valor da transferência deve ser maior que zero.");
        }
        if (origem.equals(destino)) {
            return Resultado.erro(HttpStatus.BAD_REQUEST, "As contas de origem e destino devem ser diferentes.");
        }

        Integer lider = bully.obterLiderAtual();
        if (lider == null) {
            return Resultado.erro(HttpStatus.SERVICE_UNAVAILABLE, "Sem líder eleito no momento. Tente novamente.");
        }

        if (lider == idAgencia) {
            return coordenarAqui(origem, destino, valor);
        }

        // não sou a líder: encaminho o pedido para ela coordenar
        try {
            Map<String, Object> corpo = new LinkedHashMap<>();
            corpo.put("idOrigem", origem);
            corpo.put("idDestino", destino);
            corpo.put("valor", valor);
            ClienteInterno.Resposta resposta = clienteInterno.post(
                    AgenciaConfig.urlDe(lider) + "/2pc/coordenar", corpo, TIMEOUT_ENCAMINHAMENTO);
            HttpStatus status = HttpStatus.resolve(resposta.status());
            return new Resultado(status == null ? HttpStatus.BAD_GATEWAY : status, new LinkedHashMap<>(resposta.corpo()));
        } catch (Exception erro) {
            return Resultado.erro(HttpStatus.SERVICE_UNAVAILABLE,
                    "Coordenador indisponível. Nada foi aplicado ou o 2PC resolverá sozinho; consulte o saldo e tente novamente.");
        }
    }

    /** Rota interna POST /2pc/coordenar: outra agência pede para esta líder coordenar. */
    public Resultado coordenarComoLider(Long origem, Long destino, double valor) {
        Integer lider = bully.obterLiderAtual();
        if (lider == null || lider != idAgencia) {
            return Resultado.erro(HttpStatus.CONFLICT, "Esta agência não é a líder.");
        }
        return coordenarAqui(origem, destino, valor);
    }

    private Resultado coordenarAqui(Long origem, Long destino, double valor) {
        Map<String, Object> resumo = coordenador.coordenar(origem, destino, valor);
        HttpStatus status = "COMMIT".equals(resumo.get("resultado"))
                ? HttpStatus.OK
                : HttpStatus.UNPROCESSABLE_ENTITY;
        return new Resultado(status, resumo);
    }
}
