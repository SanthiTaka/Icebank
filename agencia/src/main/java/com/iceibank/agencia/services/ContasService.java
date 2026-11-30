package com.iceibank.agencia.services;

import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;

@Service
public class ContasService {

    private final Map<Long, Conta> contas = new ConcurrentHashMap<>();

    private final AtomicLong proximoId;

    private final int idAgencia;

    public ContasService(@Value("${server.port:4093}") int porta) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.proximoId = new AtomicLong(idAgencia);
    }

    public int getIdAgencia() {
        return idAgencia;
    }

    public boolean pertenceAEstaAgencia(Long idConta) {
        return AgenciaConfig.agenciaResponsavel(idConta.intValue()) == idAgencia;
    }

    /**
     * Cria a conta. Se o id vier preenchido, ele precisa pertencer a esta
     * agência (id % 3) e não pode existir ainda; se vier vazio, a agência
     * gera o próximo id da sua partição.
     */
    public synchronized Conta criar(Conta conta) {

        Long id = conta.getId();

        if (id != null) {
            if (!pertenceAEstaAgencia(id)) {
                throw new IllegalArgumentException(
                        "Conta " + id + " não pertence a esta agência."
                );
            }
            if (contas.containsKey(id)) {
                throw new IllegalStateException("Conta já existe.");
            }
        } else {
            id = proximoId.getAndAdd(AgenciaConfig.NUMERO_AGENCIAS);
            while (contas.containsKey(id)) {
                id = proximoId.getAndAdd(AgenciaConfig.NUMERO_AGENCIAS);
            }
            conta.setId(id);
        }

        contas.put(id, conta);
        return conta;
    }

    public List<Conta> listar() {
        return new ArrayList<>(contas.values());
    }

    public Conta buscar(Long id) {
        return contas.get(id);
    }

    public synchronized Conta atualizar(Long id, Conta dados) {

        Conta conta = contas.get(id);

        if (conta == null) {
            return null;
        }

        conta.setTitular(dados.getTitular());
        conta.setSaldo(dados.getSaldo());

        return conta;
    }

    public synchronized Conta excluir(Long id) {
        return contas.remove(id);
    }

    public synchronized Conta depositar(Long id, double valor) {

        Conta conta = contas.get(id);

        if (conta == null) {
            return null;
        }

        conta.setSaldo(conta.getSaldo() + valor);

        return conta;
    }

    /**
     * Saque/débito atômico: a checagem de saldo e o débito acontecem sob o
     * mesmo lock, para que duas requisições simultâneas não passem juntas
     * pela verificação de saldo. Retorna null se a conta não existir ou se o
     * saldo for insuficiente.
     */
    public synchronized Conta sacar(Long id, double valor) {

        Conta conta = contas.get(id);

        if (conta == null || conta.getSaldo() < valor) {
            return null;
        }

        conta.setSaldo(conta.getSaldo() - valor);

        return conta;
    }
}
