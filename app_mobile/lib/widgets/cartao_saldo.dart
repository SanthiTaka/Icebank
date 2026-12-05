import 'package:flutter/material.dart';

import '../config.dart';
import '../models/conta_local.dart';
import '../tema.dart';

/// Cartão de saldo: o "bloco de gelo" do ICEIBank. Mostra o saldo (ou o
/// saldo provisório, quando há operações pendentes) e o relógio vetorial
/// da agência dona da conta.
class CartaoSaldo extends StatelessWidget {
  const CartaoSaldo({
    super.key,
    required this.conta,
    required this.saldoProvisorio,
    required this.pendentes,
    required this.lidaOnline,
  });

  final ContaLocal? conta;
  final double? saldoProvisorio;
  final int pendentes;
  final bool lidaOnline;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Cores.abismoClaro, Cores.abismo],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x330B1B3F),
            blurRadius: 24,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(
          children: [
            const Positioned.fill(child: CustomPaint(painter: FacetasGelo())),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 22),
              child: conta == null ? _vazio(context) : _comConta(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _vazio(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.ac_unit, color: Cores.gelo, size: 28),
        const SizedBox(height: 18),
        Text(
          'Nenhuma conta aberta',
          style: texto.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Consulte uma conta pelo número ou crie uma nova para ver o saldo aqui.',
          style: texto.bodyMedium?.copyWith(color: Colors.white70),
        ),
      ],
    );
  }

  Widget _comConta(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    final c = conta!;
    final temPendentes = pendentes > 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.titular.isEmpty ? 'Conta ${c.id}' : c.titular,
                    style: texto.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    'Conta ${c.id}',
                    style: texto.bodySmall?.copyWith(color: Colors.white60),
                  ),
                ],
              ),
            ),
            _Etiqueta(
              texto: 'Agência ${c.agencia}',
              fundo: Colors.white.withValues(alpha: 0.12),
              cor: Colors.white,
            ),
          ],
        ),
        const SizedBox(height: 26),
        Text(
          temPendentes ? 'Saldo provisório' : 'Saldo disponível',
          style: texto.bodyMedium?.copyWith(color: Colors.white70),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            formatarReais(temPendentes ? saldoProvisorio ?? c.saldo : c.saldo),
            style: estiloValor(
              40,
              cor: temPendentes ? Cores.pendente : Colors.white,
            ),
          ),
        ),
        if (temPendentes) ...[
          const SizedBox(height: 8),
          _Etiqueta(
            texto: '$pendentes pendente(s) de sincronização · confirmado pela '
                'agência: ${formatarReais(c.saldo)}',
            fundo: Cores.pendente.withValues(alpha: 0.18),
            cor: Cores.pendente,
          ),
        ],
        const SizedBox(height: 22),
        Wrap(
          spacing: 16,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  lidaOnline ? Icons.cloud_done_outlined : Icons.cloud_off,
                  size: 16,
                  color: lidaOnline ? Cores.gelo : Cores.pendente,
                ),
                const SizedBox(width: 6),
                Text(
                  lidaOnline
                      ? 'Atualizado às ${formatarHora(c.atualizadoEm)}'
                      : 'Offline: dado de ${formatarHora(c.atualizadoEm)}',
                  style: texto.bodySmall?.copyWith(color: Colors.white70),
                ),
              ],
            ),
            VetorCubos(vetor: c.vetorAtual, destaque: c.agencia),
          ],
        ),
      ],
    );
  }
}

/// O relógio vetorial desenhado como cubos de gelo: um por agência, com a
/// posição da agência dona da conta em destaque.
class VetorCubos extends StatelessWidget {
  const VetorCubos({super.key, required this.vetor, required this.destaque});

  final List<int> vetor;
  final int destaque;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Tooltip(
      message: 'Relógio vetorial da agência no momento da leitura',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'relógio',
            style: texto.bodySmall?.copyWith(color: Colors.white60),
          ),
          const SizedBox(width: 8),
          for (var i = 0; i < vetor.length; i++)
            Container(
              margin: const EdgeInsets.only(left: 4),
              constraints: const BoxConstraints(minWidth: 30),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: BoxDecoration(
                color: i == destaque
                    ? Cores.gelo
                    : Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${vetor[i]}',
                textAlign: TextAlign.center,
                style: estiloValor(
                  13,
                  cor: i == destaque ? Cores.abismo : Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta({required this.texto, required this.fundo, required this.cor});

  final String texto;
  final Color fundo;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fundo,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        texto,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: cor,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// Facetas translúcidas, como um bloco de gelo cortado. Fixas (sem
/// aleatoriedade), em proporção ao tamanho do cartão.
class FacetasGelo extends CustomPainter {
  const FacetasGelo();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    void faceta(List<Offset> pontos, double alfa) {
      final caminho = Path()..addPolygon(pontos, true);
      canvas.drawPath(
        caminho,
        Paint()..color = Colors.white.withValues(alpha: alfa),
      );
    }

    faceta([Offset(w * 0.55, 0), Offset(w, 0), Offset(w, h * 0.45)], 0.06);
    faceta([Offset(w * 0.70, 0), Offset(w, h * 0.45), Offset(w * 0.62, h * 0.55)], 0.04);
    faceta([Offset(w * 0.62, h * 0.55), Offset(w, h * 0.45), Offset(w, h)], 0.05);
    faceta([Offset(w * 0.40, h), Offset(w * 0.62, h * 0.55), Offset(w, h)], 0.03);

    final aresta = Paint()
      ..color = Cores.gelo.withValues(alpha: 0.18)
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(w * 0.55, 0), Offset(w * 0.62, h * 0.55), aresta);
    canvas.drawLine(Offset(w * 0.62, h * 0.55), Offset(w, h * 0.45), aresta);
    canvas.drawLine(Offset(w * 0.62, h * 0.55), Offset(w * 0.40, h), aresta);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
