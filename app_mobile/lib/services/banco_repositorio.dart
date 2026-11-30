import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/conta_local.dart';
import 'api_client.dart';
import 'armazenamento_local.dart';

/// Resultado de uma operação pedida pela tela.
class ResultadoOperacao {
  ResultadoOperacao({required this.online, required this.mensagem});

  final bool online;
  final String mensagem;
}

/// Camada de dados do app: fluxo bancário via REST, sempre online.
/// Cada operação vai para a agência responsável pela conta (id % 3).
class BancoRepositorio extends ChangeNotifier {
  BancoRepositorio(
    this._api,
    this._armazenamento, {
    required this.aoExpirarSessao,
  });

  final ApiClient _api;
  // ignore: unused_field
  final ArmazenamentoLocal _armazenamento;
  final Future<void> Function([String? mensagem]) aoExpirarSessao;

  final Map<int, ContaLocal> _contas = {};

  List<ContaLocal> get contasEmCache {
    final lista = _contas.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return lista;
  }

  ContaLocal? contaEmCache(int id) => _contas[id];

  Future<({ContaLocal conta, bool online})> consultar(int id) async {
    final dados = await _chamar(
      () => _api.get(Config.agenciaDaConta(id), '/contas/$id'),
    ) as Map<String, dynamic>;
    final conta = ContaLocal.daApi(dados);
    _guardar(conta);
    return (conta: conta, online: true);
  }

  Future<ContaLocal> criarConta({
    required int agencia,
    required String titular,
    required double saldoInicial,
  }) async {
    final dados = await _chamar(
      () => _api.post(agencia, '/contas', {
        'titular': titular,
        'saldo': saldoInicial,
      }),
    ) as Map<String, dynamic>;
    final conta = ContaLocal.daApi(dados);
    _guardar(conta);
    return conta;
  }

  Future<ResultadoOperacao> depositar(int id, double valor) =>
      _depositoOuSaque('deposito', 'Depósito', id, valor);

  Future<ResultadoOperacao> sacar(int id, double valor) =>
      _depositoOuSaque('saque', 'Saque', id, valor);

  Future<ResultadoOperacao> _depositoOuSaque(
    String rota,
    String rotulo,
    int id,
    double valor,
  ) async {
    final dados = await _chamar(
      () => _api.post(
        Config.agenciaDaConta(id),
        '/contas/$id/$rota',
        {'valor': valor},
      ),
    ) as Map<String, dynamic>;
    final conta = ContaLocal.daApi(dados);
    _guardar(conta);
    return ResultadoOperacao(
      online: true,
      mensagem: '$rotulo realizado. Novo saldo: ${formatarReais(conta.saldo)}',
    );
  }

  Future<ResultadoOperacao> transferir(int origem, int destino, double valor) async {
    final dados = await _chamar(
      () => _api.post(Config.agenciaDaConta(origem), '/transferencias', {
        'idOrigem': origem,
        'idDestino': destino,
        'valor': valor,
      }),
    ) as Map<String, dynamic>;
    try {
      await consultar(origem);
    } on Exception {
      // melhor esforço
    }
    return ResultadoOperacao(
      online: true,
      mensagem: dados['mensagem']?.toString() ?? 'Transferência realizada.',
    );
  }

  Future<dynamic> _chamar(Future<dynamic> Function() chamada) async {
    try {
      return await chamada();
    } on SessaoExpiradaException {
      await aoExpirarSessao();
      rethrow;
    }
  }

  void _guardar(ContaLocal conta) {
    _contas[conta.id] = conta;
    notifyListeners();
  }
}
