import 'package:flutter/material.dart';

import '../config.dart';
import '../models/operacao_pendente.dart';
import '../services/api_client.dart';
import '../services/banco_repositorio.dart';
import '../services/lideranca_service.dart';
import '../services/sessao.dart';
import '../tema.dart';
import '../widgets/cartao_saldo.dart';
import '../widgets/painel_lideranca.dart';
import '../widgets/painel_pendentes.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.sessao,
    required this.banco,
    required this.lideranca,
  });

  final Sessao sessao;
  final BancoRepositorio banco;
  final LiderancaService lideranca;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _idConsulta = TextEditingController();
  final TextEditingController _idOperacao = TextEditingController();
  final TextEditingController _idDestino = TextEditingController();
  final TextEditingController _valor = TextEditingController();
  final TextEditingController _titular = TextEditingController();
  final TextEditingController _saldoInicial = TextEditingController(text: '0');

  int _agenciaNovaConta = 0;

  int? _contaSelecionada;
  bool _contaLidaOnline = true;

  bool _ocupado = false;

  BancoRepositorio get _banco => widget.banco;

  @override
  void initState() {
    super.initState();
    // avisos vindos da sincronização em segundo plano (ex.: conflito 409)
    _banco.aoAvisar = (mensagem) => _mostrar(mensagem, erro: true);
  }

  @override
  void dispose() {
    _banco.aoAvisar = null;
    for (final c in [
      _idConsulta,
      _idOperacao,
      _idDestino,
      _valor,
      _titular,
      _saldoInicial,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  // =====================================================
  // Auxiliares de UI
  // =====================================================

  void _mostrar(String mensagem, {bool erro = false, bool alerta = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(mensagem),
          duration: const Duration(seconds: 5),
          backgroundColor: erro
              ? Cores.erro
              : alerta
                  ? const Color(0xFFB7791F)
                  : Cores.sucesso,
        ),
      );
  }

  int? _lerInt(TextEditingController c) => int.tryParse(c.text.trim());

  double? _lerValor(TextEditingController c) =>
      double.tryParse(c.text.trim().replaceAll(',', '.'));

  /// Executa uma ação e trata visivelmente os erros da API.
  Future<void> _executar(Future<void> Function() acao) async {
    setState(() => _ocupado = true);
    try {
      await acao();
    } on SessaoExpiradaException {
      // a Sessao já voltou para a tela de login com o aviso
    } on ApiException catch (e) {
      _mostrar(e.mensagem, erro: true);
    } on OfflineException catch (e) {
      _mostrar(e.mensagem, erro: true);
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  // =====================================================
  // Ações
  // =====================================================

  Future<void> _consultar([int? idInformado]) async {
    final id = idInformado ?? _lerInt(_idConsulta);
    if (id == null) {
      _mostrar('Digite o número da conta para abrir.', erro: true);
      return;
    }

    await _executar(() async {
      final leitura = await _banco.consultar(id);
      setState(() {
        _contaSelecionada = id;
        _contaLidaOnline = leitura.online;
        _idConsulta.text = '$id';
      });
      if (!leitura.online) {
        _mostrar(
          'Sem conexão: mostrando o último saldo conhecido da conta $id.',
          alerta: true,
        );
      }
    });
  }

  Future<void> _operar(TipoOperacao tipo) async {
    final id = _lerInt(_idOperacao);
    final valor = _lerValor(_valor);
    final destino = _lerInt(_idDestino);

    if (id == null) {
      _mostrar('Informe o número da conta.', erro: true);
      return;
    }
    if (valor == null || valor <= 0) {
      _mostrar('Informe um valor maior que zero.', erro: true);
      return;
    }
    if (tipo == TipoOperacao.transferencia) {
      if (destino == null) {
        _mostrar('Informe a conta de destino.', erro: true);
        return;
      }
      if (destino == id) {
        _mostrar('Origem e destino precisam ser contas diferentes.', erro: true);
        return;
      }
    }

    await _executar(() async {
      final ResultadoOperacao resultado = switch (tipo) {
        TipoOperacao.deposito => await _banco.depositar(id, valor),
        TipoOperacao.saque => await _banco.sacar(id, valor),
        TipoOperacao.transferencia =>
          await _banco.transferir(id, destino!, valor),
      };
      setState(() {
        _contaSelecionada = id;
        _idConsulta.text = '$id';
      });
      _mostrar(resultado.mensagem, alerta: !resultado.online);
      _valor.clear();
    });
  }

  Future<void> _criarConta() async {
    final titular = _titular.text.trim();
    final saldo = _lerValor(_saldoInicial);
    if (titular.isEmpty || saldo == null || saldo < 0) {
      _mostrar('Informe o titular e um saldo inicial válido.', erro: true);
      return;
    }

    await _executar(() async {
      final conta = await _banco.criarConta(
        agencia: _agenciaNovaConta,
        titular: titular,
        saldoInicial: saldo,
      );
      _titular.clear();
      setState(() {
        _contaSelecionada = conta.id;
        _contaLidaOnline = true;
        _idConsulta.text = '${conta.id}';
      });
      _mostrar('Conta ${conta.id} criada na Agência ${conta.agencia}.');
    });
  }

  // =====================================================
  // Gavetas (bottom sheets) das operações
  // =====================================================

  Future<void> _abrirOperacao(TipoOperacao tipo) async {
    _idOperacao.text = _contaSelecionada == null ? '' : '$_contaSelecionada';
    _valor.clear();
    _idDestino.clear();

    final confirmou = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (contexto) => _Gaveta(
        titulo: switch (tipo) {
          TipoOperacao.deposito => 'Depositar',
          TipoOperacao.saque => 'Sacar',
          TipoOperacao.transferencia => 'Transferir',
        },
        subtitulo: tipo == TipoOperacao.transferencia
            ? 'O destino pode ser de outra agência: o crédito vai pelo RabbitMQ.'
            : 'Sem conexão, a operação fica guardada e sincroniza sozinha depois.',
        botao: switch (tipo) {
          TipoOperacao.deposito => 'Confirmar depósito',
          TipoOperacao.saque => 'Confirmar saque',
          TipoOperacao.transferencia => 'Confirmar transferência',
        },
        campos: [
          _campo(
            _idOperacao,
            tipo == TipoOperacao.transferencia ? 'Conta de origem' : 'Conta',
            Icons.account_balance_wallet_outlined,
          ),
          if (tipo == TipoOperacao.transferencia)
            _campo(_idDestino, 'Conta de destino', Icons.call_received),
          _campo(
            _valor,
            'Valor (R\$)',
            Icons.payments_outlined,
            decimal: true,
          ),
        ],
      ),
    );

    if (confirmou == true) await _operar(tipo);
  }

  Future<void> _abrirNovaConta() async {
    final confirmou = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (contexto) => StatefulBuilder(
        builder: (contexto, atualizar) => _Gaveta(
          titulo: 'Nova conta',
          subtitulo: 'O número da conta é gerado pela agência escolhida '
              '(regra id % 3).',
          botao: 'Criar conta',
          campos: [
            _campo(_titular, 'Titular', Icons.person_outline, numero: false),
            _campo(
              _saldoInicial,
              'Saldo inicial (R\$)',
              Icons.payments_outlined,
              decimal: true,
            ),
            SegmentedButton<int>(
              segments: [
                for (var a = 0; a < Config.numeroAgencias; a++)
                  ButtonSegment(value: a, label: Text('Agência $a')),
              ],
              selected: {_agenciaNovaConta},
              showSelectedIcon: false,
              onSelectionChanged: (selecao) {
                atualizar(() => _agenciaNovaConta = selecao.first);
              },
            ),
          ],
        ),
      ),
    );

    if (confirmou == true) await _criarConta();
  }

  Widget _campo(
    TextEditingController controlador,
    String rotulo,
    IconData icone, {
    bool numero = true,
    bool decimal = false,
  }) {
    return TextField(
      controller: controlador,
      keyboardType: !numero
          ? TextInputType.text
          : TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(
        labelText: rotulo,
        prefixIcon: Icon(icone),
      ),
    );
  }

  // =====================================================
  // Tela
  // =====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: const _Marca(),
        actions: [
          ListenableBuilder(
            listenable: _banco,
            builder: (context, _) =>
                Center(child: _IndicadorConexao(banco: _banco)),
          ),
          IconButton(
            tooltip: 'Sair',
            onPressed: widget.sessao.logout,
            icon: const Icon(Icons.logout),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: RefreshIndicator(
            onRefresh: () async {
              await widget.lideranca.consultar();
              final id = _contaSelecionada;
              if (id != null) await _consultar(id);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                _barraConsulta(),
                const SizedBox(height: 16),
                ListenableBuilder(
                  listenable: _banco,
                  builder: (context, _) {
                    final id = _contaSelecionada;
                    final conta = id == null ? null : _banco.contaEmCache(id);
                    return CartaoSaldo(
                      conta: conta,
                      saldoProvisorio:
                          conta == null ? null : _banco.saldoProvisorio(conta.id),
                      pendentes: conta == null
                          ? 0
                          : _banco.pendentesDaConta(conta.id).length,
                      lidaOnline: _contaLidaOnline && _banco.online,
                    );
                  },
                ),
                const SizedBox(height: 20),
                _acoes(),
                const SizedBox(height: 20),
                _contasNoAparelho(),
                PainelLideranca(lideranca: widget.lideranca),
                const SizedBox(height: 16),
                PainelPendentes(banco: _banco),
                const SizedBox(height: 16),
                _cartaoEventos(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _barraConsulta() {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _idConsulta,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Número da conta',
              prefixIcon: Icon(Icons.search),
            ),
            onSubmitted: (_) => _consultar(),
          ),
        ),
        const SizedBox(width: 10),
        FilledButton(
          onPressed: _ocupado ? null : () => _consultar(),
          child: const Text('Consultar'),
        ),
      ],
    );
  }

  Widget _acoes() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _BotaoAcao(
          icone: Icons.south,
          rotulo: 'Depositar',
          aoTocar: _ocupado ? null : () => _abrirOperacao(TipoOperacao.deposito),
        ),
        _BotaoAcao(
          icone: Icons.north,
          rotulo: 'Sacar',
          aoTocar: _ocupado ? null : () => _abrirOperacao(TipoOperacao.saque),
        ),
        _BotaoAcao(
          icone: Icons.swap_horiz,
          rotulo: 'Transferir',
          aoTocar:
              _ocupado ? null : () => _abrirOperacao(TipoOperacao.transferencia),
        ),
        _BotaoAcao(
          icone: Icons.person_add_alt,
          rotulo: 'Nova conta',
          aoTocar: _ocupado ? null : _abrirNovaConta,
        ),
      ],
    );
  }

  Widget _contasNoAparelho() {
    return ListenableBuilder(
      listenable: _banco,
      builder: (context, _) {
        final contas = _banco.contasEmCache;
        if (contas.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Contas neste aparelho',
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Cores.nevoa,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in contas)
                    ChoiceChip(
                      label: Text('${c.id}  ${c.titular}'),
                      selected: c.id == _contaSelecionada,
                      onSelected: (_) => _consultar(c.id),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _cartaoEventos(BuildContext context) {
    return Card(
      child: ListenableBuilder(
        listenable: _banco,
        builder: (context, _) => Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 20),
            childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            title: Text(
              'Log de sincronização (${_banco.eventos.length})',
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            children: [
              if (_banco.eventos.isEmpty)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('Nada por enquanto.'),
                ),
              for (final e in _banco.eventos)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(e, style: Theme.of(context).textTheme.bodySmall),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Formulário dentro da gaveta: título, campos e botão de confirmar.
/// Devolve `true` ao confirmar (quem abriu executa a operação).
class _Gaveta extends StatelessWidget {
  const _Gaveta({
    required this.titulo,
    required this.subtitulo,
    required this.botao,
    required this.campos,
  });

  final String titulo;
  final String subtitulo;
  final String botao;
  final List<Widget> campos;

  @override
  Widget build(BuildContext context) {
    final texto = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        24,
        0,
        24,
        24 + MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                titulo,
                style: texto.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(subtitulo, style: texto.bodyMedium?.copyWith(color: Cores.nevoa)),
              const SizedBox(height: 20),
              for (final campo in campos) ...[
                campo,
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(botao),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BotaoAcao extends StatelessWidget {
  const _BotaoAcao({
    required this.icone,
    required this.rotulo,
    required this.aoTocar,
  });

  final IconData icone;
  final String rotulo;
  final VoidCallback? aoTocar;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: aoTocar,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
                border: Border.all(color: Cores.borda),
              ),
              child: Icon(icone, color: Cores.geleira, size: 26),
            ),
            const SizedBox(height: 8),
            Text(
              rotulo,
              style: Theme.of(context)
                  .textTheme
                  .labelLarge
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}

class _Marca extends StatelessWidget {
  const _Marca();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: Cores.abismo,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(Icons.ac_unit, color: Cores.gelo, size: 20),
        ),
        const SizedBox(width: 10),
        Text(
          'ICEIBank',
          style: Theme.of(context)
              .textTheme
              .titleLarge
              ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
        ),
      ],
    );
  }
}

class _IndicadorConexao extends StatelessWidget {
  const _IndicadorConexao({required this.banco});

  final BancoRepositorio banco;

  @override
  Widget build(BuildContext context) {
    final pendentes = banco.quantidadePendentes;
    final online = banco.online;
    final cor = online ? Cores.sucesso : Cores.erro;

    final String rotulo;
    if (!online) {
      rotulo = pendentes > 0 ? 'Offline, $pendentes na fila' : 'Offline';
    } else if (banco.sincronizando) {
      rotulo = 'Sincronizando';
    } else {
      rotulo = pendentes > 0 ? 'Online, $pendentes na fila' : 'Online';
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: cor.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(online ? Icons.wifi : Icons.wifi_off, size: 16, color: cor),
          const SizedBox(width: 6),
          Text(
            rotulo,
            style: Theme.of(context)
                .textTheme
                .labelMedium
                ?.copyWith(color: cor, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
