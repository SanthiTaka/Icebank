import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config.dart';

/// A agência não respondeu (fora do ar, sem rede, timeout). Para o modo
/// offline-first, é esse erro que manda a operação para a fila de pendentes.
class OfflineException implements Exception {
  OfflineException(this.mensagem);
  final String mensagem;

  @override
  String toString() => mensagem;
}

/// A agência respondeu com erro HTTP (400, 404, 409...).
class ApiException implements Exception {
  ApiException(this.status, this.mensagem, [this.corpo]);

  final int status;
  final String mensagem;
  final Map<String, dynamic>? corpo;

  @override
  String toString() => mensagem;
}

/// 401: token ausente, inválido ou expirado.
class SessaoExpiradaException extends ApiException {
  SessaoExpiradaException()
      : super(401, 'Sessão expirada ou token inválido. Faça login novamente.');
}

/// Cliente REST das 3 agências. Cada agência só responde pelas próprias
/// contas, então o app escolhe a agência pela regra id % 3.
class ApiClient {
  ApiClient({required this.host, this.token});

  String host;
  String? token;

  final http.Client _http = http.Client();

  Uri url(int agencia, String caminho) =>
      Uri.parse('http://$host:${Config.portaBase + agencia}$caminho');

  Map<String, String> _cabecalhos(bool autenticar) => {
        'Content-Type': 'application/json',
        if (autenticar && token != null) 'Authorization': 'Bearer $token',
      };

  Future<dynamic> get(
    int agencia,
    String caminho, {
    bool autenticar = true,
    Duration timeout = Config.timeoutRequisicao,
  }) {
    return _enviar(
      () => _http.get(url(agencia, caminho), headers: _cabecalhos(autenticar)),
      timeout,
    );
  }

  Future<dynamic> post(
    int agencia,
    String caminho,
    Object? corpo, {
    bool autenticar = true,
    Duration timeout = Config.timeoutRequisicao,
  }) {
    return _enviar(
      () => _http.post(
        url(agencia, caminho),
        headers: _cabecalhos(autenticar),
        body: jsonEncode(corpo),
      ),
      timeout,
    );
  }

  Future<dynamic> _enviar(
    Future<http.Response> Function() requisicao,
    Duration timeout,
  ) async {
    final http.Response resposta;

    try {
      resposta = await requisicao().timeout(timeout);
    } on TimeoutException {
      throw OfflineException('A agência não respondeu a tempo.');
    } on http.ClientException catch (e) {
      throw OfflineException('Sem conexão com a agência (${e.message}).');
    } on Exception catch (e) {
      throw OfflineException('Sem conexão com a agência ($e).');
    }

    dynamic dados;
    if (resposta.bodyBytes.isNotEmpty) {
      try {
        // utf8 explícito: o Spring não manda charset e os erros têm acento
        dados = jsonDecode(utf8.decode(resposta.bodyBytes));
      } on FormatException {
        dados = null;
      }
    }

    if (resposta.statusCode == 401) {
      throw SessaoExpiradaException();
    }

    if (resposta.statusCode < 200 || resposta.statusCode >= 300) {
      final corpo = dados is Map<String, dynamic> ? dados : null;
      final mensagem = corpo?['erro']?.toString() ??
          corpo?['error']?.toString() ??
          'Erro na operação (HTTP ${resposta.statusCode}).';
      throw ApiException(resposta.statusCode, mensagem, corpo);
    }

    return dados;
  }
}
