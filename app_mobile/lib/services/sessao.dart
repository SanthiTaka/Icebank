import 'package:flutter/foundation.dart';

import '../config.dart';
import 'api_client.dart';
import 'armazenamento_local.dart';

/// Login/logout via JWT. O token é o mesmo para as 3 agências (todas usam
/// a mesma chave secreta), então basta autenticar em qualquer uma que
/// esteja no ar.
class Sessao extends ChangeNotifier {
  Sessao(this._api, this._armazenamento);

  final ApiClient _api;
  final ArmazenamentoLocal _armazenamento;

  /// Mensagem mostrada na tela de login (ex.: "sessão expirada").
  String? aviso;

  bool get logado => _api.token != null;

  String get host => _api.host;

  Future<void> login({
    required String host,
    required String usuario,
    required String senha,
  }) async {
    _api.host = host.trim();
    await _armazenamento.salvarHost(_api.host);

    OfflineException? ultimaFalhaDeRede;

    // tenta as 3 agências: entra pela primeira que responder
    for (var agencia = 0; agencia < Config.numeroAgencias; agencia++) {
      try {
        final dados = await _api.post(
          agencia,
          '/auth/login',
          {'usuario': usuario, 'senha': senha},
          autenticar: false,
        ) as Map<String, dynamic>;

        _api.token = dados['token'] as String;
        await _armazenamento.salvarToken(_api.token);
        aviso = null;
        notifyListeners();
        return;
      } on SessaoExpiradaException {
        throw ApiException(401, 'Usuário ou senha inválidos.');
      } on OfflineException catch (e) {
        ultimaFalhaDeRede = e;
      }
    }

    throw ultimaFalhaDeRede ??
        OfflineException('Nenhuma agência respondeu ao login.');
  }

  Future<void> logout() async {
    _api.token = null;
    await _armazenamento.salvarToken(null);
    notifyListeners();
  }

  /// Chamado quando qualquer requisição recebe 401. A fila de pendentes
  /// NÃO é apagada: depois do novo login ela volta a sincronizar.
  Future<void> expirar([String? mensagem]) async {
    aviso = mensagem ??
        'Sessão expirada. Faça login de novo - as operações pendentes continuam guardadas.';
    await logout();
  }
}
