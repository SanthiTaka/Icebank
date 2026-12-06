import 'package:flutter/material.dart';

import '../config.dart';
import '../models/operacao_pendente.dart';
import '../services/banco_repositorio.dart';
import '../tema.dart';

/// Fila de operações feitas offline. Cada item mostra o status:
/// - PENDENTE: esperando conexão (sincroniza sozinho ao reconectar)
/// - CONFLITO: a agência respondeu 409; mostra o estado real da conta e
///   deixa a pessoa decidir entre reaplicar ou descartar
/// - RECUSADA: a agência recusou (ex.: saldo insuficiente de verdade)
class PainelPendentes extends StatelessWidget {
  const PainelPendentes({super.key, required this.banco});

  final BancoRepositorio banco;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: banco,
      builder: (context, _) {
        final pendentes = banco.pendentes;

        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Operações pendentes (${pendentes.length})',
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    if (banco.sincronizando)
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      IconButton(
                        tooltip: 'Sincronizar agora',
                        onPressed: pendentes.isEmpty ? null : banco.sincronizar,
                        icon: const Icon(Icons.sync),
                      ),
                  ],
                ),
                if (pendentes.isEmpty)
                  const Text('Tudo sincronizado. Operações feitas sem conexão aparecem aqui.'),
                for (final op in pendentes) _ItemPendente(op: op, banco: banco),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ItemPendente extends StatelessWidget {
  const _ItemPendente({required this.op, required this.banco});

  final OperacaoPendente op;
  final BancoRepositorio banco;

  @override
  Widget build(BuildContext context) {
    final (String rotulo, Color cor, IconData icone) = switch (op.status) {
      StatusPendente.pendente => (
          'Pendente',
          Cores.pendente.withValues(alpha: 0.14),
          Icons.schedule,
        ),
      StatusPendente.conflito => (
          'Conflito (409)',
          Cores.erro.withValues(alpha: 0.10),
          Icons.warning_amber,
        ),
      StatusPendente.falhou => (
          'Recusada',
          Cores.neve,
          Icons.block,
        ),
    };

    final contaReal = op.contaServidor;

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icone, size: 20),
              const SizedBox(width: 8),
              Text(rotulo, style: const TextStyle(fontWeight: FontWeight.bold)),
              const Spacer(),
              Text(formatarHora(op.criadaEm)),
            ],
          ),
          const SizedBox(height: 4),
          Text(op.descricao),
          Text(
            'vetor conhecido: ${op.vetorConhecido}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (op.mensagem != null) ...[
            const SizedBox(height: 4),
            Text(op.mensagem!),
          ],
          if (op.status == StatusPendente.conflito) ...[
            const SizedBox(height: 8),
            Text(
              contaReal == null
                  ? 'A agência informou que a conta mudou enquanto o app estava offline.'
                  : 'Estado REAL da conta ${contaReal.id} na agência: saldo '
                      '${formatarReais(contaReal.saldo)} · vetor ${contaReal.vetorAtual}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: () => banco.reaplicar(op),
                  icon: const Icon(Icons.replay),
                  label: const Text('Aplicar mesmo assim'),
                ),
                OutlinedButton.icon(
                  onPressed: () => banco.descartar(op),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Descartar'),
                ),
              ],
            ),
          ],
          if (op.status == StatusPendente.falhou)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => banco.descartar(op),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Remover'),
              ),
            ),
        ],
      ),
    );
  }
}
