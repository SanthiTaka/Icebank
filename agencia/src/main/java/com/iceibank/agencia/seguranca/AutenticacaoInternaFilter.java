package com.iceibank.agencia.seguranca;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;

import org.springframework.stereotype.Component;
import org.springframework.web.filter.OncePerRequestFilter;

import com.iceibank.agencia.config.AgenciaConfig;

import jakarta.servlet.FilterChain;
import jakarta.servlet.ServletException;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;

/**
 * Sprint 4 - Parte A: protege as rotas que só OUTRAS AGÊNCIAS deveriam chamar
 * (mensagens do Bully e todo o 2PC). Elas exigem o cabeçalho x-token-interno
 * com o segredo compartilhado entre as agências (variável TOKEN_INTERNO).
 *
 * Continuam públicas: GET /bully/lider e GET /bully/status, que o frontend e
 * o app Flutter do Sprint 3 consultam para mostrar a líder. Fechar essas
 * rotas quebraria os clientes.
 *
 * As rotas internas não usam o JWT dos clientes (ficam em permitAll no
 * SecurityConfig): quem chama é outra agência, não uma pessoa logada.
 */
@Component
public class AutenticacaoInternaFilter extends OncePerRequestFilter {

    public static final String CABECALHO = "x-token-interno";

    public static boolean ehRotaInterna(HttpServletRequest requisicao) {
        String caminho = requisicao.getRequestURI();
        if (caminho.startsWith("/2pc/")) {
            return true;
        }
        return "POST".equals(requisicao.getMethod())
                && (caminho.equals("/bully/eleicao") || caminho.equals("/bully/coordenador"));
    }

    @Override
    protected boolean shouldNotFilter(HttpServletRequest requisicao) {
        return !ehRotaInterna(requisicao);
    }

    @Override
    protected void doFilterInternal(
            HttpServletRequest requisicao,
            HttpServletResponse resposta,
            FilterChain cadeia
    ) throws ServletException, IOException {

        String recebido = requisicao.getHeader(CABECALHO);

        if (recebido == null || !iguais(recebido, AgenciaConfig.TOKEN_INTERNO)) {
            resposta.setStatus(HttpServletResponse.SC_UNAUTHORIZED);
            resposta.setContentType("application/json;charset=UTF-8");
            resposta.getWriter().write("{\"erro\":\"Token interno ausente ou inválido.\"}");
            return;
        }

        cadeia.doFilter(requisicao, resposta);
    }

    /* comparação em tempo constante: não revela quantos caracteres acertou */
    private static boolean iguais(String a, String b) {
        return MessageDigest.isEqual(
                a.getBytes(StandardCharsets.UTF_8),
                b.getBytes(StandardCharsets.UTF_8)
        );
    }
}
