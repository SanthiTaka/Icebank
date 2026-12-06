package com.iceibank.agencia.services;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;

import com.iceibank.agencia.config.AgenciaConfig;

/**
 * Sprint 4 - Parte B: injeção de falhas para os testes da Parte D.
 *
 * Derruba o processo num ponto exato do protocolo quando a variável
 * FALHA_2PC tem o nome desse ponto, UMA única vez: um arquivo marcador no
 * volume impede que a agência caia de novo toda vez que o Docker a reiniciar
 * (o que causaria um loop de quedas).
 *
 * Para repetir um cenário, apague o marcador:
 *   docker compose exec agencia-0 sh -c "rm -f /dados/falha-*"
 *
 * Usa Runtime.halt(1) e não System.exit(1): halt encerra na hora, sem rodar
 * o desligamento organizado do Spring, que é o que acontece numa queda de
 * verdade. O código de saída 1 faz o restart: on-failure reiniciar o container.
 */
public final class FalhasInjetadas {

    private FalhasInjetadas() {
    }

    public static void falhar(String ponto) {
        String configurado = System.getenv("FALHA_2PC");
        if (configurado == null || !configurado.equals(ponto)) {
            return;
        }
        String idAgencia = System.getenv().getOrDefault("AGENCIA_ID", "0");
        Path marcador = AgenciaConfig.DATA_DIR.resolve("falha-" + idAgencia + "-" + ponto + ".consumida");
        if (Files.exists(marcador)) {
            return;
        }
        try {
            Files.writeString(marcador, Instant.now().toString());
        } catch (IOException erro) {
            System.err.println("[FALHA INJETADA] não consegui gravar o marcador: " + erro.getMessage());
        }
        System.err.println("[FALHA INJETADA] " + ponto + ": derrubando a agência " + idAgencia + " agora");
        System.err.flush();
        Runtime.getRuntime().halt(1);
    }
}
