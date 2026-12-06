package com.iceibank.agencia.services;

import java.io.IOException;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Coordenacao;
import com.iceibank.agencia.model.OperacaoTx;
import com.iceibank.agencia.model.ParticipanteTx;

import jakarta.annotation.PostConstruct;

/**
 * Sprint 4 - Parte C: papel de COORDENADOR no Two-Phase Commit. No ICEIBank,
 * coordena quem o Bully elegeu como líder.
 *
 * Pontos críticos:
 * - A decisão só vale depois de gravada em disco (o "ponto sem volta").
 * - COMMIT só se TODOS votaram SIM; timeout conta como NAO.
 * - A decisão é entregue a todos; quem estiver fora do ar recebe depois, pela
 *   reentrega periódica.
 * - Aborto presumido: transação que ficou em PREPARANDO quando a agência caiu
 *   é abortada na recuperação, antes de a agência aceitar requisições.
 * - Pergunta sobre uma transação desconhecida também recebe ABORT.
 */
@Service
public class Coordenador2PC {

    public static final String PREPARANDO = "PREPARANDO";
    public static final String DECIDIDA = "DECIDIDA";
    public static final String CONCLUIDA = "CONCLUIDA";

    private static final Duration TIMEOUT = Duration.ofSeconds(2);
    private static final long INTERVALO_REENTREGA_MS = 3000;

    private final int idAgencia;
    private final EstadoDuravel estado;
    private final RelogioVetorial relogio;
    private final RegistroEventos registro;
    private final ClienteInterno clienteInterno;
    private final EventosNuvem eventosNuvem;

    private final AtomicBoolean reentregando = new AtomicBoolean(false);

    /* fase 1 e fase 2 falam com os participantes em paralelo */
    private final ExecutorService paralelo = Executors.newCachedThreadPool(r -> {
        Thread t = new Thread(r, "2pc-coordenador");
        t.setDaemon(true);
        return t;
    });

    private final ScheduledExecutorService agendador =
            Executors.newSingleThreadScheduledExecutor(r -> {
                Thread t = new Thread(r, "2pc-reentrega");
                t.setDaemon(true);
                return t;
            });

    public Coordenador2PC(
            @Value("${server.port:4093}") int porta,
            EstadoDuravel estado,
            RelogioVetorial relogio,
            RegistroEventos registro,
            ClienteInterno clienteInterno,
            EventosNuvem eventosNuvem
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.estado = estado;
        this.relogio = relogio;
        this.registro = registro;
        this.clienteInterno = clienteInterno;
        this.eventosNuvem = eventosNuvem;
    }

    // =====================================================
    // Conduzir uma transferência
    // =====================================================

    public Map<String, Object> coordenar(long idOrigem, long idDestino, double valor) {
        Coordenacao coord = new Coordenacao();
        coord.txId = UUID.randomUUID().toString();
        coord.estado = PREPARANDO;
        coord.iniciadaEm = Instant.now().toString();
        coord.participantes.add(new ParticipanteTx(
                AgenciaConfig.agenciaResponsavel((int) idOrigem),
                new OperacaoTx("DEBITO", idOrigem, valor)
        ));
        coord.participantes.add(new ParticipanteTx(
                AgenciaConfig.agenciaResponsavel((int) idDestino),
                new OperacaoTx("CREDITO", idDestino, valor)
        ));

        synchronized (estado) {
            estado.coordenacoes().put(coord.txId, coord);
            estado.salvar();
        }
        registrar("2PC_INICIO", relogio.eventoLocal(), Map.of(
                "txId", coord.txId, "idOrigem", idOrigem, "idDestino", idDestino, "valor", valor));

        // FASE 1: pergunta a todos os participantes se podem se comprometer
        emParalelo(coord, p -> pedirVoto(coord.txId, p));
        FalhasInjetadas.falhar("coordenador-antes-de-decidir");

        // DECISÃO: commit só se TODOS votaram SIM; qualquer outra coisa é abort.
        // Gravar a decisão em disco é o ponto sem volta da transação.
        synchronized (estado) {
            boolean todosSim = coord.participantes.stream().allMatch(p -> "SIM".equals(p.voto));
            coord.decisao = todosSim ? "COMMIT" : "ABORT";
            coord.estado = DECIDIDA;
            estado.salvar();
        }
        registrar("2PC_DECISAO_" + coord.decisao, relogio.eventoLocal(), Map.of("txId", coord.txId));
        FalhasInjetadas.falhar("coordenador-apos-decidir");

        // Parte F: notificação "melhor esforço", fora do caminho crítico
        eventosNuvem.publicarDecisao(coord);

        // FASE 2: comunica a decisão a todos
        emParalelo(coord, p -> entregarDecisao(coord, p));
        concluirSeTudoConfirmado(coord);
        return resumo(coord);
    }

    private void emParalelo(Coordenacao coord, java.util.function.Consumer<ParticipanteTx> acao) {
        CompletableFuture<?>[] tarefas = coord.participantes.stream()
                .map(p -> CompletableFuture.runAsync(() -> acao.accept(p), paralelo))
                .toArray(CompletableFuture[]::new);
        CompletableFuture.allOf(tarefas).join();
    }

    private void pedirVoto(String txId, ParticipanteTx p) {
        String voto;
        String motivo;
        try {
            int[] vetorEnvio = relogio.aoEnviar();
            registrar("2PC_PREPARAR_ENVIADO", vetorEnvio, Map.of(
                    "txId", txId, "para", p.agencia, "operacao", p.operacao.tipo + " conta " + p.operacao.idConta));

            Map<String, Object> corpo = new LinkedHashMap<>();
            corpo.put("txId", txId);
            corpo.put("operacao", p.operacao);
            corpo.put("coordenador", idAgencia);
            corpo.put("vetorEnvio", vetorEnvio);

            ClienteInterno.Resposta resposta = clienteInterno.post(
                    AgenciaConfig.urlDe(p.agencia) + "/2pc/preparar", corpo, TIMEOUT);
            if (!resposta.sucesso()) {
                throw new IOException("HTTP " + resposta.status());
            }
            int[] vetorResposta = lerVetor(resposta.corpo().get("vetorEnvio"));
            if (vetorResposta != null) {
                relogio.aoReceber(vetorResposta);
            }
            voto = String.valueOf(resposta.corpo().get("voto"));
            Object m = resposta.corpo().get("motivo");
            motivo = m == null ? null : m.toString();
        } catch (IOException | InterruptedException | RuntimeException erro) {
            // sem resposta dentro do prazo conta como voto NAO
            voto = "NAO";
            motivo = "Agência " + p.agencia + " não respondeu a tempo.";
            registrar("2PC_VOTO_TIMEOUT", relogio.eventoLocal(), Map.of("txId", txId, "agencia", p.agencia));
        }
        synchronized (estado) {
            p.voto = voto;
            p.motivo = motivo;
        }
    }

    private void entregarDecisao(Coordenacao coord, ParticipanteTx p) {
        if (p.confirmou) {
            return;
        }
        try {
            int[] vetorEnvio = relogio.aoEnviar();
            registrar("2PC_DECISAO_ENVIADA", vetorEnvio, Map.of(
                    "txId", coord.txId, "para", p.agencia, "decisao", coord.decisao));

            Map<String, Object> corpo = new LinkedHashMap<>();
            corpo.put("txId", coord.txId);
            corpo.put("decisao", coord.decisao);
            corpo.put("vetorEnvio", vetorEnvio);

            ClienteInterno.Resposta resposta = clienteInterno.post(
                    AgenciaConfig.urlDe(p.agencia) + "/2pc/decidir", corpo, TIMEOUT);
            if (!resposta.sucesso()) {
                return; // a reentrega periódica tenta de novo
            }
            int[] vetorResposta = lerVetor(resposta.corpo().get("vetorEnvio"));
            if (vetorResposta != null) {
                relogio.aoReceber(vetorResposta);
            }
            synchronized (estado) {
                p.confirmou = true;
            }
        } catch (IOException | InterruptedException | RuntimeException erro) {
            // participante fora do ar: a reentrega periódica tenta de novo
        }
    }

    private void concluirSeTudoConfirmado(Coordenacao coord) {
        boolean concluiu = false;
        synchronized (estado) {
            if (DECIDIDA.equals(coord.estado)
                    && coord.participantes.stream().allMatch(p -> p.confirmou)) {
                coord.estado = CONCLUIDA;
                estado.salvar();
                concluiu = true;
            } else if (DECIDIDA.equals(coord.estado)) {
                estado.salvar(); // guarda quem já confirmou
            }
        }
        if (concluiu) {
            registrar("2PC_CONCLUIDA", relogio.eventoLocal(),
                    Map.of("txId", coord.txId, "decisao", coord.decisao));
        }
    }

    private Map<String, Object> resumo(Coordenacao coord) {
        List<String> motivos = new ArrayList<>();
        List<Integer> pendentes = new ArrayList<>();
        synchronized (estado) {
            for (ParticipanteTx p : coord.participantes) {
                if (!"SIM".equals(p.voto) && p.motivo != null && !motivos.contains(p.motivo)) {
                    motivos.add(p.motivo);
                }
                if (!p.confirmou) {
                    pendentes.add(p.agencia);
                }
            }
        }
        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("txId", coord.txId);
        corpo.put("resultado", coord.decisao);
        corpo.put("coordenador", idAgencia);
        corpo.put("motivos", motivos);
        corpo.put("pendentesDeConfirmacao", pendentes);
        // "mensagem" e "erro": mesmo formato que o frontend e o app já usam
        if ("COMMIT".equals(coord.decisao)) {
            corpo.put("mensagem", "Transferência concluída pelo 2PC.");
        } else {
            corpo.put("erro", "Transferência abortada pelo 2PC: " + String.join(" ", motivos));
        }
        return corpo;
    }

    // =====================================================
    // Reentrega, recuperação e consulta de status
    // =====================================================

    /** Reenvia decisões que algum participante ainda não confirmou. */
    void reentregarPendentes() {
        if (!reentregando.compareAndSet(false, true)) {
            return;
        }
        try {
            List<Coordenacao> decididas = estado.coordenacoes().values().stream()
                    .filter(c -> DECIDIDA.equals(c.estado))
                    .toList();
            for (Coordenacao coord : decididas) {
                emParalelo(coord, p -> entregarDecisao(coord, p));
                concluirSeTudoConfirmado(coord);
            }
        } finally {
            reentregando.set(false);
        }
    }

    /**
     * Chamado UMA vez, ao subir, antes de o Tomcat aceitar requisições
     * (@PostConstruct roda durante a criação dos beans). Transações que
     * estavam na fase 1 quando a agência caiu nunca chegaram a uma decisão:
     * por segurança, são abortadas ("aborto presumido").
     */
    @PostConstruct
    public void recuperar() {
        List<String> abortadas = new ArrayList<>();
        synchronized (estado) {
            for (Coordenacao coord : estado.coordenacoes().values()) {
                if (PREPARANDO.equals(coord.estado)) {
                    coord.decisao = "ABORT";
                    coord.estado = DECIDIDA;
                    abortadas.add(coord.txId);
                }
            }
            if (!abortadas.isEmpty()) {
                estado.salvar();
            }
        }
        for (String txId : abortadas) {
            registrar("2PC_ABORTO_PRESUMIDO", relogio.eventoLocal(), Map.of("txId", txId));
        }
    }

    /** Resposta à pergunta de um participante em dúvida: "qual foi a decisão?" */
    public Map<String, Object> statusDe(String txId) {
        Coordenacao coord = estado.coordenacoes().get(txId);
        Map<String, Object> corpo = new LinkedHashMap<>();
        if (coord == null) {
            corpo.put("decisao", "ABORT");
            corpo.put("observacao", "transação desconhecida (aborto presumido)");
        } else if (coord.decisao != null) {
            corpo.put("decisao", coord.decisao);
        } else {
            corpo.put("decisao", "EM_ANDAMENTO");
        }
        return corpo;
    }

    @EventListener(ApplicationReadyEvent.class)
    public void iniciarReentrega() {
        agendador.scheduleWithFixedDelay(() -> {
            try {
                reentregarPendentes();
            } catch (Exception erro) {
                System.err.println("[2PC] Erro na reentrega: " + erro.getMessage());
            }
        }, INTERVALO_REENTREGA_MS, INTERVALO_REENTREGA_MS, TimeUnit.MILLISECONDS);
    }

    // =====================================================
    // Auxiliares
    // =====================================================

    private static int[] lerVetor(Object valor) {
        if (!(valor instanceof List<?> lista)) {
            return null;
        }
        int[] vetor = new int[lista.size()];
        for (int i = 0; i < lista.size(); i++) {
            if (!(lista.get(i) instanceof Number n)) {
                return null;
            }
            vetor[i] = n.intValue();
        }
        return vetor.length == AgenciaConfig.NUMERO_AGENCIAS ? vetor : null;
    }

    private void registrar(String tipo, int[] vetor, Map<String, Object> detalhes) {
        try {
            registro.registrar(tipo, vetor, detalhes);
        } catch (IOException erro) {
            System.err.println("[2PC] Erro ao registrar evento: " + erro.getMessage());
        }
    }
}
