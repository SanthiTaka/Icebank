import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../config.dart';
import '../models/conta_local.dart';
import '../models/operacao_pendente.dart';
import 'api_client.dart';
import 'armazenamento_local.dart';

/// Resultado de uma operação pedida pela tela.
class ResultadoOperacao {
  ResultadoOperacao({required this.online, required this.mensagem});

  /// false = a operação foi para a fila de pendentes (modo offline).
  final bool online;
  final String mensagem;
}

/// Camada de dados do app, com o comportamento offline-first:
///
/// - toda leitura online atualiza o cache local (saldo + vetorAtual);
/// - sem conexão, leituras devolvem o cache e escritas vão para a fila de
///   pendentes com o vetor conhecido naquele momento;
/// - a tela mostra um saldo provisório (UI otimista) = saldo do cache +
///   efeito das operações pendentes;
/// - quando a conectividade volta (connectivity_plus) - e também a cada
///   poucos segundos, para o caso de a agência voltar sem a rede ter caído -
///   a fila é enviada para POST /contas/{id}/sincronizar;
/// - um 409 vira um "conflito" visível que a pessoa usuária resolve.
class BancoRepositorio extends ChangeNotifier {
  BancoRepositorio(
    this._api,
    this._armazenamento, {
    required this.aoExpirarSessao,
  }) {
    _contas.addAll(_armazenamento.lerContas());
    _pendentes.addAll(_armazenamento.lerPendentes());
  }

  final ApiClient _api;
  final ArmazenamentoLocal _armazenamento;
  final Future<void> Function([String? mensagem]) aoExpirarSessao;

  final Map<int, ContaLocal> _contas = {};
  final List<OperacaoPendente> _pendentes = [];
  final List<String> _eventos = [];

  final Connectivity _conectividade = Connectivity();
  StreamSubscription<List<ConnectivityResult>>? _assinatura;
  Timer? _timerSincronizacao;

  bool _online = true;
  bool _sincronizando = false;

  /// A tela registra aqui um callback para mostrar avisos (SnackBar).
  void Function(String mensagem)? aoAvisar;

  // =====================================================
  // Leitura de estado para a UI
  // =====================================================

  bool get online => _online;
  bool get sincronizando => _sincronizando;

  List<OperacaoPendente> get pendentes => List.unmodifiable(_pendentes);

  List<ContaLocal> get contasEmCache {
    final lista = _contas.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return lista;
  }

  /// Últimos eventos de sincronização (mais recente primeiro).
  List<String> get eventos => List.unmodifiable(_eventos);

  ContaLocal? contaEmCache(int id) => _contas[id];

  int get quantidadePendentes =>
      _pendentes.where((op) => op.status == StatusPendente.pendente).length;

  List<OperacaoPendente> pendentesDaConta(int id) => _pendentes
      .where((op) => op.idConta == id && op.status == StatusPendente.pendente)
      .toList();

  /// UI otimista: saldo do último dado conhecido + efeito das pendentes.
  double? saldoProvisorio(int id) {
    final conta = _contas[id];
    if (conta == null) return null;
    return pendentesDaConta(id)
        .fold<double>(conta.saldo, (saldo, op) => saldo + op.efeitoNoSaldo);
  }

  // =====================================================
  // Ciclo de vida
  // =====================================================

  Future<void> iniciar() async {
    _online = _temRede(await _conectividade.checkConnectivity());

    _assinatura = _conectividade.onConnectivityChanged.listen((resultados) {
      final agoraOnline = _temRede(resultados);
      final reconectou = agoraOnline && !_online;
      _online = agoraOnline;

      if (!agoraOnline) {
        _registrarEvento('Sem conexão: novas operações irão para a fila.');
      }
      notifyListeners();

      if (reconectou) {
        _registrarEvento('Conexão restabelecida: sincronizando pendentes...');
        sincronizar();
      }
    });

    // rede ok mas agência fora do ar: tenta de novo periodicamente
    _timerSincronizacao = Timer.periodic(Config.intervaloSincronizacao, (_) {
      if (_online) sincronizar();
    });

    notifyListeners();
    if (_online) unawaited(sincronizar());
  }

  bool _temRede(List<ConnectivityResult> resultados) =>
      resultados.any((r) => r != ConnectivityResult.none);

  @override
  void dispose() {
    _assinatura?.cancel();
    _timerSincronizacao?.cancel();
    super.dispose();
  }

  // =====================================================
  // Operações
  // =====================================================

  /// Consulta a conta na agência responsável. Offline, devolve o cache
  /// (com [online] = false); sem cache, propaga o OfflineException.
  Future<({ContaLocal conta, bool online})> consultar(int id) async {
    if (_online) {
      try {
        final dados = await _api.get(
          Config.agenciaDaConta(id),
          '/contas/$id',
        ) as Map<String, dynamic>;
        final conta = ContaLocal.daApi(dados);
        await _guardarConta(conta);
        return (conta: conta, online: true);
      } on SessaoExpiradaException {
        await aoExpirarSessao();
        rethrow;
      } on OfflineException {
        // cai para o cache abaixo
      }
    }

    final emCache = _contas[id];
    if (emCache == null) {
      throw OfflineException(
        'Sem conexão com a agência ${Config.agenciaDaConta(id)} e a conta $id '
        'ainda não está no cache. Consulte-a online pelo menos uma vez.',
      );
    }
    return (conta: emCache, online: false);
  }

  Future<ContaLocal> criarConta({
    required int agencia,
    required String titular,
    required double saldoInicial,
  }) async {
    try {
      final dados = await _api.post(agencia, '/contas', {
        'titular': titular,
        'saldo': saldoInicial,
      }) as Map<String, dynamic>;
      final conta = ContaLocal.daApi(dados);
      await _guardarConta(conta);
      return conta;
    } on SessaoExpiradaException {
      await aoExpirarSessao();
      rethrow;
    }
  }

  Future<ResultadoOperacao> depositar(int id, double valor) =>
      _executar(TipoOperacao.deposito, id, valor);

  Future<ResultadoOperacao> sacar(int id, double valor) =>
      _executar(TipoOperacao.saque, id, valor);

  Future<ResultadoOperacao> transferir(int origem, int destino, double valor) =>
      _executar(TipoOperacao.transferencia, origem, valor, idDestino: destino);

  Future<ResultadoOperacao> _executar(
    TipoOperacao tipo,
    int id,
    double valor, {
    int? idDestino,
  }) async {
    final agencia = Config.agenciaDaConta(id);

    // Se já existe fila para esta agência, a nova operação entra atrás dela
    // para preservar a ordem (e não "furar" o vetor das pendentes).
    final temFila = _pendentes.any(
      (op) => op.agencia == agencia && op.status != StatusPendente.falhou,
    );

    if (_online && !temFila) {
      try {
        return await _executarOnline(tipo, id, valor, idDestino);
      } on SessaoExpiradaException {
        await aoExpirarSessao();
        rethrow;
      } on OfflineException {
        // agência inacessível: segue para a fila
      }
    }

    return _enfileirar(tipo, id, valor, idDestino, atrasDaFila: temFila);
  }

  Future<ResultadoOperacao> _executarOnline(
    TipoOperacao tipo,
    int id,
    double valor,
    int? idDestino,
  ) async {
    final agencia = Config.agenciaDaConta(id);

    if (tipo == TipoOperacao.transferencia) {
      final resposta = await _api.post(agencia, '/transferencias', {
        'idOrigem': id,
        'idDestino': idDestino,
        'valor': valor,
      }) as Map<String, dynamic>;

      // atualiza o saldo/vetor da origem (melhor esforço)
      try {
        await consultar(id);
      } on Exception {
        // ignora: a transferência em si já foi aceita
      }

      return ResultadoOperacao(
        online: true,
        mensagem:
            resposta['mensagem']?.toString() ?? 'Transferência realizada.',
      );
    }

    final rota = tipo == TipoOperacao.deposito ? 'deposito' : 'saque';
    final dados = await _api.post(
      agencia,
      '/contas/$id/$rota',
      {'valor': valor},
    ) as Map<String, dynamic>;

    final conta = ContaLocal.daApi(dados);
    await _guardarConta(conta);

    return ResultadoOperacao(
      online: true,
      mensagem: '${tipo.rotulo} realizado. Novo saldo: '
          '${formatarReais(conta.saldo)}',
    );
  }

  ResultadoOperacao _enfileirar(
    TipoOperacao tipo,
    int id,
    double valor,
    int? idDestino, {
    bool atrasDaFila = false,
  }) {
    final conta = _contas[id];

    if (conta == null || conta.vetorAtual.isEmpty) {
      throw OfflineException(
        'Sem conexão com a agência ${Config.agenciaDaConta(id)}. Para operar '
        'offline, consulte a conta $id online pelo menos uma vez antes.',
      );
    }

    // Reduz o risco da UI otimista: não aceita um saque/transferência que
    // já deixaria o saldo provisório negativo.
    if (tipo != TipoOperacao.deposito && saldoProvisorio(id)! < valor) {
      throw ApiException(
        400,
        'Saldo provisório insuficiente (${formatarReais(saldoProvisorio(id)!)}).',
      );
    }

    final op = OperacaoPendente(
      idLocal: DateTime.now().microsecondsSinceEpoch.toString(),
      tipo: tipo,
      idConta: id,
      idDestino: idDestino,
      valor: valor,
      vetorConhecido: List<int>.from(conta.vetorAtual),
      criadaEm: DateTime.now(),
    );

    _pendentes.add(op);
    unawaited(_armazenamento.salvarPendentes(_pendentes));
    _registrarEvento('${op.descricao} guardado(a) como PENDENTE.');
    notifyListeners();

    final motivo = atrasDaFila
        ? 'entrou na fila atrás de outras operações pendentes desta agência'
        : 'registrado offline';

    return ResultadoOperacao(
      online: false,
      mensagem: '${tipo.rotulo} $motivo - pendente de sincronização. '
          'Saldo provisório: ${formatarReais(saldoProvisorio(id)!)}',
    );
  }

  // =====================================================
  // Sincronização
  // =====================================================

  Future<void> sincronizar() async {
    if (_sincronizando || _api.token == null) return;
    if (!_pendentes.any((op) => op.status == StatusPendente.pendente)) return;

    _sincronizando = true;
    notifyListeners();

    // agências que não devem receber mais nada nesta rodada (fora do ar ou
    // com um conflito na frente da fila - a ordem precisa ser mantida)
    final agenciasBloqueadas = <int>{};

    try {
      for (final op in List<OperacaoPendente>.from(_pendentes)) {
        if (op.status == StatusPendente.conflito) {
          agenciasBloqueadas.add(op.agencia);
          continue;
        }
        if (op.status != StatusPendente.pendente ||
            agenciasBloqueadas.contains(op.agencia)) {
          continue;
        }

        try {
          final dados = await _api.post(
            op.agencia,
            '/contas/${op.idConta}/sincronizar',
            op.corpoSincronizacao(),
          ) as Map<String, dynamic>;

          _aplicarSucesso(op, ContaLocal.daApi(dados));
        } on SessaoExpiradaException {
          rethrow;
        } on OfflineException {
          agenciasBloqueadas.add(op.agencia);
        } on ApiException catch (e) {
          if (e.status == 409) {
            _marcarConflito(op, e);
            agenciasBloqueadas.add(op.agencia);
          } else if (e.status >= 500) {
            // ex.: 502 do RabbitMQ - tenta de novo na próxima rodada
            op.mensagem = e.mensagem;
            agenciasBloqueadas.add(op.agencia);
          } else {
            op.status = StatusPendente.falhou;
            op.mensagem = e.mensagem;
            _avisar('${op.descricao} foi recusado(a): ${e.mensagem}');
          }
        }

        await _armazenamento.salvarPendentes(_pendentes);
        await _armazenamento.salvarContas(_contas);
        notifyListeners();
      }
    } on SessaoExpiradaException {
      await aoExpirarSessao();
    } finally {
      _sincronizando = false;
      notifyListeners();
    }
  }

  void _aplicarSucesso(OperacaoPendente op, ContaLocal contaAtualizada) {
    final vetorAntigo = op.vetorConhecido;
    _pendentes.remove(op);

    // As próximas pendentes da mesma agência foram criadas com o mesmo
    // vetor antigo. A agência acabou de confirmar que a única mudança desde
    // esse vetor foi a nossa própria operação, então elas passam a usar o
    // vetor novo (senão cada uma geraria um falso conflito).
    for (final outra in _pendentes) {
      if (outra.status == StatusPendente.pendente &&
          outra.agencia == op.agencia &&
          listEquals(outra.vetorConhecido, vetorAntigo)) {
        outra.vetorConhecido = List<int>.from(contaAtualizada.vetorAtual);
      }
    }

    _contas[contaAtualizada.id] = contaAtualizada;
    _registrarEvento(
      '${op.descricao} SINCRONIZADO(A). Saldo real: '
      '${formatarReais(contaAtualizada.saldo)}',
    );
  }

  void _marcarConflito(OperacaoPendente op, ApiException erro) {
    op.status = StatusPendente.conflito;
    op.mensagem = erro.mensagem;

    final corpo = erro.corpo;
    final contaAtual = corpo?['contaAtual'];
    if (contaAtual is Map<String, dynamic>) {
      final conta = ContaLocal.daApi(contaAtual);
      op.contaServidor = conta;
      _contas[conta.id] = conta; // mostra o estado REAL da conta
    }
    op.vetorServidor =
        corpo?['vetorAtual'] == null ? null : lerVetor(corpo!['vetorAtual']);

    _registrarEvento('CONFLITO (409) em ${op.descricao}.');
    _avisar(
      'Conflito: ${op.descricao} não foi aplicado(a) - a conta mudou '
      'enquanto o app estava offline. Revise na lista de pendentes.',
    );
  }

  /// A pessoa usuária viu o estado real da conta e decidiu aplicar a
  /// operação mesmo assim: reenvia com o vetor atual da agência.
  Future<void> reaplicar(OperacaoPendente op) async {
    var vetor = op.vetorServidor ?? op.contaServidor?.vetorAtual;

    // tenta ler a conta de novo para usar o vetor mais recente possível
    try {
      final leitura = await consultar(op.idConta);
      if (leitura.online) vetor = leitura.conta.vetorAtual;
    } on Exception {
      // offline: usa o vetor que veio no 409
    }

    if (vetor == null) return;

    op.vetorConhecido = List<int>.from(vetor);
    op.status = StatusPendente.pendente;
    op.mensagem = null;
    op.contaServidor = null;
    op.vetorServidor = null;

    await _armazenamento.salvarPendentes(_pendentes);
    _registrarEvento('${op.descricao} reenviado(a) pela pessoa usuária.');
    notifyListeners();
    await sincronizar();
  }

  Future<void> descartar(OperacaoPendente op) async {
    _pendentes.remove(op);
    await _armazenamento.salvarPendentes(_pendentes);
    _registrarEvento('${op.descricao} descartado(a).');
    notifyListeners();
  }

  // =====================================================
  // Auxiliares
  // =====================================================

  Future<void> _guardarConta(ContaLocal conta) async {
    _contas[conta.id] = conta;
    await _armazenamento.salvarContas(_contas);
    notifyListeners();
  }

  void _registrarEvento(String texto) {
    _eventos.insert(0, '${formatarHora(DateTime.now())}  $texto');
    if (_eventos.length > 20) _eventos.removeLast();
  }

  void _avisar(String mensagem) {
    aoAvisar?.call(mensagem);
  }
}
