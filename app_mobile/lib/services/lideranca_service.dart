import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import 'api_client.dart';

/// Como uma agência estava na última rodada de consulta.
class EstadoAgencia {
  const EstadoAgencia({
    required this.id,
    required this.ativa,
    this.liderInformado,
  });

  final int id;
  final bool ativa;

  /// Quem esta agência acha que é a líder (null = nenhuma / fora do ar).
  final int? liderInformado;
}

/// Uma troca de liderança registrada pela agência (GET /bully/status).
class TrocaLideranca {
  const TrocaLideranca({required this.horario, this.de, this.para});

  final DateTime horario;
  final int? de;
  final int? para;
}

/// Painel de liderança: consulta as agências a cada
/// [Config.intervaloLideranca], sem ação do usuário.
///
/// Cada rodada pergunta às 3 agências em paralelo (GET /bully/status, rota
/// pública). A líder exibida vem da agência preferida - a que respondeu por
/// último -; se ela não responder, usa a próxima que respondeu. Assim o
/// requisito "tentar outra agência antes de desistir" é atendido e, de
/// quebra, o app sabe quais agências estão no ar (funcionalidade adicional).
class LiderancaService extends ChangeNotifier {
  LiderancaService(this._api);

  final ApiClient _api;

  Timer? _timer;
  bool _consultando = false;
  int _agenciaPreferida = 0;

  int? liderAtual;
  int? agenciaConsultada;
  DateTime? ultimaAtualizacao;
  bool semResposta = false;

  /// Estado de cada agência na última rodada (funcionalidade adicional).
  List<EstadoAgencia> agencias = [
    for (var i = 0; i < Config.numeroAgencias; i++)
      EstadoAgencia(id: i, ativa: false),
  ];

  /// Últimas trocas de liderança vistas pela agência consultada.
  List<TrocaLideranca> historico = const [];

  /// true quando as agências ativas ainda não concordam sobre a líder
  /// (janela de transição entre a queda e o próximo heartbeat).
  bool get divergencia {
    final lideres = agencias
        .where((a) => a.ativa)
        .map((a) => a.liderInformado)
        .toSet();
    return lideres.length > 1;
  }

  int get quantidadeAtivas => agencias.where((a) => a.ativa).length;

  void iniciar() {
    _timer?.cancel();
    consultar();
    _timer = Timer.periodic(Config.intervaloLideranca, (_) => consultar());
  }

  void parar() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> consultar() async {
    if (_consultando) return;
    _consultando = true;

    try {
      final respostas = await Future.wait([
        for (var i = 0; i < Config.numeroAgencias; i++) _consultarAgencia(i),
      ]);

      agencias = [
        for (var i = 0; i < Config.numeroAgencias; i++)
          EstadoAgencia(
            id: i,
            ativa: respostas[i] != null,
            liderInformado: (respostas[i]?['liderAtual'] as num?)?.toInt(),
          ),
      ];

      ultimaAtualizacao = DateTime.now();

      // agência preferida primeiro; se não respondeu, a próxima que respondeu
      for (var i = 0; i < Config.numeroAgencias; i++) {
        final agencia = (_agenciaPreferida + i) % Config.numeroAgencias;
        final dados = respostas[agencia];
        if (dados == null) continue;

        _agenciaPreferida = agencia;
        agenciaConsultada = agencia;
        liderAtual = (dados['liderAtual'] as num?)?.toInt();
        historico = _lerHistorico(dados['historicoLideres']);
        semResposta = false;
        notifyListeners();
        return;
      }

      semResposta = true;
      agenciaConsultada = null;
      notifyListeners();
    } finally {
      _consultando = false;
    }
  }

  /// Devolve o JSON de /bully/status, ou null se a agência não respondeu.
  Future<Map<String, dynamic>?> _consultarAgencia(int agencia) async {
    try {
      final dados = await _api.get(
        agencia,
        '/bully/status',
        autenticar: false,
        timeout: Config.timeoutLideranca,
      );
      return dados is Map<String, dynamic> ? dados : null;
    } on OfflineException {
      return null;
    } on ApiException {
      return null;
    }
  }

  List<TrocaLideranca> _lerHistorico(dynamic valor) {
    if (valor is! List) return const [];
    return [
      for (final item in valor)
        if (item is Map<String, dynamic>)
          TrocaLideranca(
            horario: DateTime.parse(item['horario'] as String).toLocal(),
            de: (item['de'] as num?)?.toInt(),
            para: (item['para'] as num?)?.toInt(),
          ),
    ];
  }

  @override
  void dispose() {
    parar();
    super.dispose();
  }
}
