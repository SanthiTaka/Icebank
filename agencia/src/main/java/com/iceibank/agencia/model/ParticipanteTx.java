package com.iceibank.agencia.model;

/**
 * Sprint 4 (2PC): visão do COORDENADOR sobre um participante da transação:
 * qual agência, qual operação, como votou e se já confirmou a decisão.
 */
public class ParticipanteTx {

    public int agencia;
    public OperacaoTx operacao;
    public String voto;
    public String motivo;
    public boolean confirmou;

    public ParticipanteTx() {
    }

    public ParticipanteTx(int agencia, OperacaoTx operacao) {
        this.agencia = agencia;
        this.operacao = operacao;
    }
}
