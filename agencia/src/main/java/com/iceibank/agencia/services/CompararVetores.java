package com.iceibank.agencia.services;

/**
 * Comparação de relógios vetoriais (mesma lógica do MesclarLogs do Sprint 2),
 * agora usada em tempo real pela sincronização offline-first.
 *
 * - IGUAIS:       v1 == v2
 * - ANTES:        v1 <= v2 em todas as posições (v1 aconteceu antes)
 * - DEPOIS:       v2 <= v1 em todas as posições (v1 aconteceu depois)
 * - CONCORRENTES: nenhum domina o outro
 */
public final class CompararVetores {

    public static final String IGUAIS = "IGUAIS";
    public static final String ANTES = "ANTES";
    public static final String DEPOIS = "DEPOIS";
    public static final String CONCORRENTES = "CONCORRENTES";

    private CompararVetores() {
    }

    public static String comparar(int[] v1, int[] v2) {

        if (v1.length != v2.length) {
            throw new IllegalArgumentException("Vetores com tamanhos diferentes");
        }

        boolean v1MenorOuIgual = true;
        boolean v2MenorOuIgual = true;

        for (int i = 0; i < v1.length; i++) {
            if (v1[i] > v2[i]) {
                v1MenorOuIgual = false;
            }
            if (v2[i] > v1[i]) {
                v2MenorOuIgual = false;
            }
        }

        if (v1MenorOuIgual && v2MenorOuIgual) {
            return IGUAIS;
        }
        if (v1MenorOuIgual) {
            return ANTES;
        }
        if (v2MenorOuIgual) {
            return DEPOIS;
        }
        return CONCORRENTES;
    }
}
