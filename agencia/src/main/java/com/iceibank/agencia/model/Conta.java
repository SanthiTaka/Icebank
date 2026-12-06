package com.iceibank.agencia.model;

import java.time.Instant;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CopyOnWriteArrayList;

public class Conta {

    private Long id;
    private String titular;
    private double saldo;

    /*
     * Sprint 4 (2PC): valor reservado por transações distribuídas que ainda
     * não terminaram. O dinheiro continua no saldo, mas não pode ser gasto
     * (ver SaldoUtil.saldoDisponivel).
     */
    private double reservado;

    /*
     * Histórico de transações da conta (funcionalidade adicional do Sprint 1,
     * restaurada no Sprint 3). Cada item guarda o carimbo do relógio vetorial
     * do evento que alterou a conta.
     */
    private final List<Map<String, Object>> transacoes =
            new CopyOnWriteArrayList<>();

    public Conta() {
    }

    public Conta(Long id, String titular, double saldo) {
        this.id = id;
        this.titular = titular;
        this.saldo = saldo;
    }

    public Long getId() {
        return id;
    }

    public void setId(Long id) {
        this.id = id;
    }

    public String getTitular() {
        return titular;
    }

    public void setTitular(String titular) {
        this.titular = titular;
    }

    public double getSaldo() {
        return saldo;
    }

    public void setSaldo(double saldo) {
        this.saldo = saldo;
    }

    public double getReservado() {
        return reservado;
    }

    public void setReservado(double reservado) {
        this.reservado = reservado;
    }

    public List<Map<String, Object>> getTransacoes() {
        return transacoes;
    }

    public void registrarTransacao(
            String tipo,
            double valor,
            int[] timestampVetorial
    ) {
        Map<String, Object> transacao = new LinkedHashMap<>();
        transacao.put("tipo", tipo);
        transacao.put("valor", valor);
        transacao.put("timestampVetorial", timestampVetorial.clone());
        transacao.put("dataHora", Instant.now().toString());
        transacao.put("saldoApos", saldo);
        transacoes.add(transacao);
    }
}
