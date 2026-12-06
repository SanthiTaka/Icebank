import 'package:flutter/material.dart';

import '../config.dart';
import '../services/lideranca_service.dart';
import '../tema.dart';

/// Painel do cluster: as 3 agências como nós ligados, com a coroa na líder
/// eleita pelo algoritmo de Bully. Atualiza sozinho a cada
/// [Config.intervaloLideranca] (sem ação do usuário).
///
/// Funcionalidade adicional do Sprint 3: mostra quais agências estão no ar,
/// quem cada uma enxerga como líder e o histórico de trocas de liderança.
class PainelLideranca extends StatelessWidget {
  const PainelLideranca({super.key, required this.lideranca});

  final LiderancaService lideranca;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: lideranca,
      builder: (context, _) {
        final texto = Theme.of(context).textTheme;
        final lider = lideranca.liderAtual;
        final atualizado = lideranca.ultimaAtualizacao;
        final segundos = Config.intervaloLideranca.inSeconds;

        final String titulo;
        final Color corTitulo;
        if (lideranca.semResposta) {
          titulo = 'Nenhuma agência respondeu';
          corTitulo = Cores.erro;
        } else if (lider == null) {
          titulo = atualizado == null
              ? 'Procurando a líder...'
              : 'Eleição em andamento';
          corTitulo = Cores.pendente;
        } else {
          titulo = 'Líder: Agência $lider';
          corTitulo = Cores.grafite;
        }

        return Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Cores.neve,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.hub_outlined, color: Cores.geleira),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            titulo,
                            style: texto.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: corTitulo,
                            ),
                          ),
                          Text(
                            atualizado == null
                                ? 'Consultando as agências a cada $segundos s'
                                : 'Atualizado às ${formatarHora(atualizado)}, '
                                    'nova consulta a cada $segundos s',
                            style: texto.bodySmall?.copyWith(color: Cores.nevoa),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${lideranca.quantidadeAtivas}/${Config.numeroAgencias} no ar',
                      style: texto.labelLarge?.copyWith(
                        color: Cores.nevoa,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                _NosDoCluster(lideranca: lideranca, lider: lider),
                if (lideranca.divergencia)
                  Container(
                    margin: const EdgeInsets.only(top: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Cores.pendente.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.sync_problem, color: Cores.pendente, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'As agências ainda discordam sobre a líder. Elas '
                            'convergem no próximo heartbeat.',
                            style: texto.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 12),
                    title: Text(
                      'Histórico de lideranças (${lideranca.historico.length})',
                      style: texto.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    children: [
                      if (lideranca.historico.isEmpty)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Nenhuma troca registrada ainda.',
                            style: texto.bodySmall?.copyWith(color: Cores.nevoa),
                          ),
                        ),
                      for (final troca in lideranca.historico)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 76,
                                child: Text(
                                  formatarHora(troca.horario),
                                  style: estiloValor(12, cor: Cores.nevoa),
                                ),
                              ),
                              Text(_nome(troca.de), style: texto.bodyMedium),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 8),
                                child: Icon(Icons.east, size: 16, color: Cores.nevoa),
                              ),
                              Text(
                                _nome(troca.para),
                                style: texto.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: troca.para == null
                                      ? Cores.pendente
                                      : Cores.grafite,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (lideranca.agenciaConsultada != null)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'Trocas vistas pela Agência ${lideranca.agenciaConsultada}.',
                              style: texto.bodySmall?.copyWith(color: Cores.nevoa),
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

class _NosDoCluster extends StatelessWidget {
  const _NosDoCluster({required this.lideranca, required this.lider});

  final LiderancaService lideranca;
  final int? lider;

  @override
  Widget build(BuildContext context) {
    final agencias = lideranca.agencias;
    final filhos = <Widget>[];

    for (var i = 0; i < agencias.length; i++) {
      if (i > 0) {
        final ligadas = agencias[i - 1].ativa && agencias[i].ativa;
        filhos.add(
          Expanded(
            child: Container(
              height: 2,
              margin: const EdgeInsets.only(bottom: 44),
              color: ligadas ? Cores.borda : Cores.borda.withValues(alpha: 0.35),
            ),
          ),
        );
      }
      final agencia = agencias[i];
      filhos.add(_No(agencia: agencia, ehLider: agencia.ativa && agencia.id == lider));
    }

    return Row(children: filhos);
  }
}

class _No extends StatelessWidget {
  const _No({required this.agencia, required this.ehLider});

  final EstadoAgencia agencia;
  final bool ehLider;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;

    final Color fundo;
    final Color borda;
    final Widget icone;
    if (!agencia.ativa) {
      fundo = Cores.neve;
      borda = Cores.borda;
      icone = const Icon(Icons.cloud_off, color: Cores.nevoa, size: 22);
    } else if (ehLider) {
      fundo = Cores.geleira;
      borda = Cores.gelo;
      icone = const Icon(Icons.workspace_premium, color: Colors.white, size: 24);
    } else {
      fundo = Colors.white;
      borda = Cores.sucesso;
      icone = Text('${agencia.id}', style: estiloValor(18));
    }

    final String detalhe;
    if (!agencia.ativa) {
      detalhe = 'fora do ar';
    } else if (ehLider) {
      detalhe = 'líder';
    } else {
      detalhe = 'vê líder: ${agencia.liderInformado ?? '-'}';
    }

    return SizedBox(
      width: 96,
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            width: 56,
            height: 56,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fundo,
              shape: BoxShape.circle,
              border: Border.all(color: borda, width: ehLider ? 4 : 2),
            ),
            child: icone,
          ),
          const SizedBox(height: 8),
          Text(
            'Agência ${agencia.id}',
            style: texto.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: agencia.ativa ? Cores.grafite : Cores.nevoa,
            ),
          ),
          Text(
            detalhe,
            style: texto.bodySmall?.copyWith(
              color: !agencia.ativa
                  ? Cores.erro
                  : ehLider
                      ? Cores.geleira
                      : Cores.nevoa,
              fontWeight: ehLider ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}
