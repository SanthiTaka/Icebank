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

@RestController
@RequestMapping("/bully")
public class BullyController {

    private final BullyService bullyService;

    public BullyController(BullyService bullyService) {
        this.bullyService = bullyService;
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
}
