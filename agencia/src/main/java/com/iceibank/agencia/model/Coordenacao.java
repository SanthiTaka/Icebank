package com.iceibank.agencia.model;

import java.util.ArrayList;
import java.util.List;

/**
 * Sprint 4 (2PC): uma transação conduzida por ESTA agência como coordenadora.
 *
 * estado: PREPARANDO (fase 1), DECIDIDA (decisão gravada, entregando) ou
 * CONCLUIDA (todos os participantes confirmaram a decisão).
 * decisao: null enquanto PREPARANDO; depois COMMIT ou ABORT.
 */
public class Coordenacao {

    public String txId;
    public String estado;
    public String decisao;
    public String iniciadaEm;
    public List<ParticipanteTx> participantes = new ArrayList<>();

    public Coordenacao() {
    }
}
