package com.iceibank.agencia.controller;

import java.io.IOException;
import java.lang.management.ManagementFactory;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.time.Instant;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.Conta;
import com.iceibank.agencia.services.BullyService;
import com.iceibank.agencia.services.EstadoDuravel;
import com.iceibank.agencia.services.EventosNuvem;

/**
 * Sprint 4 - funcionalidade adicional: GET /saude.
 *
 * Diz, numa só chamada, se a agência está em condições de participar do 2PC e
 * o que está pendente nela. É público (sem JWT nem token interno) porque o
 * healthcheck do Docker o chama de dentro do container.
 *
 * status:
 * - UP (200): tudo certo.
 * - DEGRADADO (200): a agência funciona, mas há algo para olhar: sem líder
 *   conhecida, transações em dúvida (dinheiro reservado esperando decisão),
 *   coordenações ainda não concluídas ou a última publicação na nuvem falhou.
 *   Não adianta o Docker reiniciar a agência nesses casos (o problema está
 *   em outra agência ou na nuvem), por isso a resposta continua 200.
 * - DOWN (503): a agência não consegue gravar no disco de estado. Sem gravar,
 *   ela não pode votar SIM nem registrar uma decisão (as promessas do 2PC têm
 *   de ser duráveis), então o Docker deve considerá-la "unhealthy".
 *
 * Nada aqui gera tráfego para as outras agências: a resposta é rápida e o
 * healthcheck não depende da rede.
 */
@RestController
public class SaudeController {

    /* abaixo disso, a próxima gravação do estado pode falhar */
    private static final long ESPACO_MINIMO_BYTES = 10L * 1024 * 1024;

    private final int idAgencia;
    private final BullyService bully;
    private final EstadoDuravel estado;
    private final EventosNuvem nuvem;

    public SaudeController(
            @Value("${server.port:4093}") int porta,
            BullyService bully,
            EstadoDuravel estado,
            EventosNuvem nuvem
    ) {
        this.idAgencia = porta - AgenciaConfig.PORTA_BASE;
        this.bully = bully;
        this.estado = estado;
        this.nuvem = nuvem;
    }

    @GetMapping("/saude")
    public ResponseEntity<Map<String, Object>> saude() {
        List<String> alertas = new ArrayList<>();

        // ---- disco: grava e apaga um arquivo de teste na pasta do estado ----
        Map<String, Object> disco = new LinkedHashMap<>();
        Path pasta = AgenciaConfig.DATA_DIR;
        boolean discoOk;
        try {
            Path teste = pasta.resolve(".saude-" + idAgencia);
            Files.writeString(teste, Instant.now().toString(), StandardCharsets.UTF_8,
                    StandardOpenOption.CREATE, StandardOpenOption.TRUNCATE_EXISTING, StandardOpenOption.WRITE);
            Files.delete(teste);
            long livre = Files.getFileStore(pasta).getUsableSpace();
            disco.put("livreMB", livre / (1024 * 1024));
            discoOk = livre >= ESPACO_MINIMO_BYTES;
            if (!discoOk) {
                alertas.add("Pouco espaço livre em " + pasta + ".");
            }
        } catch (IOException | RuntimeException erro) {
            discoOk = false;
            disco.put("erro", erro.getClass().getSimpleName() + ": " + erro.getMessage());
            alertas.add("Não foi possível gravar em " + pasta + ".");
        }
        disco.put("ok", discoOk);
        disco.put("pasta", pasta.toString());

        // ---- eleição (Bully) ----
        Integer lider = bully.obterLiderAtual();
        Map<String, Object> eleicao = new LinkedHashMap<>();
        eleicao.put("lider", lider);
        eleicao.put("souLider", lider != null && lider == idAgencia);
        eleicao.put("eleicaoEmAndamento", bully.eleicaoEmAndamento());
        if (lider == null) {
            alertas.add("Nenhuma líder conhecida: transferências recebem 503 até a eleição terminar.");
        }

        // ---- 2PC: o que ainda não terminou nesta agência ----
        long emDuvida = estado.participacoes().values().stream()
                .filter(p -> "PREPARADO".equals(p.estado)).count();
        long coordPendentes = estado.coordenacoes().values().stream()
                .filter(c -> !"CONCLUIDA".equals(c.estado)).count();
        double reservado = estado.contas().values().stream()
                .mapToDouble(Conta::getReservado).sum();
        Map<String, Object> tpc = new LinkedHashMap<>();
        tpc.put("participacoesEmDuvida", emDuvida);
        tpc.put("coordenacoesPendentes", coordPendentes);
        tpc.put("valorReservado", reservado);
        tpc.put("contas", estado.contas().size());
        if (emDuvida > 0) {
            alertas.add(emDuvida + " participação(ões) em dúvida, aguardando a decisão do coordenador"
                    + (reservado > 0 ? String.format(" (R$ %.2f reservado)", reservado) : "") + ".");
        }
        if (coordPendentes > 0) {
            alertas.add(coordPendentes + " coordenação(ões) ainda sem confirmação de todos os participantes.");
        }

        // ---- nuvem (Parte F) ----
        Map<String, Object> nuvemInfo = new LinkedHashMap<>();
        nuvemInfo.put("ativa", nuvem.ativa());
        nuvemInfo.put("ultimaPublicacao", nuvem.ultimaPublicacao());
        nuvemInfo.put("ultimaPublicacaoEm", nuvem.ultimaPublicacaoEm());
        if ("FALHOU".equals(nuvem.ultimaPublicacao())) {
            alertas.add("A última publicação no SNS falhou: o comprovante dessa transferência não foi gerado.");
        }

        String status = !discoOk ? "DOWN" : alertas.isEmpty() ? "UP" : "DEGRADADO";

        Map<String, Object> corpo = new LinkedHashMap<>();
        corpo.put("agencia", idAgencia);
        corpo.put("status", status);
        corpo.put("alertas", alertas);
        corpo.put("disco", disco);
        corpo.put("eleicao", eleicao);
        corpo.put("transacoes2pc", tpc);
        corpo.put("nuvem", nuvemInfo);
        corpo.put("noArHaSegundos", ManagementFactory.getRuntimeMXBean().getUptime() / 1000);
        corpo.put("verificadoEm", Instant.now().toString());

        // charset explícito: sem ele, clientes como o PowerShell 5.1 leem os
        // acentos dos alertas como ISO-8859-1
        return ResponseEntity.status(discoOk ? HttpStatus.OK : HttpStatus.SERVICE_UNAVAILABLE)
                .contentType(new MediaType(MediaType.APPLICATION_JSON, StandardCharsets.UTF_8))
                .body(corpo);
    }
}
