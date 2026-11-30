package com.iceibank.agencia.controller;

import java.util.LinkedHashMap;
import java.util.Map;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.config.AgenciaConfig;
import com.iceibank.agencia.model.BullyMensagem;
import com.iceibank.agencia.services.BullyService;
import com.iceibank.agencia.services.RelogioVetorial;

@RestController
@RequestMapping("/bully")
public class BullyController {

    private final BullyService bullyService;
    private final RelogioVetorial relogioVetorial;

    public BullyController(
            BullyService bullyService,
            RelogioVetorial relogioVetorial
    ) {
        this.bullyService = bullyService;
        this.relogioVetorial = relogioVetorial;
    }

    private static boolean vetorValido(int[] vetor) {
        return vetor != null && vetor.length == AgenciaConfig.NUMERO_AGENCIAS;
    }

    @PostMapping("/eleicao")
    public ResponseEntity<Void> receberEleicao(
            @RequestBody BullyMensagem mensagem
    ) {
        if (mensagem.origemId() == null || !vetorValido(mensagem.vetorEnvio())) {
            return ResponseEntity.badRequest().build();
        }

        bullyService.receberEleicao(
                mensagem.origemId(),
                mensagem.vetorEnvio()
        );

        // 200 = "OK, estou viva e vou conduzir a eleição"
        return ResponseEntity.ok().build();
    }

    @PostMapping("/coordenador")
    public ResponseEntity<Void> receberCoordenador(
            @RequestBody BullyMensagem mensagem
    ) {
        if (mensagem.liderId() == null || !vetorValido(mensagem.vetorEnvio())) {
            return ResponseEntity.badRequest().build();
        }

        bullyService.receberCoordenador(
                mensagem.liderId(),
                mensagem.vetorEnvio()
        );

        return ResponseEntity.ok().build();
    }

    @GetMapping("/lider")
    public ResponseEntity<Map<String, Object>> consultarLider() {

        // LinkedHashMap porque liderAtual pode ser null (sem líder conhecida)
        Map<String, Object> resposta = new LinkedHashMap<>();
        resposta.put("idAgencia", bullyService.obterIdAgencia());
        resposta.put("liderAtual", bullyService.obterLiderAtual());

        return ResponseEntity.ok(resposta);
    }

    /**
     * Funcionalidade adicional (Sprint 3): estado do Bully nesta agência,
     * usado pelo painel "saúde do cluster" do app. Leitura pura: não
     * incrementa o relógio vetorial.
     */
    @GetMapping("/status")
    public ResponseEntity<Map<String, Object>> consultarStatus() {

        Map<String, Object> resposta = new LinkedHashMap<>();
        resposta.put("idAgencia", bullyService.obterIdAgencia());
        resposta.put("liderAtual", bullyService.obterLiderAtual());
        resposta.put("eleicaoEmAndamento", bullyService.eleicaoEmAndamento());
        resposta.put("vetorAtual", relogioVetorial.obterVetorAtual());
        resposta.put("historicoLideres", bullyService.obterHistorico());

        return ResponseEntity.ok(resposta);
    }
}
