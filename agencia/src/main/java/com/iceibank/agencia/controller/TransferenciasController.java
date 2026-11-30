package com.iceibank.agencia.controller;

import java.io.IOException;
import java.util.Map;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import com.iceibank.agencia.services.TransferenciasService;

@RestController
@RequestMapping("/transferencias")
public class TransferenciasController {

    private final TransferenciasService transferenciasService;

    public TransferenciasController(
            TransferenciasService transferenciasService
    ) {
        this.transferenciasService = transferenciasService;
    }

    @PostMapping
    public ResponseEntity<?> transferir(
            @RequestBody Map<String, Object> dados
    ) throws IOException {

        if (!(dados.get("idOrigem") instanceof Number origem)
                || !(dados.get("idDestino") instanceof Number destino)
                || !(dados.get("valor") instanceof Number valor)) {
            return ResponseEntity.badRequest().body(
                    Map.of("erro", "Informe idOrigem, idDestino e valor.")
            );
        }

        TransferenciasService.Resultado resultado =
                transferenciasService.transferir(
                        origem.longValue(),
                        destino.longValue(),
                        valor.doubleValue()
                );

        return ResponseEntity
                .status(resultado.status())
                .body(resultado.corpo());
    }
}
