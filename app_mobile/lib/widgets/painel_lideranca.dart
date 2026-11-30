import 'package:flutter/material.dart';

import '../config.dart';
import '../services/lideranca_service.dart';

/// Mostra qual agência é a líder atual (algoritmo de Bully no backend).
/// Atualiza sozinho a cada [Config.intervaloLideranca], sem ação do usuário.
class PainelLideranca extends StatelessWidget {
  const PainelLideranca({super.key, required this.lideranca});

  final LiderancaService lideranca;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lideranca,
      builder: (context, _) {
        final cores = Theme.of(context).colorScheme;
        final lider = lideranca.liderAtual;

        final String titulo;
        final Color corFundo;
        final IconData icone;

        if (lideranca.semResposta) {
          titulo = 'Nenhuma agência respondeu';
          corFundo = cores.errorContainer;
          icone = Icons.cloud_off;
        } else if (lider == null) {
          titulo = lideranca.ultimaAtualizacao == null
              ? 'Consultando líder...'
              : 'Eleição em andamento (sem líder no momento)';
          corFundo = cores.tertiaryContainer;
          icone = Icons.how_to_vote;
        } else {
          titulo = 'Líder atual: Agência $lider';
          corFundo = cores.primaryContainer;
          icone = Icons.workspace_premium;
        }

        final atualizado = lideranca.ultimaAtualizacao;

        return Card(
          color: corFundo,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icone, size: 36),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            titulo,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (lideranca.agenciaConsultada != null)
                                'informado pela Agência ${lideranca.agenciaConsultada}',
                              if (atualizado != null)
                                'atualizado às ${formatarHora(atualizado)}',
                              'consulta a cada ${Config.intervaloLideranca.inSeconds}s',
                            ].join(' · '),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // ---- Funcionalidade adicional: saúde do cluster ----
                const SizedBox(height: 12),
                Text(
                  'Agências ativas: ${lideranca.quantidadeAtivas} de '
                  '${Config.numeroAgencias}',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final agencia in lideranca.agencias)
                      _ChipAgencia(agencia: agencia, liderAtual: lider),
                  ],
                ),
                if (lideranca.divergencia)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'As agências ainda não concordam sobre a líder '
                      '(transição em andamento - converge no próximo heartbeat).',
                      style: TextStyle(color: cores.error),
                    ),
                  ),
                if (lideranca.historico.isNotEmpty)
                  Theme(
                    data: Theme.of(context)
                        .copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(
                        'Histórico de lideranças (${lideranca.historico.length})',
                      ),
                      children: [
                        for (final troca in lideranca.historico)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '${formatarHora(troca.horario)}  '
                                '${_nome(troca.de)} → ${_nome(troca.para)}',
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _nome(int? agencia) => agencia == null ? 'sem líder' : 'Agência $agencia';

class _ChipAgencia extends StatelessWidget {
  const _ChipAgencia({required this.agencia, required this.liderAtual});

  final EstadoAgencia agencia;
  final int? liderAtual;

  @override
  Widget build(BuildContext context) {
    final ehLider = agencia.ativa && agencia.id == liderAtual;

    final String detalhe;
    if (!agencia.ativa) {
      detalhe = 'fora do ar';
    } else if (ehLider) {
      detalhe = 'LÍDER';
    } else {
      detalhe = 'vê líder: ${agencia.liderInformado ?? '-'}';
    }

    return Chip(
      avatar: Icon(
        agencia.ativa ? Icons.check_circle : Icons.cancel,
        size: 18,
        color: agencia.ativa ? Colors.green.shade700 : Colors.red.shade700,
      ),
      label: Text('Ag. ${agencia.id} · $detalhe'),
      backgroundColor: ehLider ? Colors.amber.shade200 : null,
    );
  }
}
