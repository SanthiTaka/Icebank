package com.iceibank.agencia.model;

/**
 * Sprint 4 (2PC): operação que um participante executa numa transferência.
 * tipo = "DEBITO" (conta de origem) ou "CREDITO" (conta de destino).
 */
public class OperacaoTx {

    public String tipo;
    public long idConta;
    public double valor;

    public OperacaoTx() {
    }

    public OperacaoTx(String tipo, long idConta, double valor) {
        this.tipo = tipo;
        this.idConta = idConta;
        this.valor = valor;
    }
}
