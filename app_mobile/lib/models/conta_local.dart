import '../config.dart';

/// Cópia local de uma conta: último saldo conhecido + o vetorAtual que a
/// agência devolveu nessa leitura (usado depois na sincronização offline).
class ContaLocal {
  ContaLocal({
    required this.id,
    required this.titular,
    required this.saldo,
    required this.vetorAtual,
    required this.atualizadoEm,
  });

  final int id;
  final String titular;
  final double saldo;
  final List<int> vetorAtual;
  final DateTime atualizadoEm;

  int get agencia => Config.agenciaDaConta(id);

  /// Constrói a partir da resposta da API (GET /contas/{id}, depósito,
  /// saque, sincronização ou o campo contaAtual de um 409).
  factory ContaLocal.daApi(Map<String, dynamic> json) {
    return ContaLocal(
      id: (json['id'] as num).toInt(),
      titular: json['titular']?.toString() ?? '',
      saldo: (json['saldo'] as num).toDouble(),
      vetorAtual: lerVetor(json['vetorAtual']),
      atualizadoEm: DateTime.now(),
    );
  }

  factory ContaLocal.fromJson(Map<String, dynamic> json) {
    return ContaLocal(
      id: (json['id'] as num).toInt(),
      titular: json['titular']?.toString() ?? '',
      saldo: (json['saldo'] as num).toDouble(),
      vetorAtual: lerVetor(json['vetorAtual']),
      atualizadoEm: DateTime.parse(json['atualizadoEm'] as String),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titular': titular,
        'saldo': saldo,
        'vetorAtual': vetorAtual,
        'atualizadoEm': atualizadoEm.toIso8601String(),
      };
}

List<int> lerVetor(dynamic valor) {
  if (valor is! List) return <int>[];
  return valor.map((e) => (e as num).toInt()).toList();
}
