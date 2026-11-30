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
            child: Row(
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
          ),
        );
      },
    );
  }
}
