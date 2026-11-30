import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config.dart';
import 'api_client.dart';

/// Painel de liderança: consulta GET /bully/lider periodicamente.
///
/// A cada rodada pergunta primeiro à agência que respondeu por último; se
/// ela não responder, tenta as outras agências conhecidas antes de desistir.
/// A rota /bully/lider é pública, então o painel funciona mesmo antes do
/// login.
class LiderancaService extends ChangeNotifier {
  LiderancaService(this._api);

  final ApiClient _api;

  Timer? _timer;
  bool _consultando = false;
  int _agenciaPreferida = 0;

  /// Líder informada pela última agência que respondeu (null = sem líder).
  int? liderAtual;

  /// Agência que respondeu a última consulta.
  int? agenciaConsultada;

  DateTime? ultimaAtualizacao;

  /// true quando nenhuma das 3 agências respondeu na última rodada.
  bool semResposta = false;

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
      for (var i = 0; i < Config.numeroAgencias; i++) {
        final agencia = (_agenciaPreferida + i) % Config.numeroAgencias;

        try {
          final dados = await _api.get(
            agencia,
            '/bully/lider',
            autenticar: false,
            timeout: Config.timeoutLideranca,
          ) as Map<String, dynamic>;

          _agenciaPreferida = agencia;
          _atualizar((dados['liderAtual'] as num?)?.toInt(), agencia);
          return;
        } on OfflineException {
          continue; // tenta a próxima agência
        } on ApiException {
          continue;
        }
      }

      semResposta = true;
      ultimaAtualizacao = DateTime.now();
      notifyListeners();
    } finally {
      _consultando = false;
    }
  }

  void _atualizar(int? lider, int agencia) {
    liderAtual = lider;
    agenciaConsultada = agencia;
    semResposta = false;
    ultimaAtualizacao = DateTime.now();
    notifyListeners();
  }

  @override
  void dispose() {
    parar();
    super.dispose();
  }
}
