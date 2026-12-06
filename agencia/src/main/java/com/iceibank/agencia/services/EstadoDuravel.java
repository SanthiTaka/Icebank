package com.iceibank.agencia.services;

import java.io.IOException;
import java.io.UncheckedIOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Component;

import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;
import com.iceibank.agencia.model.Coordenacao;
import com.iceibank.agencia.model.Participacao;

/**
 * Sprint 4 - Parte A: estado durável da agência.
 *
 * Tudo que precisa sobreviver a uma queda (contas, reservas e o estado das
 * transações distribuídas) vive em UM único arquivo por agência. Assim, uma
 * mudança de saldo e a mudança do estado da transação são gravadas juntas,
 * ou nenhuma das duas.
 *
 * A gravação é atômica: escreve num arquivo temporário, força a gravação em
 * disco (FileChannel.force = fsync) e só então troca o nome para o arquivo
 * definitivo (Files.move com ATOMIC_MOVE).
 *
 * Concorrência: em Java cada requisição roda numa thread do Tomcat. Quem
 * altera o estado faz isso dentro de synchronized (estado), e salvar() também
 * é synchronized no mesmo objeto, então ninguém grava um estado pela metade.
 * Regra para evitar deadlock: nunca chamar o RelogioVetorial segurando o lock
 * do estado (quem precisar dos dois pega o relógio primeiro).
 */
@Component
public class EstadoDuravel {

    /** Formato do arquivo em disco. */
    public static class Arquivo {
        public List<Conta> contas = new ArrayList<>();
        public List<Coordenacao> coordenacoes = new ArrayList<>();
        public List<Participacao> participacoes = new ArrayList<>();
    }

    private final Path caminho;
    private final ObjectMapper mapper = new ObjectMapper()
            .configure(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES, false);

    private final Map<Long, Conta> contas = new ConcurrentHashMap<>();
    private final Map<String, Coordenacao> coordenacoes = new ConcurrentHashMap<>();

    /* chave = txId:tipo (ver Participante2PC) */
    private final Map<String, Participacao> participacoes = new ConcurrentHashMap<>();

    public EstadoDuravel(@Value("${server.port:4093}") int porta) throws IOException {
        int idAgencia = porta - AgenciaConfig.PORTA_BASE;
        Files.createDirectories(AgenciaConfig.DATA_DIR);
        this.caminho = AgenciaConfig.DATA_DIR.resolve("estado-agencia-" + idAgencia + ".json");
        carregar();
    }

    private void carregar() throws IOException {
        if (!Files.exists(caminho)) {
            System.out.println("[ESTADO] Nenhum estado salvo em " + caminho + ": começando vazio.");
            return;
        }
        Arquivo dados = mapper.readValue(caminho.toFile(), Arquivo.class);
        dados.contas.forEach(conta -> contas.put(conta.getId(), conta));
        dados.coordenacoes.forEach(c -> coordenacoes.put(c.txId, c));
        dados.participacoes.forEach(p -> participacoes.put(p.txId + ":" + p.operacao.tipo, p));
        System.out.println(
                "[ESTADO] Estado carregado de " + caminho + ": " + contas.size() + " conta(s), "
                        + coordenacoes.size() + " coordenação(ões), "
                        + participacoes.size() + " participação(ões)."
        );
    }

    /** Grava o estado inteiro de forma atômica (temporário + fsync + rename). */
    public synchronized void salvar() {
        Arquivo dados = new Arquivo();
        dados.contas = new ArrayList<>(contas.values());
        dados.coordenacoes = new ArrayList<>(coordenacoes.values());
        dados.participacoes = new ArrayList<>(participacoes.values());

        Path temporario = caminho.resolveSibling(caminho.getFileName() + ".tmp");
        try {
            byte[] bytes = mapper.writeValueAsBytes(dados);
            try (FileChannel canal = FileChannel.open(
                    temporario,
                    StandardOpenOption.CREATE,
                    StandardOpenOption.WRITE,
                    StandardOpenOption.TRUNCATE_EXISTING
            )) {
                ByteBuffer buffer = ByteBuffer.wrap(bytes);
                while (buffer.hasRemaining()) {
                    canal.write(buffer);
                }
                canal.force(true); // fsync: os bytes estão no disco, não só no cache
            }
            Files.move(
                    temporario,
                    caminho,
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING
            );
        } catch (IOException erro) {
            // Sem conseguir gravar, a agência não pode prometer nada: falha alto.
            throw new UncheckedIOException("Falha ao gravar o estado em " + caminho, erro);
        }
    }

    public Map<Long, Conta> contas() {
        return contas;
    }

    public Map<String, Coordenacao> coordenacoes() {
        return coordenacoes;
    }

    public Map<String, Participacao> participacoes() {
        return participacoes;
    }
}
