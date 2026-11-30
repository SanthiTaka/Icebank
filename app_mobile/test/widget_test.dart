// Testes de unidade dos modelos usados no modo offline-first.
// Rode com: flutter test
import 'package:app_mobile/models/conta_local.dart';
import 'package:app_mobile/models/operacao_pendente.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('OperacaoPendente sobrevive a ida e volta em JSON (persistencia Hive)', () {
    final op = OperacaoPendente(
      idLocal: '1',
      tipo: TipoOperacao.transferencia,
      idConta: 0,
      idDestino: 4,
      valor: 30,
      vetorConhecido: [3, 1, 0],
      criadaEm: DateTime(2026, 11, 30, 10),
    );

    final copia = OperacaoPendente.fromJson(op.toJson());

    expect(copia.tipo, TipoOperacao.transferencia);
    expect(copia.idDestino, 4);
    expect(copia.vetorConhecido, [3, 1, 0]);
    expect(copia.status, StatusPendente.pendente);
    expect(copia.corpoSincronizacao()['tipo'], 'TRANSFERENCIA');
  });

  test('efeito no saldo: deposito soma, saque e transferencia subtraem', () {
    OperacaoPendente criar(TipoOperacao tipo) => OperacaoPendente(
          idLocal: tipo.name,
          tipo: tipo,
          idConta: 0,
          valor: 10,
          vetorConhecido: [1, 0, 0],
          criadaEm: DateTime.now(),
        );

    expect(criar(TipoOperacao.deposito).efeitoNoSaldo, 10);
    expect(criar(TipoOperacao.saque).efeitoNoSaldo, -10);
    expect(criar(TipoOperacao.transferencia).efeitoNoSaldo, -10);
  });

  test('ContaLocal le a resposta da API com vetorAtual', () {
    final conta = ContaLocal.daApi({
      'id': 3,
      'titular': 'Ana',
      'saldo': 125.5,
      'agencia': 0,
      'vetorAtual': [5, 2, 1],
    });

    expect(conta.agencia, 0);
    expect(conta.vetorAtual, [5, 2, 1]);
    expect(conta.saldo, 125.5);
  });
}
