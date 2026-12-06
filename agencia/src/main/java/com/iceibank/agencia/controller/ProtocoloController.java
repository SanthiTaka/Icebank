package com.iceibank.agencia.controller;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.OperacaoTx;
import com.iceibank.agencia.services.EstadoDuravel;
import com.iceibank.agencia.services.Participante2PC;
import com.iceibank.agencia.services.RelogioVetorial;

/**
 * Sprint 4: rotas internas do 2PC (chamadas apenas por outras agências, com
 * o cabeçalho x-token-interno - ver AutenticacaoInternaFilter).
 *
 * As rotas do Bully continuam no BullyController (mesmo formato do Sprint 3).
 */
@RestController
@RequestMapping("/2pc")
public class ProtocoloController {

    /** Corpo de POST /2pc/preparar. vetorEnvio é opcional (testes manuais). */
    public record PrepararRequisicao(String txId, OperacaoTx operacao, Integer coordenador, int[] vetorEnvio) {
    }

    /** Corpo de POST /2pc/decidir. */
    public record DecidirRequisicao(String txId, String decisao, int[] vetorEnvio) {
    }

    private final EstadoDuravel estado;
    private final RelogioVetorial relogioVetorial;
    private final Participante2PC participante;

    public ProtocoloController(
            EstadoDuravel estado,
            RelogioVetorial relogioVetorial,
            Participante2PC participante
    ) {
        this.estado = estado;
        this.relogioVetorial = relogioVetorial;
        this.participante = participante;
    }

    private static ResponseEntity<Map<String, Object>> erro(HttpStatus status, String mensagem) {
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("erro", mensagem);
        return ResponseEntity.status(status).body(corpo);
    }

    private static boolean vetorInvalido(int[] vetor) {
        return vetor != null && vetor.length != AgenciaConfig.NUMERO_AGENCIAS;
    }

    /** FASE 1: o coordenador pergunta se este participante pode se comprometer. */
    @PostMapping("/preparar")
    public ResponseEntity<Map<String, Object>> preparar(@RequestBody PrepararRequisicao req) {
        OperacaoTx op = req.operacao();
        if (req.txId() == null || req.txId().isBlank() || op == null || req.coordenador() == null
                || !("DEBITO".equals(op.tipo) || "CREDITO".equals(op.tipo))
                || op.valor <= 0 || vetorInvalido(req.vetorEnvio())) {
            return erro(HttpStatus.BAD_REQUEST,
                    "Informe txId, coordenador e operacao {tipo: DEBITO|CREDITO, idConta, valor > 0}.");
        }
        return ResponseEntity.ok(
                participante.preparar(req.txId(), op, req.coordenador(), req.vetorEnvio())
        );
    }

    /** FASE 2: o coordenador comunica a decisão (COMMIT ou ABORT). */
    @PostMapping("/decidir")
    public ResponseEntity<Map<String, Object>> decidir(@RequestBody DecidirRequisicao req) {
        if (req.txId() == null || !("COMMIT".equals(req.decisao()) || "ABORT".equals(req.decisao()))
                || vetorInvalido(req.vetorEnvio())) {
            return erro(HttpStatus.BAD_REQUEST, "Informe txId e decisao (COMMIT ou ABORT).");
        }
        String falha = participante.decidir(req.txId(), req.decisao(), req.vetorEnvio());
        if (falha != null) {
            return erro(HttpStatus.CONFLICT, falha);
        }
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("ok", true);
        corpo.put("vetorEnvio", relogioVetorial.aoEnviar());
        return ResponseEntity.ok(corpo);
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
