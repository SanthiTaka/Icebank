import 'package:flutter/material.dart';

import '../config.dart';
import '../models/conta_local.dart';
import '../models/operacao_pendente.dart';
import '../services/api_client.dart';
import '../services/banco_repositorio.dart';
import '../services/lideranca_service.dart';
import '../services/sessao.dart';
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

  TipoOperacao _tipo = TipoOperacao.deposito;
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
    final cores = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(mensagem),
          duration: const Duration(seconds: 5),
          backgroundColor: erro
              ? cores.error
              : alerta
                  ? Colors.orange.shade800
                  : Colors.green.shade700,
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
      _mostrar('Informe o ID da conta.', erro: true);
      return;
    }

    await _executar(() async {
      final leitura = await _banco.consultar(id);
      setState(() {
        _contaSelecionada = id;
        _contaLidaOnline = leitura.online;
        _idConsulta.text = '$id';
        if (_idOperacao.text.isEmpty) _idOperacao.text = '$id';
      });
      if (!leitura.online) {
        _mostrar(
          'Sem conexão: mostrando o último saldo conhecido da conta $id.',
          alerta: true,
        );
      }
    });
  }

  Future<void> _operar() async {
    final id = _lerInt(_idOperacao);
    final valor = _lerValor(_valor);
    final destino = _lerInt(_idDestino);

    if (id == null) {
      _mostrar('Informe o ID da conta.', erro: true);
      return;
    }
    if (valor == null || valor <= 0) {
      _mostrar('Informe um valor maior que zero.', erro: true);
      return;
    }
    if (_tipo == TipoOperacao.transferencia) {
      if (destino == null) {
        _mostrar('Informe a conta de destino.', erro: true);
        return;
      }
      if (destino == id) {
        _mostrar('Origem e destino devem ser diferentes.', erro: true);
        return;
      }
    }

    await _executar(() async {
      final ResultadoOperacao resultado = switch (_tipo) {
        TipoOperacao.deposito => await _banco.depositar(id, valor),
        TipoOperacao.saque => await _banco.sacar(id, valor),
        TipoOperacao.transferencia =>
          await _banco.transferir(id, destino!, valor),
      };
      setState(() => _contaSelecionada = id);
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
        _idOperacao.text = '${conta.id}';
      });
      _mostrar(
        'Conta ${conta.id} criada na Agência ${conta.agencia}.',
      );
    });
  }

  // =====================================================
  // Tela
  // =====================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ICEIBank'),
        actions: [
          ListenableBuilder(
            listenable: _banco,
            builder: (context, _) => _IndicadorConexao(banco: _banco),
          ),
          IconButton(
            tooltip: 'Sair',
            onPressed: widget.sessao.logout,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await widget.lideranca.consultar();
          final id = _contaSelecionada;
          if (id != null) await _consultar(id);
        },
        child: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            PainelLideranca(lideranca: widget.lideranca),
            const SizedBox(height: 8),
            _cartaoConsulta(context),
            const SizedBox(height: 8),
            _cartaoOperacoes(context),
            const SizedBox(height: 8),
            PainelPendentes(banco: _banco),
            const SizedBox(height: 8),
            _cartaoCriarConta(context),
            const SizedBox(height: 8),
            _cartaoEventos(context),
          ],
        ),
      ),
    );
  }

  Widget _cartaoConsulta(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: ListenableBuilder(
          listenable: _banco,
          builder: (context, _) {
            final id = _contaSelecionada;
            final conta = id == null ? null : _banco.contaEmCache(id);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Saldo', style: Theme.of(context).textTheme.titleMedium),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _idConsulta,
                        keyboardType: TextInputType.number,
                        decoration:
                            const InputDecoration(labelText: 'ID da conta'),
                        onSubmitted: (_) => _consultar(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _ocupado ? null : () => _consultar(),
                      child: const Text('Consultar'),
                    ),
                  ],
                ),
                if (conta != null) ...[
                  const SizedBox(height: 12),
                  _ResumoConta(
                    conta: conta,
                    saldoProvisorio: _banco.saldoProvisorio(conta.id)!,
                    pendentes: _banco.pendentesDaConta(conta.id).length,
                    lidaOnline: _contaLidaOnline && _banco.online,
                  ),
                ],
                if (_banco.contasEmCache.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Contas no cache local (toque para abrir):',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final c in _banco.contasEmCache)
                        ActionChip(
                          label: Text('${c.id} · ${c.titular}'),
                          onPressed: () => _consultar(c.id),
                        ),
                    ],
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _cartaoOperacoes(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Operações', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<TipoOperacao>(
              segments: [
                for (final tipo in TipoOperacao.values)
                  ButtonSegment(value: tipo, label: Text(tipo.rotulo)),
              ],
              selected: {_tipo},
              onSelectionChanged: (selecao) =>
                  setState(() => _tipo = selecao.first),
            ),
            TextField(
              controller: _idOperacao,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _tipo == TipoOperacao.transferencia
                    ? 'Conta de origem'
                    : 'ID da conta',
              ),
            ),
            if (_tipo == TipoOperacao.transferencia)
              TextField(
                controller: _idDestino,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Conta de destino',
                  helperText: 'Pode ser de outra agência (crédito via RabbitMQ)',
                ),
              ),
            TextField(
              controller: _valor,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Valor (R\$)'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _ocupado ? null : _operar,
              icon: const Icon(Icons.send),
              label: Text('Confirmar ${_tipo.rotulo.toLowerCase()}'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cartaoCriarConta(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: const Text('Criar conta'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          TextField(
            controller: _titular,
            decoration: const InputDecoration(labelText: 'Titular'),
          ),
          TextField(
            controller: _saldoInicial,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Saldo inicial'),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            value: _agenciaNovaConta,
            decoration: const InputDecoration(labelText: 'Agência'),
            items: [
              for (var a = 0; a < Config.numeroAgencias; a++)
                DropdownMenuItem(
                  value: a,
                  child: Text('Agência $a (porta ${Config.portaBase + a})'),
                ),
            ],
            onChanged: (valor) =>
                setState(() => _agenciaNovaConta = valor ?? 0),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _ocupado ? null : _criarConta,
            child: const Text('Criar'),
          ),
        ],
      ),
    );
  }

  Widget _cartaoEventos(BuildContext context) {
    return Card(
      child: ListenableBuilder(
        listenable: _banco,
        builder: (context, _) => ExpansionTile(
          title: Text('Log de sincronização (${_banco.eventos.length})'),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [
            if (_banco.eventos.isEmpty) const Text('Nada por enquanto.'),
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
    );
  }
}

class _ResumoConta extends StatelessWidget {
  const _ResumoConta({
    required this.conta,
    required this.saldoProvisorio,
    required this.pendentes,
    required this.lidaOnline,
  });

  final ContaLocal conta;
  final double saldoProvisorio;
  final int pendentes;
  final bool lidaOnline;

  @override
  Widget build(BuildContext context) {
    final estilo = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Conta ${conta.id} · ${conta.titular} · Agência ${conta.agencia}',
            style: estilo.bodyMedium,
          ),
          const SizedBox(height: 4),
          if (pendentes == 0)
            Text(formatarReais(conta.saldo), style: estilo.headlineMedium)
          else ...[
            // UI otimista: saldo provisório em destaque, com aviso claro
            Text(
              formatarReais(saldoProvisorio),
              style: estilo.headlineMedium?.copyWith(
                color: Colors.orange.shade800,
                fontStyle: FontStyle.italic,
              ),
            ),
            Text(
              'Provisório: $pendentes operação(ões) pendente(s) de '
              'sincronização. Último saldo confirmado pela agência: '
              '${formatarReais(conta.saldo)}',
              style: estilo.bodySmall?.copyWith(color: Colors.orange.shade900),
            ),
          ],
          const SizedBox(height: 4),
          Text(
            '${lidaOnline ? 'Online' : 'OFFLINE - dado do cache'} · '
            'atualizado às ${formatarHora(conta.atualizadoEm)} · '
            'vetor ${conta.vetorAtual}',
            style: estilo.bodySmall,
          ),
        ],
      ),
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

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Chip(
        avatar: Icon(
          online ? Icons.wifi : Icons.wifi_off,
          size: 18,
          color: online ? Colors.green.shade800 : Colors.red.shade800,
        ),
        label: Text(
          online
              ? (pendentes > 0 ? 'Online · $pendentes pend.' : 'Online')
              : 'Offline · $pendentes pend.',
        ),
      ),
    );
  }
}
