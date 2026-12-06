import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../services/banco_repositorio.dart';
import '../services/lideranca_service.dart';
import '../services/sessao.dart';
import '../tema.dart';
import '../widgets/cartao_saldo.dart';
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
    final texto = Theme.of(context).textTheme;
    final pendentes = widget.banco.pendentes.length;

    return Scaffold(
      backgroundColor: Cores.abismo,
      body: Stack(
        children: [
          const Positioned.fill(child: CustomPaint(painter: FacetasGelo())),
          SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.10),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(Icons.ac_unit, color: Cores.gelo),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            'ICEIBank',
                            style: texto.headlineSmall?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 28),
                      Text(
                        'Seu banco em três agências.',
                        style: texto.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          height: 1.15,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Se uma agência cair, outra assume a liderança. Sem '
                        'internet, suas operações esperam e sincronizam sozinhas.',
                        style: texto.bodyLarge?.copyWith(color: Colors.white70),
                      ),
                      const SizedBox(height: 28),
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Entrar',
                              style: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(height: 16),
                            if (widget.sessao.aviso != null)
                              _Aviso(texto: widget.sessao.aviso!, cor: Cores.erro),
                            if (pendentes > 0)
                              _Aviso(
                                texto: '$pendentes operação(ões) feitas sem conexão estão '
                                    'guardadas neste aparelho e sincronizam depois do login.',
                                cor: Cores.pendente,
                              ),
                            TextField(
                              controller: _usuario,
                              decoration: const InputDecoration(
                                labelText: 'Usuário',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _senha,
                              obscureText: true,
                              decoration: const InputDecoration(
                                labelText: 'Senha',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                              onSubmitted: (_) => _entrar(),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _host,
                              decoration: const InputDecoration(
                                labelText: 'Endereço das agências',
                                prefixIcon: Icon(Icons.dns_outlined),
                                helperText:
                                    'Chrome: localhost · emulador Android: 10.0.2.2 · celular: IP do PC',
                              ),
                            ),
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _carregando ? null : _entrar,
                              child: _carregando
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Entrar'),
                            ),
                            if (_erro != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: Text(
                                  _erro!,
                                  style: texto.bodyMedium?.copyWith(color: Cores.erro),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      PainelLideranca(lideranca: widget.lideranca),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.texto, required this.cor});

  final String texto;
  final Color cor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(texto, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}
