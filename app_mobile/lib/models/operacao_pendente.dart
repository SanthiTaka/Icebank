import '../config.dart';
import 'conta_local.dart';

enum TipoOperacao { deposito, saque, transferencia }

extension TipoOperacaoTexto on TipoOperacao {
  /// Nome esperado pelo backend em POST /contas/{id}/sincronizar.
  String get nomeApi => switch (this) {
        TipoOperacao.deposito => 'DEPOSITO',
        TipoOperacao.saque => 'SAQUE',
        TipoOperacao.transferencia => 'TRANSFERENCIA',
      };

  String get rotulo => switch (this) {
        TipoOperacao.deposito => 'Depósito',
        TipoOperacao.saque => 'Saque',
        TipoOperacao.transferencia => 'Transferência',
      };
}

enum StatusPendente {
  /// Na fila, esperando conexão com a agência.
  pendente,

  /// A agência respondeu 409: o estado mudou enquanto o app estava offline.
  /// Fica parada até a pessoa usuária decidir (reaplicar ou descartar).
  conflito,

  /// A agência recusou por outro motivo (ex.: saldo insuficiente de verdade).
  falhou,
}

/// Uma operação de escrita feita sem conexão com a agência responsável,
/// guardada junto com o vetor que o app conhecia naquele momento.
class OperacaoPendente {
  OperacaoPendente({
    required this.idLocal,
    required this.tipo,
    required this.idConta,
    required this.valor,
    required this.vetorConhecido,
    required this.criadaEm,
    this.idDestino,
    this.status = StatusPendente.pendente,
    this.mensagem,
    this.contaServidor,
    this.vetorServidor,
  });

  final String idLocal;
  final TipoOperacao tipo;
  final int idConta;
  final int? idDestino;
  final double valor;
  final DateTime criadaEm;

  List<int> vetorConhecido;
  StatusPendente status;
  String? mensagem;

  /// Estado real da conta devolvido pela agência no 409.
  ContaLocal? contaServidor;
  List<int>? vetorServidor;

  int get agencia => Config.agenciaDaConta(idConta);

  /// Efeito esperado no saldo da conta [idConta] (UI otimista).
  double get efeitoNoSaldo =>
      tipo == TipoOperacao.deposito ? valor : -valor;

  String get descricao {
    final base = '${tipo.rotulo} de ${formatarReais(valor)} na conta $idConta';
    return tipo == TipoOperacao.transferencia
        ? '$base para a conta $idDestino'
        : base;
  }

  Map<String, dynamic> corpoSincronizacao() => {
        'tipo': tipo.nomeApi,
        'valor': valor,
        'vetorConhecido': vetorConhecido,
        if (idDestino != null) 'idDestino': idDestino,
      };

  Map<String, dynamic> toJson() => {
        'idLocal': idLocal,
        'tipo': tipo.name,
        'idConta': idConta,
        'idDestino': idDestino,
        'valor': valor,
        'vetorConhecido': vetorConhecido,
        'criadaEm': criadaEm.toIso8601String(),
        'status': status.name,
        'mensagem': mensagem,
        'contaServidor': contaServidor?.toJson(),
        'vetorServidor': vetorServidor,
      };

  factory OperacaoPendente.fromJson(Map<String, dynamic> json) {
    final contaServidor = json['contaServidor'];
    final vetorServidor = json['vetorServidor'];
    return OperacaoPendente(
      idLocal: json['idLocal'] as String,
      tipo: TipoOperacao.values.byName(json['tipo'] as String),
      idConta: (json['idConta'] as num).toInt(),
      idDestino: (json['idDestino'] as num?)?.toInt(),
      valor: (json['valor'] as num).toDouble(),
      vetorConhecido: lerVetor(json['vetorConhecido']),
      criadaEm: DateTime.parse(json['criadaEm'] as String),
      status: StatusPendente.values.byName(json['status'] as String),
      mensagem: json['mensagem'] as String?,
      contaServidor: contaServidor is Map<String, dynamic>
          ? ContaLocal.fromJson(contaServidor)
          : null,
      vetorServidor: vetorServidor == null ? null : lerVetor(vetorServidor),
    );
  }
}
