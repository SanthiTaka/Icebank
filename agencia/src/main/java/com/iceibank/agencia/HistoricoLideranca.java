package com.iceibank.agencia;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.time.Instant;
import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.Set;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;

/**
 * Sprint 3 - Parte C: reconstrói o histórico de lideranças a partir dos logs
 * .jsonl das 3 agências (equivalente ao historico-lideranca.js do roteiro).
 *
 * Execução (a partir da pasta agencia/ ou da raiz do repositório):
 *   - VS Code: botão "Run" em cima do método main; ou
 *   - .\mvnw.cmd -q compile exec:java "-Dexec.mainClass=com.iceibank.agencia.HistoricoLideranca"
 */
public class HistoricoLideranca {

    private static final Set<String> TIPOS_BULLY = Set.of(
            "ELEICAO_INICIADA",
            "ELEICAO_RECEBIDA",
            "TORNOU_LIDER",
            "LIDER_ANUNCIADO",
            "LIDER_ANUNCIADO_RECUSADO",
            "LIDER_NAO_RESPONDEU"
    );

    public static void main(String[] args) throws IOException {

        List<Path> pastas = java.util.stream.Stream.of(
                // Sprint 4: DATA_DIR permite ler logs copiados dos volumes
                Paths.get(System.getenv().getOrDefault("DATA_DIR", "data")),
                Paths.get("data"),
                Paths.get("agencia", "data")
        ).distinct().toList();

        ObjectMapper objectMapper = new ObjectMapper();
        List<Map<String, Object>> eventos = new ArrayList<>();

        for (Path pasta : pastas) {

            if (!Files.isDirectory(pasta)) {
                continue;
            }

            try (var arquivos = Files.list(pasta)) {
                for (Path arquivo : arquivos
                        .filter(a -> a.toString().endsWith(".jsonl"))
                        .toList()) {

                    for (String linha : Files.readAllLines(arquivo)) {

                        if (linha.isBlank()) {
                            continue;
                        }

                        Map<String, Object> evento = objectMapper.readValue(
                                linha,
                                new TypeReference<Map<String, Object>>() {}
                        );

                        if (TIPOS_BULLY.contains(String.valueOf(evento.get("tipo")))) {
                            eventos.add(evento);
                        }
                    }
                }
            }
        }

        if (eventos.isEmpty()) {
            System.out.println(
                    "Nenhum evento de eleição encontrado. Suba as agências e rode de novo."
            );
            return;
        }

        eventos.sort(Comparator.comparing(
                e -> Instant.parse(String.valueOf(e.get("horaParede")))
        ));

        System.out.println("=== Histórico de eventos de eleição ===");
        for (Map<String, Object> evento : eventos) {
            System.out.println(
                    "(" + evento.get("horaParede") + ") ["
                            + evento.get("agencia") + "] "
                            + evento.get("tipo") + " "
                            + evento.get("detalhes")
                            + " vetor=" + evento.get("timestampVetorial")
            );
        }

        System.out.println();
        System.out.println("=== Linha do tempo de líderes ===");

        Object liderAnterior = null;
        int declaracoes = 0;
        int trocas = 0;

        for (Map<String, Object> evento : eventos) {

            if (!"TORNOU_LIDER".equals(evento.get("tipo"))) {
                continue;
            }

            @SuppressWarnings("unchecked")
            Map<String, Object> detalhes =
                    (Map<String, Object>) evento.get("detalhes");

            Object lider = detalhes.get("idAgencia");
            declaracoes++;

            if (!lider.equals(liderAnterior)) {
                trocas++;
            }

            System.out.println(
                    "A partir de " + evento.get("horaParede")
                            + ": Agência " + lider + " é a líder"
            );

            liderAnterior = lider;
        }

        long quedasDetectadas = eventos.stream()
                .filter(e -> "LIDER_NAO_RESPONDEU".equals(e.get("tipo")))
                .count();

        System.out.println();
        System.out.println("=== Resumo ===");
        System.out.println("Declarações TORNOU_LIDER: " + declaracoes);
        System.out.println("Trocas de líder (líder diferente da anterior): " + trocas);
        System.out.println("Detecções de queda (LIDER_NAO_RESPONDEU): " + quedasDetectadas);
        System.out.println("Líder mais recente: Agência " + liderAnterior);
    }
}
