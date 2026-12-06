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
import com.iceibank.agencia.services.CompararVetores;
import com.iceibank.agencia.services.ContasService;
import com.iceibank.agencia.services.RegistroEventos;
import com.iceibank.agencia.services.RelogioVetorial;
import com.iceibank.agencia.services.SaldoUtil;
import com.iceibank.agencia.services.TransferenciasService;

@RestController
@RequestMapping("/contas")
public class ContasController {

    private final ContasService contasService;
    private final RelogioVetorial relogioVetorial;
    private final RegistroEventos registroEventos;
    private final TransferenciasService transferenciasService;

    public ContasController(
            ContasService contasService,
            RelogioVetorial relogioVetorial,
            RegistroEventos registroEventos,
            TransferenciasService transferenciasService
    ) {
        this.contasService = contasService;
        this.relogioVetorial = relogioVetorial;
        this.registroEventos = registroEventos;
        this.transferenciasService = transferenciasService;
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

    /**
     * Sprint 3: representação da conta devolvida ao cliente, com o vetor
     * atual da agência. O app guarda esse vetor para usar na sincronização
     * offline-first (POST /contas/{id}/sincronizar).
     */
    private Map<String, Object> contaComVetor(Conta conta) {
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("id", conta.getId());
        corpo.put("titular", conta.getTitular());
        corpo.put("saldo", conta.getSaldo());
        // Sprint 4: reserva de fundos do 2PC
        corpo.put("reservado", conta.getReservado());
        corpo.put("disponivel", SaldoUtil.saldoDisponivel(conta));
        corpo.put("agencia", contasService.getIdAgencia());
        corpo.put("vetorAtual", relogioVetorial.obterVetorAtual());
        return corpo;
    }

    /** 409 da sincronização offline-first: devolve o estado real da conta. */
    private ResponseEntity<Map<String, Object>> respostaConflito(
            Long id,
            Conta conta,
            String relacao,
            int[] vetorConhecido,
            int[] vetorAtual
    ) {
        System.out.println(
                "[SYNC] Conflito na conta " + id + ": conhecido="
                        + java.util.Arrays.toString(vetorConhecido)
                        + " atual="
                        + java.util.Arrays.toString(vetorAtual)
        );

        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put(
                "erro",
                "Conflito detectado: o estado da conta mudou desde a última sincronização do app."
        );
        corpo.put("relacao", relacao);
        corpo.put("vetorConhecido", vetorConhecido);
        corpo.put("vetorAtual", vetorAtual);
        corpo.put("contaAtual", contaComVetor(conta));

        return ResponseEntity.status(HttpStatus.CONFLICT).body(corpo);
    }

    private static int[] lerVetor(Object valor) {
        if (!(valor instanceof List<?> lista)) {
            return null;
        }
        int[] vetor = new int[lista.size()];
        for (int i = 0; i < lista.size(); i++) {
            if (!(lista.get(i) instanceof Number numero)) {
                return null;
            }
            vetor[i] = numero.intValue();
        }
        return vetor;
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

        contasService.registrarTransacao(
                contaCriada,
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
                .body(contaComVetor(contaCriada));
    }

    @GetMapping
    public ResponseEntity<List<Conta>> listarContas() {

        // Leituras não alteram estado, então não são eventos do relógio
        // vetorial (Sprint 3: senão toda consulta geraria "conflito" na
        // sincronização offline-first).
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

        Conta conta = contasService.buscar(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        // Sprint 3: devolve o vetor atual para o app guardar (offline-first)
        return ResponseEntity.ok(contaComVetor(conta));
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

        contasService.registrarTransacao(
                contaAtualizada,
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

        return ResponseEntity.ok(contaComVetor(contaAtualizada));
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
            // Sprint 4: 422 e checagem pelo saldo disponível (sem o reservado)
            return erro(
                    HttpStatus.UNPROCESSABLE_ENTITY,
                    "Saldo insuficiente."
            );
        }

        int[] timestampVetorial =
                relogioVetorial.eventoLocal();

        contasService.registrarTransacao(
                contaAtualizada,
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

        return ResponseEntity.ok(contaComVetor(contaAtualizada));
    }

    // =====================================================
    // Sincronização offline-first (Sprint 3 - Parte E)
    // =====================================================

    /**
     * Aplica uma operação feita offline pelo app, desde que o estado da
     * agência não tenha mudado desde a última leitura do app.
     *
     * Corpo: { "tipo": "DEPOSITO" | "SAQUE" | "TRANSFERENCIA",
     *          "valor": 50, "vetorConhecido": [3,1,0],
     *          "idDestino": 4 (só para TRANSFERENCIA) }
     *
     * - vetorConhecido == vetorAtual -> aplica a operação (200)
     * - qualquer outra relação        -> 409 com o estado atual da conta,
     *   sem aplicar nada: quem decide o que fazer é o app/pessoa usuária.
     */
    @PostMapping("/{id}/sincronizar")
    public ResponseEntity<?> sincronizarOperacaoPendente(
            @PathVariable Long id,
            @RequestBody Map<String, Object> dados
    ) throws IOException {

        if (!contasService.pertenceAEstaAgencia(id)) {
            return erroParticao(id);
        }

        String tipo = String.valueOf(dados.get("tipo"));
        Double valor = lerValor(dados);
        int[] vetorConhecido = lerVetor(dados.get("vetorConhecido"));

        if (valor == null || valor <= 0) {
            return erro(HttpStatus.BAD_REQUEST, "Valor inválido.");
        }

        if (vetorConhecido == null
                || vetorConhecido.length != relogioVetorial.obterVetorAtual().length) {
            return erro(
                    HttpStatus.BAD_REQUEST,
                    "Informe o vetorConhecido (vetorAtual da última leitura)."
            );
        }

        Conta conta = contasService.buscar(id);

        if (conta == null) {
            return erro(
                    HttpStatus.NOT_FOUND,
                    "Conta não encontrada nesta agência."
            );
        }

        // Sprint 4: a transferência passa pelo 2PC, que chama de volta as rotas
        // /2pc/* desta mesma agência (e elas usam o relógio). Por isso ela NÃO
        // pode rodar segurando o lock do relógio: compara os vetores sob o
        // lock e roda o 2PC depois de soltá-lo. A reserva de fundos do 2PC
        // garante o saldo, mesmo que algo mude entre os dois passos.
        if ("TRANSFERENCIA".equals(tipo)) {

            if (!(dados.get("idDestino") instanceof Number destino)) {
                return erro(HttpStatus.BAD_REQUEST, "Informe o idDestino.");
            }

            synchronized (relogioVetorial) {
                int[] vetorAtual = relogioVetorial.obterVetorAtual();
                String relacao = CompararVetores.comparar(vetorConhecido, vetorAtual);
                if (!CompararVetores.IGUAIS.equals(relacao)) {
                    return respostaConflito(id, conta, relacao, vetorConhecido, vetorAtual);
                }
            }

            TransferenciasService.Resultado resultado =
                    transferenciasService.transferir(id, destino.longValue(), valor);

            if (resultado.status() != HttpStatus.OK) {
                return ResponseEntity.status(resultado.status()).body(resultado.corpo());
            }

            Map<String, Object> detalhes = new LinkedHashMap<>();
            detalhes.put("idConta", id);
            detalhes.put("tipo", tipo);
            detalhes.put("valor", valor);
            detalhes.put("idDestino", destino.longValue());
            detalhes.put("txId", String.valueOf(resultado.corpo().get("txId")));
            registroEventos.registrar("SINCRONIZACAO_OFFLINE", relogioVetorial.eventoLocal(), detalhes);

            Map<String, Object> resposta = contaComVetor(conta);
            resposta.put("sincronizada", true);
            resposta.put("tipo", tipo);
            return ResponseEntity.ok(resposta);
        }

        // Comparar e aplicar precisam ser atômicos em relação ao relógio:
        // nenhum outro evento pode avançar o vetor entre a comparação e a
        // aplicação. Os métodos do RelogioVetorial são synchronized no
        // próprio objeto, então este bloco os exclui enquanto roda.
        synchronized (relogioVetorial) {

            int[] vetorAtual = relogioVetorial.obterVetorAtual();
            String relacao =
                    CompararVetores.comparar(vetorConhecido, vetorAtual);

            if (!CompararVetores.IGUAIS.equals(relacao)) {
                return respostaConflito(id, conta, relacao, vetorConhecido, vetorAtual);
            }

            int[] vetor;
            Map<String, Object> detalhes = new LinkedHashMap<>();
            detalhes.put("idConta", id);
            detalhes.put("tipo", tipo);
            detalhes.put("valor", valor);

            if ("DEPOSITO".equals(tipo)) {

                vetor = relogioVetorial.eventoLocal();
                contasService.depositar(id, valor);
                contasService.registrarTransacao(conta, "DEPOSITO_OFFLINE", valor, vetor);

            } else if ("SAQUE".equals(tipo)) {

                if (contasService.sacar(id, valor) == null) {
                    return erro(HttpStatus.UNPROCESSABLE_ENTITY, "Saldo insuficiente.");
                }
                vetor = relogioVetorial.eventoLocal();
                contasService.registrarTransacao(conta, "SAQUE_OFFLINE", valor, vetor);

            } else {
                return erro(
                        HttpStatus.BAD_REQUEST,
                        "Tipo de operação pendente não suportado."
                );
            }

            registroEventos.registrar("SINCRONIZACAO_OFFLINE", vetor, detalhes);

            Map<String, Object> resposta = contaComVetor(conta);
            resposta.put("sincronizada", true);
            resposta.put("tipo", tipo);

            return ResponseEntity.ok(resposta);
        }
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
