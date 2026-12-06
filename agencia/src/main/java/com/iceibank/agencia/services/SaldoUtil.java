package com.iceibank.agencia.services;

import com.iceibank.agencia.model.Conta;

/** Sprint 4: regras de saldo com reserva de fundos (2PC). */
public final class SaldoUtil {

    private SaldoUtil() {
    }

    /**
     * Saldo que realmente pode ser gasto agora: o saldo menos o que está
     * reservado por transações distribuídas que ainda não terminaram.
     */
    public static double saldoDisponivel(Conta conta) {
        return conta.getSaldo() - conta.getReservado();
    }
}
