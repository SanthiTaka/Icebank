package com.iceibank.agencia.services;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;
import com.iceibank.agencia.model.MensagemCredito;

/**
 * Regra de negócio da transferência (local ou entre agências via RabbitMQ),
 * extraída do controller no Sprint 3 para ser reaproveitada tanto por
 * POST /transferencias quanto pela sincronização offline-first
 * (POST /contas/{id}/sincronizar com tipo TRANSFERENCIA).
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

        static Resultado ok(String mensagem) {
            Map<String, Object> corpo = new LinkedHashMap<>();
            corpo.put("mensagem", mensagem);
            return new Resultado(HttpStatus.OK, corpo);
        }
    }

    private final ContasService contasService;
    private final RelogioVetorial relogioVetorial;
    private final RegistroEventos registroEventos;
    private final MensageriaService mensageriaService;

    public TransferenciasService(
            ContasService contasService,
            RelogioVetorial relogioVetorial,
            RegistroEventos registroEventos,
            MensageriaService mensageriaService
    ) {
        this.contasService = contasService;
        this.relogioVetorial = relogioVetorial;
        this.registroEventos = registroEventos;
        this.mensageriaService = mensageriaService;
    }

    public Resultado transferir(Long origem, Long destino, double valor)
            throws IOException {

        if (valor <= 0) {
            return Resultado.erro(
                    HttpStatus.BAD_REQUEST,
                    "O valor da transferência deve ser maior que zero"
            );
        }

        if (origem.equals(destino)) {
            return Resultado.erro(
                    HttpStatus.BAD_REQUEST,
                    "As contas de origem e destino devem ser diferentes"
            );
        }

        int agenciaAtual = contasService.getIdAgencia();
        int agenciaDestino =
                AgenciaConfig.agenciaResponsavel(destino.intValue());

        if (!contasService.pertenceAEstaAgencia(origem)) {
            return Resultado.erro(
                    HttpStatus.BAD_REQUEST,
                    "A conta de origem não pertence a esta agência"
            );
        }

        if (contasService.buscar(origem) == null) {
            return Resultado.erro(
                    HttpStatus.NOT_FOUND,
                    "Conta de origem não encontrada"
            );
        }

        // =====================================================
        // TRANSFERÊNCIA LOCAL
        // =====================================================

        if (agenciaDestino == agenciaAtual) {

            Conta contaDestino = contasService.buscar(destino);

            if (contaDestino == null) {
                return Resultado.erro(
                        HttpStatus.NOT_FOUND,
                        "Conta de destino não encontrada"
                );
            }

            // checagem de saldo + débito atômicos
            Conta contaOrigem = contasService.sacar(origem, valor);

            if (contaOrigem == null) {
                return Resultado.erro(
                        HttpStatus.BAD_REQUEST,
                        "Saldo insuficiente"
                );
            }

            int[] vetorDebito = relogioVetorial.eventoLocal();

            contaOrigem.registrarTransacao(
                    "TRANSFERENCIA_DEBITO",
                    valor,
                    vetorDebito
            );

            registroEventos.registrar(
                    "TRANSFERENCIA_DEBITO",
                    vetorDebito,
                    Map.of(
                            "idOrigem", origem,
                            "idDestino", destino,
                            "valor", valor,
                            "saldoOrigem", contaOrigem.getSaldo()
                    )
            );

            contasService.depositar(destino, valor);

            int[] vetorCredito = relogioVetorial.eventoLocal();

            contaDestino.registrarTransacao(
                    "TRANSFERENCIA_CREDITO",
                    valor,
                    vetorCredito
            );

            registroEventos.registrar(
                    "TRANSFERENCIA_CREDITO",
                    vetorCredito,
                    Map.of(
                            "idOrigem", origem,
                            "idDestino", destino,
                            "valor", valor,
                            "saldoDestino", contaDestino.getSaldo()
                    )
            );

            return Resultado.ok("Transferência concluída (mesma agência).");
        }

        // =====================================================
        // TRANSFERÊNCIA ENTRE AGÊNCIAS (RabbitMQ - Sprint 2)
        // =====================================================

        Conta contaOrigem = contasService.sacar(origem, valor);

        if (contaOrigem == null) {
            return Resultado.erro(
                    HttpStatus.BAD_REQUEST,
                    "Saldo insuficiente"
            );
        }

        int[] vetorDebito = relogioVetorial.eventoLocal();

        contaOrigem.registrarTransacao(
                "TRANSFERENCIA_DEBITO",
                valor,
                vetorDebito
        );

        registroEventos.registrar(
                "TRANSFERENCIA_DEBITO",
                vetorDebito,
                Map.of(
                        "idOrigem", origem,
                        "idDestino", destino,
                        "valor", valor,
                        "agenciaDestino", agenciaDestino,
                        "saldoOrigem", contaOrigem.getSaldo()
                )
        );

        int[] vetorEnvio = relogioVetorial.aoEnviar();

        MensagemCredito mensagem = new MensagemCredito(
                destino,
                valor,
                vetorEnvio,
                agenciaAtual
        );

        try {
            mensageriaService.publicarCredito(agenciaDestino, mensagem);

            registroEventos.registrar(
                    "TRANSFERENCIA_PUBLICADA",
                    vetorEnvio,
                    Map.of(
                            "idOrigem", origem,
                            "idDestino", destino,
                            "valor", valor,
                            "agenciaDestino", agenciaDestino
                    )
            );

            return Resultado.ok(
                    "Transferência publicada para a agência de destino (entrega assíncrona)."
            );

        } catch (Exception e) {

            // Limitação conhecida (Sprint 4): o débito não é revertido.
            int[] vetorFalha = relogioVetorial.eventoLocal();

            registroEventos.registrar(
                    "PUBLICACAO_RABBITMQ_FALHOU",
                    vetorFalha,
                    Map.of(
                            "idOrigem", origem,
                            "idDestino", destino,
                            "valor", valor,
                            "erro",
                            e.getMessage() == null
                                    ? "Erro ao publicar mensagem"
                                    : e.getMessage()
                    )
            );

            return Resultado.erro(
                    HttpStatus.BAD_GATEWAY,
                    "Falha ao publicar transferência no RabbitMQ"
            );
        }
    }
}
