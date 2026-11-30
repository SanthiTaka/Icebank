package com.iceibank.agencia.model;

/**
 * Corpo das mensagens do algoritmo de Bully trocadas entre agências.
 *
 * - POST /bully/eleicao     -> { "origemId": 0, "vetorEnvio": [..] }
 * - POST /bully/coordenador -> { "liderId": 2,  "vetorEnvio": [..] }
 *
 * O vetorEnvio é o relógio vetorial (Sprint 2) da agência que enviou,
 * para que os eventos de eleição também entrem na ordem causal dos logs.
 */
public record BullyMensagem(
        Integer origemId,
        Integer liderId,
        int[] vetorEnvio
) {
}
