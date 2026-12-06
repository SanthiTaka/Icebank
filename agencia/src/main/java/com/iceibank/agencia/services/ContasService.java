package com.iceibank.agencia.services;

import java.util.ArrayList;
import java.util.List;
import java.util.OptionalLong;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;

/**
 * Contas da agência. Até o Sprint 3 elas viviam num Map em memória; no
 * Sprint 4 vivem no EstadoDuravel, e toda operação que muda saldo grava o
 * estado em disco (estado.salvar()) antes de responder.
 */
@Service
public class ContasService {

    private final EstadoDuravel estado;

    private final int idAgencia;

    public ContasService(
            @Value("${server.port:4093}") int porta,
            EstadoDuravel estado
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.estado = estado;
    }

    public int getIdAgencia() {
        return idAgencia;
    }

    public boolean pertenceAEstaAgencia(Long idConta) {
        return AgenciaConfig.agenciaResponsavel(idConta.intValue()) == idAgencia;
    }

    /** Próximo id da partição desta agência: idAgencia, idAgencia+3, idAgencia+6... */
    private long proximoId() {
        OptionalLong maior = estado.contas().keySet().stream()
                .mapToLong(Long::longValue)
                .max();
        return maior.isPresent()
                ? maior.getAsLong() + AgenciaConfig.NUMERO_AGENCIAS
                : idAgencia;
    }

    /**
     * Cria a conta. Se o id vier preenchido, ele precisa pertencer a esta
     * agência (id % 3) e não pode existir ainda; se vier vazio, a agência
     * gera o próximo id da sua partição.
     */
    public Conta criar(Conta conta) {
        synchronized (estado) {
            Long id = conta.getId();

            if (id != null) {
                if (!pertenceAEstaAgencia(id)) {
                    throw new IllegalArgumentException(
                            "Conta " + id + " não pertence a esta agência."
                    );
                }
                if (estado.contas().containsKey(id)) {
                    throw new IllegalStateException("Conta já existe.");
                }
            } else {
                conta.setId(proximoId());
            }

            conta.setReservado(0); // ninguém cria conta já com reserva
            estado.contas().put(conta.getId(), conta);
            estado.salvar();
            return conta;
        }
    }

    public List<Conta> listar() {
        return new ArrayList<>(estado.contas().values());
    }

    public Conta buscar(Long id) {
        return estado.contas().get(id);
    }

    public Conta atualizar(Long id, Conta dados) {
        synchronized (estado) {
            Conta conta = estado.contas().get(id);
            if (conta == null) {
                return null;
            }
            conta.setTitular(dados.getTitular());
            conta.setSaldo(dados.getSaldo());
            estado.salvar();
            return conta;
        }
    }

    public Conta excluir(Long id) {
        synchronized (estado) {
            Conta conta = estado.contas().remove(id);
            if (conta != null) {
                estado.salvar();
            }
            return conta;
        }
    }

    public Conta depositar(Long id, double valor) {
        synchronized (estado) {
            Conta conta = estado.contas().get(id);
            if (conta == null) {
                return null;
            }
            conta.setSaldo(conta.getSaldo() + valor);
            estado.salvar();
            return conta;
        }
    }

    /**
     * Saque/débito atômico: a checagem de saldo e o débito acontecem sob o
     * mesmo lock. A partir do Sprint 4 a checagem usa o saldo DISPONÍVEL
     * (saldo menos o que está reservado por transações 2PC em andamento).
     * Retorna null se a conta não existir ou se o saldo for insuficiente.
     */
    public Conta sacar(Long id, double valor) {
        synchronized (estado) {
            Conta conta = estado.contas().get(id);
            if (conta == null || SaldoUtil.saldoDisponivel(conta) < valor) {
                return null;
            }
            conta.setSaldo(conta.getSaldo() - valor);
            estado.salvar();
            return conta;
        }
    }

    /** Acrescenta uma linha ao extrato da conta e grava o estado. */
    public void registrarTransacao(Conta conta, String tipo, double valor, int[] vetor) {
        synchronized (estado) {
            conta.registrarTransacao(tipo, valor, vetor);
            estado.salvar();
        }
    }
}
