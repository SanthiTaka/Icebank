package com.iceibank.agencia.config;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.List;
import java.util.stream.IntStream;

/**
 * Configuração das agências. A partir do Sprint 4 tudo pode vir de variáveis
 * de ambiente, porque em containers as agências se enxergam pelo nome do
 * serviço (agencia-1) e não por localhost.
 *
 * Variáveis:
 * - PORTA_BASE      porta da Agência 0 (as outras usam +1, +2). Padrão: 4093
 *                   (OFFSET pessoal dos Sprints 1 a 3). No docker compose: 4000.
 * - AGENCIAS_HOSTS  hosts das agências separados por vírgula.
 *                   Padrão: localhost,localhost,localhost
 * - AGENCIA_URL_<id> sobrescreve a URL completa de uma agência.
 * - DATA_DIR        pasta do estado durável e dos logs (em containers, um volume).
 * - TOKEN_INTERNO   segredo compartilhado das rotas internas (Bully e 2PC).
 */
public class AgenciaConfig {

    /** OFFSET pessoal (Sprints 1 a 3), usado quando roda fora de containers. */
    public static final int OFFSET = 93;

    public static final int NUMERO_AGENCIAS = 3;

    public static final int PORTA_BASE = Integer.parseInt(
            ambiente("PORTA_BASE", String.valueOf(4000 + OFFSET))
    );

    private static final List<String> HOSTS = List.of(
            ambiente("AGENCIAS_HOSTS", "localhost,localhost,localhost").split(",")
    );

    public static final List<Agencia> AGENCIAS = IntStream
            .range(0, NUMERO_AGENCIAS)
            .mapToObj(id -> new Agencia(
                    id,
                    ambiente(
                            "AGENCIA_URL_" + id,
                            "http://" + HOSTS.get(id).trim() + ":" + (PORTA_BASE + id)
                    )
            ))
            .toList();

    /**
     * Onde ficam os arquivos que precisam sobreviver a um reinício (estado e
     * logs). Fora de containers mantém o comportamento dos sprints anteriores:
     * agencia/data quando roda da raiz do repositório, data quando roda de
     * dentro da pasta agencia.
     */
    public static final Path DATA_DIR = pastaDeDados();

    public static final String TOKEN_INTERNO = ambiente("TOKEN_INTERNO", "");

    public static int agenciaResponsavel(int idConta) {
        return idConta % NUMERO_AGENCIAS;
    }

    public static String urlDe(int idAgencia) {
        return AGENCIAS.get(idAgencia).url();
    }

    private static String ambiente(String nome, String padrao) {
        String valor = System.getenv(nome);
        return valor == null || valor.isBlank() ? padrao : valor;
    }

    private static Path pastaDeDados() {
        String configurada = System.getenv("DATA_DIR");
        if (configurada != null && !configurada.isBlank()) {
            return Paths.get(configurada);
        }
        return Files.exists(Paths.get("agencia"))
                ? Paths.get("agencia", "data")
                : Paths.get("data");
    }

    public record Agencia(int id, String url) {

    }
}
