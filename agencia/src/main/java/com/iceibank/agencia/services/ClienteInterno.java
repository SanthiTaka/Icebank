package com.iceibank.agencia.services;

import java.io.IOException;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.time.Duration;
import java.util.Map;

import org.springframework.stereotype.Component;

import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.seguranca.AutenticacaoInternaFilter;

/**
 * Sprint 4 - Parte A: cliente HTTP para falar com as OUTRAS agências nas
 * rotas internas (Bully e 2PC). Já anexa o token compartilhado
 * (x-token-interno) em todas as requisições.
 */
@Component
public class ClienteInterno {

    /** Resposta HTTP: status + corpo JSON (vazio se não houver corpo). */
    public record Resposta(int status, Map<String, Object> corpo) {

        public boolean sucesso() {
            return status >= 200 && status < 300;
        }
    }

    private final HttpClient http = HttpClient.newBuilder()
            .version(HttpClient.Version.HTTP_1_1)
            .connectTimeout(Duration.ofSeconds(2))
            .build();

    private final ObjectMapper mapper = new ObjectMapper();

    public Resposta post(String url, Object corpo, Duration timeout)
            throws IOException, InterruptedException {
        HttpRequest requisicao = base(url, timeout)
                .header("Content-Type", "application/json")
                .POST(HttpRequest.BodyPublishers.ofString(mapper.writeValueAsString(corpo)))
                .build();
        return enviar(requisicao);
    }

    public Resposta get(String url, Duration timeout)
            throws IOException, InterruptedException {
        return enviar(base(url, timeout).GET().build());
    }

    private HttpRequest.Builder base(String url, Duration timeout) {
        return HttpRequest.newBuilder()
                .uri(URI.create(url))
                .timeout(timeout)
                .header(AutenticacaoInternaFilter.CABECALHO, AgenciaConfig.TOKEN_INTERNO);
    }

    private Resposta enviar(HttpRequest requisicao)
            throws IOException, InterruptedException {
        HttpResponse<String> resposta = http.send(requisicao, HttpResponse.BodyHandlers.ofString());
        Map<String, Object> corpo = resposta.body() == null || resposta.body().isBlank()
                ? Map.of()
                : mapper.readValue(resposta.body(), new TypeReference<Map<String, Object>>() {});
        return new Resposta(resposta.statusCode(), corpo);
    }
}
