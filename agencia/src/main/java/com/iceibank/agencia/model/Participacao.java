package com.iceibank.agencia.model;

/**
 * Sprint 4 (2PC): o que ESTA agência prometeu como participante de uma
 * transação. Fica no estado durável, porque a promessa (voto SIM) precisa
 * sobreviver a uma queda.
 *
 * estado: PREPARADO (votou SIM e aguarda a decisão), COMMITADO ou ABORTADO.
 */
public class Participacao {

    public String txId;
    public int coordenador;
    public OperacaoTx operacao;
    public String estado;
    public String motivo;

    public Participacao() {
    }

    public Participacao(String txId, int coordenador, OperacaoTx operacao, String estado, String motivo) {
        this.txId = txId;
        this.coordenador = coordenador;
        this.operacao = operacao;
        this.estado = estado;
        this.motivo = motivo;
    }
}
