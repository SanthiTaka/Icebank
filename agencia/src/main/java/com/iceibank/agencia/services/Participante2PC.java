package com.iceibank.agencia.services;

import java.io.IOException;
import java.time.Duration;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

import org.springframework.boot.context.event.ApplicationReadyEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;
import com.iceibank.agencia.model.OperacaoTx;
import com.iceibank.agencia.model.Participacao;

/**
 * Sprint 4 - Parte B: papel de PARTICIPANTE no Two-Phase Commit.
 *
 * Cada agência envolvida numa transferência (a do débito e a do crédito)
 * responde a "preparar" (fase 1) e "decidir" (fase 2).
 *
 * Regras:
 * - Ao votar SIM num débito, reserva o valor e grava em disco ANTES de responder.
 * - Ao votar NAO, registra o aborto e não reserva nada.
 * - Ao receber a decisão, aplica (COMMIT move o dinheiro) ou descarta (ABORT
 *   libera a reserva).
 * - Tudo é idempotente: a mesma pergunta ou decisão repetida não duplica efeito.
 * - Se votou SIM e a decisão não chega, está EM DÚVIDA: não decide sozinho,
 *   pergunta ao coordenador repetidamente (resolverEmDuvida).
 *
 * Concorrência: mudanças de estado acontecem em synchronized (estado). O
 * relógio vetorial é sempre chamado FORA desse bloco (regra anti-deadlock
 * descrita no EstadoDuravel).
 */
@Service
public class Participante2PC {

    public static final String PREPARADO = "PREPARADO";
    public static final String COMMITADO = "COMMITADO";
    public static final String ABORTADO = "ABORTADO";

    private static final Duration TIMEOUT = Duration.ofSeconds(2);
    private static final long INTERVALO_RESOLUCAO_MS = 3000;

    private final EstadoDuravel estado;
    private final RelogioVetorial relogio;
    private final RegistroEventos registro;
    private final ClienteInterno clienteInterno;

    /* txIds já avisados como bloqueados (para não repetir o log a cada 3 s) */
    private final Set<String> avisouBloqueio = new HashSet<>();
    private final AtomicBoolean resolvendo = new AtomicBoolean(false);

    private final ScheduledExecutorService agendador =
            Executors.newSingleThreadScheduledExecutor(r -> {
                Thread t = new Thread(r, "2pc-resolucao-duvida");
                t.setDaemon(true);
                return t;
            });

    public Participante2PC(
            EstadoDuravel estado,
            RelogioVetorial relogio,
            RegistroEventos registro,
            ClienteInterno clienteInterno
    ) {
        this.estado = estado;
        this.relogio = relogio;
        this.registro = registro;
        this.clienteInterno = clienteInterno;
    }

    // =====================================================
    // FASE 1: votação
    // =====================================================

    /**
     * O participante vota. Só vota SIM se tem certeza de que conseguirá aplicar
     * a operação quando o coordenador mandar. E, ao votar SIM, ele se
     * COMPROMETE: grava a promessa em disco ANTES de responder.
     */
    public Map<String, Object> preparar(String txId, OperacaoTx operacao, int coordenador, int[] vetorEnvio) {
        if (vetorEnvio != null) {
            relogio.aoReceber(vetorEnvio);
        }

        // A chave inclui o tipo porque, numa transferência entre contas da MESMA
        // agência, ela participa duas vezes da mesma transação (débito e crédito).
        String chave = txId + ":" + operacao.tipo;

        String voto;
        String motivo = null;
        boolean votoNovo = false;

        synchronized (estado) {
            Participacao existente = estado.participacoes().get(chave);
            if (existente != null) {
                // idempotência: o coordenador pode repetir a pergunta
                voto = ABORTADO.equals(existente.estado) ? "NAO" : "SIM";
                motivo = existente.motivo;
            } else {
                Conta conta = estado.contas().get(operacao.idConta);
                if (conta == null) {
                    motivo = "Conta " + operacao.idConta + " não encontrada nesta agência.";
                } else if ("DEBITO".equals(operacao.tipo)
                        && SaldoUtil.saldoDisponivel(conta) < operacao.valor) {
                    motivo = "Saldo insuficiente na conta " + operacao.idConta + ".";
                }

                if (motivo != null) {
                    estado.participacoes().put(chave,
                            new Participacao(txId, coordenador, operacao, ABORTADO, motivo));
                    voto = "NAO";
                } else {
                    if ("DEBITO".equals(operacao.tipo)) {
                        // o dinheiro continua no saldo, mas fica "travado"
                        conta.setReservado(conta.getReservado() + operacao.valor);
                    }
                    estado.participacoes().put(chave,
                            new Participacao(txId, coordenador, operacao, PREPARADO, null));
                    voto = "SIM";
                }
                estado.salvar(); // promessa (ou recusa) durável ANTES de responder
                votoNovo = true;
            }
        }

        if (votoNovo) {
            Map<String, Object> detalhes = new LinkedHashMap<>();
            detalhes.put("txId", txId);
            detalhes.put("tipo", operacao.tipo);
            detalhes.put("idConta", operacao.idConta);
            detalhes.put("valor", operacao.valor);
            if (motivo != null) {
                detalhes.put("motivo", motivo);
            }
            registrar("SIM".equals(voto) ? "2PC_VOTO_SIM" : "2PC_VOTO_NAO", relogio.eventoLocal(), detalhes);

            if ("SIM".equals(voto)) {
                // caiu depois de se comprometer em disco, antes de responder
                FalhasInjetadas.falhar("participante-apos-votar");
            }
        }

        Map<String, Object> resposta = new LinkedHashMap<>();
        resposta.put("voto", voto);
        if (motivo != null) {
            resposta.put("motivo", motivo);
        }
        resposta.put("vetorEnvio", relogio.aoEnviar());
        return resposta;
    }

    // =====================================================
    // FASE 2: decisão
    // =====================================================

    /**
     * O coordenador comunica a decisão final. Aplica (ou descarta) as operações
     * preparadas desta transação. Idempotente: receber a mesma decisão duas
     * vezes é seguro, porque só operações ainda PREPARADO mudam.
     *
     * @return null se ok; mensagem de erro se a transação é desconhecida e a
     *         decisão é COMMIT
     */
    public String decidir(String txId, String decisao, int[] vetorEnvio) {
        if (vetorEnvio != null) {
            relogio.aoReceber(vetorEnvio);
        }

        List<Participacao> minhas = estado.participacoes().values().stream()
                .filter(p -> p.txId.equals(txId))
                .toList();

        if (minhas.isEmpty()) {
            // ABORT de algo que nunca preparei: nada a desfazer
            return "ABORT".equals(decisao) ? null : "Transação desconhecida por este participante.";
        }

        // caiu com a decisão em mãos, sem aplicá-la
        FalhasInjetadas.falhar("participante-antes-de-aplicar");

        int[] vetor = relogio.eventoLocal();
        StringBuilder aplicadas = new StringBuilder();

        synchronized (estado) {
            for (Participacao p : minhas) {
                if (!PREPARADO.equals(p.estado)) {
                    continue; // já aplicada (decisão repetida) ou votou NAO
                }
                Conta conta = estado.contas().get(p.operacao.idConta);
                double valor = p.operacao.valor;
                boolean debito = "DEBITO".equals(p.operacao.tipo);

                if ("COMMIT".equals(decisao)) {
                    if (debito) {
                        conta.setSaldo(conta.getSaldo() - valor);
                        conta.setReservado(conta.getReservado() - valor);
                        conta.registrarTransacao("TRANSFERENCIA_DEBITO", valor, vetor);
                    } else {
                        conta.setSaldo(conta.getSaldo() + valor);
                        conta.registrarTransacao("TRANSFERENCIA_CREDITO", valor, vetor);
                    }
                    p.estado = COMMITADO;
                } else {
                    if (debito) {
                        conta.setReservado(conta.getReservado() - valor); // libera a reserva
                    }
                    p.estado = ABORTADO;
                }
                aplicadas.append(p.operacao.tipo).append(' ');
            }
            // saldo, reserva e estado da transação mudam juntos, de forma atômica
            estado.salvar();
        }

        if (!aplicadas.isEmpty()) {
            Map<String, Object> detalhes = new LinkedHashMap<>();
            detalhes.put("txId", txId);
            detalhes.put("operacoes", aplicadas.toString().trim());
            registrar("2PC_" + decisao + "_APLICADO", vetor, detalhes);
        }
        return null;
    }

    // =====================================================
    // Participante em dúvida
    // =====================================================

    /**
     * Se este participante votou SIM e nunca recebeu a decisão (o coordenador
     * caiu, a rede falhou...), ele está "em dúvida": não pode decidir sozinho.
     * Só resta perguntar ao coordenador, repetidamente, até conseguir resposta.
     */
    void resolverEmDuvida() {
        if (!resolvendo.compareAndSet(false, true)) {
            return;
        }
        try {
            List<Participacao> emDuvida = estado.participacoes().values().stream()
                    .filter(p -> PREPARADO.equals(p.estado))
                    .toList();

            for (Participacao p : emDuvida) {
                String url = AgenciaConfig.urlDe(p.coordenador) + "/2pc/status/" + p.txId;
                try {
                    ClienteInterno.Resposta resposta = clienteInterno.get(url, TIMEOUT);
                    if (!resposta.sucesso()) {
                        throw new IOException("HTTP " + resposta.status());
                    }
                    Object decisao = resposta.corpo().get("decisao");
                    if ("COMMIT".equals(decisao) || "ABORT".equals(decisao)) {
                        registrar("2PC_RESOLVIDA_POR_CONSULTA", relogio.eventoLocal(),
                                Map.of("txId", p.txId, "decisao", decisao));
                        decidir(p.txId, (String) decisao, null);
                        synchronized (avisouBloqueio) {
                            avisouBloqueio.remove(p.txId);
                        }
                    }
                    // EM_ANDAMENTO: o coordenador ainda está decidindo; tenta de novo depois
                } catch (IOException | InterruptedException | RuntimeException erro) {
                    boolean primeiraVez;
                    synchronized (avisouBloqueio) {
                        primeiraVez = avisouBloqueio.add(p.txId);
                    }
                    if (primeiraVez) {
                        registrar("2PC_BLOQUEADA_AGUARDANDO_COORDENADOR", relogio.eventoLocal(),
                                Map.of("txId", p.txId, "coordenador", p.coordenador));
                    }
                }
            }
        } finally {
            resolvendo.set(false);
        }
    }

    @EventListener(ApplicationReadyEvent.class)
    public void iniciarResolucao() {
        agendador.scheduleWithFixedDelay(() -> {
            try {
                resolverEmDuvida();
            } catch (Exception erro) {
                // uma exceção não tratada cancelaria o agendamento para sempre
                System.err.println("[2PC] Erro na resolução de dúvidas: " + erro.getMessage());
            }
        }, 0, INTERVALO_RESOLUCAO_MS, TimeUnit.MILLISECONDS);
    }

    private void registrar(String tipo, int[] vetor, Map<String, Object> detalhes) {
        try {
            registro.registrar(tipo, vetor, detalhes);
        } catch (IOException erro) {
            System.err.println("[2PC] Erro ao registrar evento: " + erro.getMessage());
        }
    }
}
