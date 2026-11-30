import 'package:flutter/material.dart';

import 'config.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/api_client.dart';
import 'services/armazenamento_local.dart';
import 'services/banco_repositorio.dart';
import 'services/lideranca_service.dart';
import 'services/sessao.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 1) armazenamento local (Hive): token, cache de contas e fila offline
  final armazenamento = ArmazenamentoLocal();
  await armazenamento.iniciar();

  // 2) cliente REST compartilhado (mesmo token para as 3 agências)
  final api = ApiClient(
    host: armazenamento.host ?? Config.hostPadrao,
    token: armazenamento.token,
  );

  final sessao = Sessao(api, armazenamento);
  final banco = BancoRepositorio(
    api,
    armazenamento,
    aoExpirarSessao: sessao.expirar,
  );
  final lideranca = LiderancaService(api);

  // 3) conectividade + sincronização automática, e polling da líder
  await banco.iniciar();
  lideranca.iniciar();

  runApp(IceibankApp(sessao: sessao, banco: banco, lideranca: lideranca));
}

class IceibankApp extends StatelessWidget {
  const IceibankApp({
    super.key,
    required this.sessao,
    required this.banco,
    required this.lideranca,
  });

  final Sessao sessao;
  final BancoRepositorio banco;
  final LiderancaService lideranca;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ICEIBank',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.indigo,
        useMaterial3: true,
      ),
      // Com token guardado o app abre direto na tela principal, inclusive
      // offline (offline-first). Sem token, ou após um 401, volta ao login.
      home: ListenableBuilder(
        listenable: sessao,
        builder: (context, _) => sessao.logado
            ? HomeScreen(sessao: sessao, banco: banco, lideranca: lideranca)
            : LoginScreen(sessao: sessao, banco: banco, lideranca: lideranca),
      ),
    );
  }
}
