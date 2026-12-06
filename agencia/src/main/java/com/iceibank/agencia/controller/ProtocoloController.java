package com.iceibank.agencia.controller;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.services.EstadoDuravel;
import com.iceibank.agencia.services.RelogioVetorial;

/**
 * Sprint 4: rotas internas do 2PC (chamadas apenas por outras agências, com
 * o cabeçalho x-token-interno - ver AutenticacaoInternaFilter).
 */
@RestController
@RequestMapping("/2pc")
public class ProtocoloController {

    private final EstadoDuravel estado;
    private final RelogioVetorial relogioVetorial;

    public ProtocoloController(EstadoDuravel estado, RelogioVetorial relogioVetorial) {
        this.estado = estado;
        this.relogioVetorial = relogioVetorial;
    }

    /** Transações que esta agência conhece, como coordenadora e como participante. */
    @GetMapping("/transacoes")
    public ResponseEntity<Map<String, Object>> transacoes() {
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("coordenacoes", new ArrayList<>(estado.coordenacoes().values()));
        corpo.put("participacoes", new ArrayList<>(estado.participacoes().values()));
        corpo.put("vetor", relogioVetorial.obterVetorAtual());
        return ResponseEntity.ok(corpo);
    }
}
