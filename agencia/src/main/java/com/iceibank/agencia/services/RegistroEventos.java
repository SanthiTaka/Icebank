package com.iceibank.agencia.services;

import java.io.FileWriter;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.Instant;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

@Component
public class RegistroEventos {

    private final String nomeAgencia;
    private final Path caminhoArquivo;

    public RegistroEventos(
            @Value("${server.port:4093}") int porta
    ) throws IOException {

        int agencia = porta - com.iceibank.agencia.config.AgenciaConfig.PORTA_BASE;

        this.nomeAgencia = "agencia-" + agencia;

        // Sprint 4: a pasta vem de DATA_DIR (em containers, o volume /dados)
        Path pastaDados = com.iceibank.agencia.config.AgenciaConfig.DATA_DIR;

        Files.createDirectories(pastaDados);

        this.caminhoArquivo = pastaDados.resolve(
                "eventos-" + nomeAgencia + ".jsonl"
        );
    }

    public synchronized Map<String, Object> registrar(
            String tipo,
            int[] timestampVetorial,
            Map<String, Object> detalhes
    ) throws IOException {

        Map<String, Object> evento = new LinkedHashMap<>();

        evento.put("agencia", nomeAgencia);
        evento.put("tipo", tipo);
        evento.put("timestampVetorial", timestampVetorial.clone());
        evento.put("horaParede", Instant.now().toString());
        evento.put("detalhes", detalhes);

        String linha = paraJson(evento);

        try (FileWriter writer = new FileWriter(
                caminhoArquivo.toFile(),
                true
        )) {
            writer.write(linha);
            writer.write(System.lineSeparator());
        }

        System.out.println(
                "[Vetor " + Arrays.toString(timestampVetorial) + "] "
                + tipo + " " + detalhes
        );

        return evento;
    }

    @SuppressWarnings("unchecked")
    private String paraJson(Object valor) {

        if (valor == null) {
            return "null";
        }

        if (valor instanceof Map) {

            StringBuilder sb = new StringBuilder("{");

            Map<String, Object> mapa =
                    (Map<String, Object>) valor;

            boolean primeiro = true;

            for (Map.Entry<String, Object> entrada : mapa.entrySet()) {

                if (!primeiro) {
                    sb.append(",");
                }

                sb.append("\"")
                        .append(entrada.getKey())
                        .append("\":");

                sb.append(paraJson(entrada.getValue()));

                primeiro = false;
            }

            sb.append("}");

            return sb.toString();
        }

        if (valor instanceof int[]) {

            int[] vetor = (int[]) valor;

            StringBuilder sb = new StringBuilder("[");

            for (int i = 0; i < vetor.length; i++) {

                if (i > 0) {
                    sb.append(",");
                }

                sb.append(vetor[i]);
            }

            sb.append("]");

            return sb.toString();
        }

        if (valor instanceof Number) {
            return valor.toString();
        }

        String texto = valor.toString()
                .replace("\\", "\\\\")
                .replace("\"", "\\\"");

        return "\"" + texto + "\"";
    }
}