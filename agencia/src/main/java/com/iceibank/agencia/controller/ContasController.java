package com.iceibank.agencia.controller;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.model.Conta;
import com.iceibank.agencia.services.ContasService;
import com.iceibank.agencia.services.RegistroEventos;
import com.iceibank.agencia.services.RelogioVetorial;

@RestController
@RequestMapping("/contas")
public class ContasController {

    private final ContasService contasService;
    private final RelogioVetorial relogioVetorial;
    private final RegistroEventos registroEventos;

    public ContasController(
            ContasService contasService,
            RelogioVetorial relogioVetorial,
            RegistroEventos registroEventos
    ) {
        this.contasService = contasService;
        this.relogioVetorial = relogioVetorial;
        this.registroEventos = registroEventos;
    }

    // =====================================================
    // Auxiliares
    // =====================================================

    private static ResponseEntity<Map<String, Object>> erro(
            HttpStatus status,
            String mensagem
    ) {
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("erro", mensagem);
        return ResponseEntity.status(status).body(corpo);
    }

    private ResponseEntity<Map<String, Object>> erroParticao(Long id) {
        return erro(
                HttpStatus.BAD_REQUEST,
                "Conta " + id + " não pertence a esta agência."
        );
    }

    private static Double lerValor(Map<String, Object> dados) {
        Object valor = dados == null ? null : dados.get("valor");
        if (!(valor instanceof Number numero)) {
            return null;
        }
        return numero.doubleValue();
    }

    // =====================================================
    // CRUD
    // =====================================================

    @PostMapping
    public ResponseEntity<?> criarConta(
            @RequestBody Conta conta
    ) throws IOException {

        if (conta.getSaldo() < 0) {
            return erro(
                    HttpStatus.BAD_REQUEST,
                    "O saldo inicial não pode ser negativo."
            );
        }

        Conta contaCriada;
        int[] timestampVetorial;

        try {
            contaCriada = contasService.criar(conta);
        } catch (IllegalArgumentException e) {
            return erro(HttpStatus.BAD_REQUEST, e.getMessage());
        } catch (IllegalStateException e) {
            return erro(HttpStatus.CONFLICT, e.getMessage());
        }

        timestampVetorial = relogioVetorial.eventoLocal();

        contaCriada.registrarTransacao(
                "CRIAR_CONTA",
                contaCriada.getSaldo(),
                timestampVetorial
        );

        registroEventos.registrar(
                "CRIAR_CONTA",
                timestampVetorial,
                Map.of(
                        "idConta", contaCriada.getId(),
                        "titular", String.valueOf(contaCriada.getTitular()),
                        "saldo", contaCriada.getSaldo()
                )
        );

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(contaCriada);
    }

    @GetMapping
    public ResponseEntity<List<Conta>> listarContas() {

        relogioVetorial.eventoLocal();

        return ResponseEntity.ok(
                contasService.listar()
        );
    }

    @GetMapping("/{id}")
    public ResponseEntity<?> buscarConta(
            @PathVariable Long id
    ) {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        relogioVetorial.eventoLocal();

        Conta conta = contasService.buscar(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        return ResponseEntity.ok(conta);
    }

    @PutMapping("/{id}")
    public ResponseEntity<?> atualizarConta(
            @PathVariable Long id,
            @RequestBody Conta dados
    ) throws IOException {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        Conta conta = contasService.buscar(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        int[] timestampVetorial =
                relogioVetorial.eventoLocal();

        Conta contaAtualizada =
                contasService.atualizar(id, dados);

        registroEventos.registrar(
                "ATUALIZAR_CONTA",
                timestampVetorial,
                Map.of(
                        "idConta", id,
                        "titular", String.valueOf(contaAtualizada.getTitular())
                )
        );

        return ResponseEntity.ok(contaAtualizada);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<?> excluirConta(
            @PathVariable Long id
    ) throws IOException {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        Conta conta = contasService.excluir(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        int[] timestampVetorial =
                relogioVetorial.eventoLocal();

        registroEventos.registrar(
                "EXCLUIR_CONTA",
                timestampVetorial,
                Map.of(
                        "idConta", id
                )
        );

        return ResponseEntity.noContent().build();
    }

    // =====================================================
    // Depósito e saque
    // =====================================================

    @PostMapping("/{id}/deposito")
    public ResponseEntity<?> depositar(
            @PathVariable Long id,
            @RequestBody Map<String, Object> dados
    ) throws IOException {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        Double valor = lerValor(dados);

        if (valor == null || valor <= 0) {
            return erro(
                    HttpStatus.BAD_REQUEST,
                    "Valor de depósito inválido."
            );
        }

        if (contasService.buscar(id) == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        int[] timestampVetorial =
                relogioVetorial.eventoLocal();

        Conta contaAtualizada =
                contasService.depositar(id, valor);

        contaAtualizada.registrarTransacao(
                "DEPOSITO",
                valor,
                timestampVetorial
        );

        registroEventos.registrar(
                "DEPOSITO",
                timestampVetorial,
                Map.of(
                        "idConta", id,
                        "valor", valor,
                        "saldoAtual",
                        contaAtualizada.getSaldo()
                )
        );

        return ResponseEntity.ok(contaAtualizada);
    }

    @PostMapping("/{id}/saque")
    public ResponseEntity<?> sacar(
            @PathVariable Long id,
            @RequestBody Map<String, Object> dados
    ) throws IOException {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        Double valor = lerValor(dados);

        if (valor == null || valor <= 0) {
            return erro(
                    HttpStatus.BAD_REQUEST,
                    "Valor de saque inválido."
            );
        }

        if (contasService.buscar(id) == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        // checagem de saldo + débito atômicos dentro do service
        Conta contaAtualizada =
                contasService.sacar(id, valor);

        if (contaAtualizada == null) {
            return erro(
                    HttpStatus.BAD_REQUEST,
                    "Saldo insuficiente."
            );
        }

        int[] timestampVetorial =
                relogioVetorial.eventoLocal();

        contaAtualizada.registrarTransacao(
                "SAQUE",
                valor,
                timestampVetorial
        );

        registroEventos.registrar(
                "SAQUE",
                timestampVetorial,
                Map.of(
                        "idConta", id,
                        "valor", valor,
                        "saldoAtual",
                        contaAtualizada.getSaldo()
                )
        );

        return ResponseEntity.ok(contaAtualizada);
    }

    // =====================================================
    // Extrato (funcionalidade adicional do Sprint 1,
    // restaurada e adaptada ao relógio vetorial)
    // =====================================================

    @GetMapping("/{id}/extrato")
    public ResponseEntity<?> obterExtrato(
            @PathVariable Long id
    ) {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        Conta conta = contasService.buscar(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        Map<String, Object> extrato = new LinkedHashMap<>();
        extrato.put("idConta", conta.getId());
        extrato.put("titular", conta.getTitular());
        extrato.put("saldoAtual", conta.getSaldo());
        extrato.put("agencia", contasService.getIdAgencia());
        extrato.put("vetorAtual", relogioVetorial.getVetorAtual());
        extrato.put("transacoes", conta.getTransacoes());

        return ResponseEntity.ok(extrato);
    }
}
