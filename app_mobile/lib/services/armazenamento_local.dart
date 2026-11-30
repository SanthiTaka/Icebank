import 'dart:convert';

import 'package:hive_flutter/hive_flutter.dart';

import '../models/conta_local.dart';
import '../models/operacao_pendente.dart';

/// Armazenamento local com Hive. Tudo é gravado como String JSON numa única
/// box: evita adapters/geração de código e problemas de cast de Map/List.
///
/// Chaves:
///   token      -> JWT da última sessão
///   host       -> endereço das agências escolhido no login
///   contas     -> { "<id>": ContaLocal } (cache de saldo + vetorAtual)
///   pendentes  -> [ OperacaoPendente ] (fila offline, em ordem)
class ArmazenamentoLocal {
  static const String _nomeBox = 'iceibank';

  late Box<String> _box;

  Future<void> iniciar() async {
    await Hive.initFlutter();
    _box = await Hive.openBox<String>(_nomeBox);
  }

  String? get token => _box.get('token');

  Future<void> salvarToken(String? token) async {
    if (token == null) {
      await _box.delete('token');
    } else {
      await _box.put('token', token);
    }
  }

  String? get host => _box.get('host');

  Future<void> salvarHost(String host) => _box.put('host', host);

  Map<int, ContaLocal> lerContas() {
    final texto = _box.get('contas');
    if (texto == null) return {};
    final mapa = jsonDecode(texto) as Map<String, dynamic>;
    return mapa.map(
      (id, json) => MapEntry(
        int.parse(id),
        ContaLocal.fromJson(json as Map<String, dynamic>),
      ),
    );
  }

  Future<void> salvarContas(Map<int, ContaLocal> contas) {
    final mapa = contas.map((id, conta) => MapEntry('$id', conta.toJson()));
    return _box.put('contas', jsonEncode(mapa));
  }

  List<OperacaoPendente> lerPendentes() {
    final texto = _box.get('pendentes');
    if (texto == null) return [];
    final lista = jsonDecode(texto) as List<dynamic>;
    return lista
        .map((json) => OperacaoPendente.fromJson(json as Map<String, dynamic>))
        .toList();
  }

  Future<void> salvarPendentes(List<OperacaoPendente> pendentes) {
    return _box.put(
      'pendentes',
      jsonEncode(pendentes.map((op) => op.toJson()).toList()),
    );
  }
}
