import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/banco_repositorio.dart';
import '../services/lideranca_service.dart';
import '../services/sessao.dart';
import '../widgets/painel_lideranca.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.sessao,
    required this.banco,
    required this.lideranca,
  });

  final Sessao sessao;
  final BancoRepositorio banco;
  final LiderancaService lideranca;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _host =
      TextEditingController(text: widget.sessao.host);
  final TextEditingController _usuario = TextEditingController(text: 'admin');
  final TextEditingController _senha = TextEditingController(text: '123456');

  bool _carregando = false;
  String? _erro;

  @override
  void dispose() {
    _host.dispose();
    _usuario.dispose();
    _senha.dispose();
    super.dispose();
  }

  Future<void> _entrar() async {
    setState(() {
      _carregando = true;
      _erro = null;
    });

    try {
      await widget.sessao.login(
        host: _host.text,
        usuario: _usuario.text,
        senha: _senha.text,
      );
      widget.lideranca.consultar();
      // a fila offline guardada volta a sincronizar com o novo token
      await widget.banco.sincronizar();
    } on ApiException catch (e) {
      setState(() => _erro = e.mensagem);
    } on OfflineException catch (e) {
      setState(() => _erro = 'Não foi possível conectar às agências: $e');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pendentes = widget.banco.pendentes.length;

    return Scaffold(
      appBar: AppBar(title: const Text('ICEIBank - Login')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PainelLideranca(lideranca: widget.lideranca),
          const SizedBox(height: 16),
          if (widget.sessao.aviso != null)
            Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(widget.sessao.aviso!),
              ),
            ),
          if (pendentes > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                '$pendentes operação(ões) offline guardada(s) neste aparelho - '
                'serão sincronizadas depois do login.',
              ),
            ),
          TextField(
            controller: _host,
            decoration: const InputDecoration(
              labelText: 'Endereço das agências',
              helperText:
                  'Emulador Android: 10.0.2.2 · Chrome: localhost · celular: IP do PC',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _usuario,
            decoration: const InputDecoration(labelText: 'Usuário'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _senha,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Senha'),
            onSubmitted: (_) => _entrar(),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _carregando ? null : _entrar,
            icon: _carregando
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.login),
            label: const Text('Entrar'),
          ),
          if (_erro != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                _erro!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
