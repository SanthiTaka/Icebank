package com.iceibank.agencia.services;

import org.springframework.stereotype.Component;

import com.iceibank.agencia.model.Coordenacao;

/**
 * Sprint 4 - Parte F (nuvem local): publica o resultado de cada transferência
 * decidida num tópico SNS do LocalStack.
 *
 * Até a Parte F esta classe não faz nada: o coordenador já chama
 * publicarDecisao() no lugar certo (logo depois de gravar a decisão), e a
 * publicação de verdade entra quando a nuvem local for configurada.
 */
@Component
public class EventosNuvem {

    public void publicarDecisao(Coordenacao coord) {
        // implementado na Parte F
    }
}
