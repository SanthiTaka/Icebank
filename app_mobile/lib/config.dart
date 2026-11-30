import 'package:flutter/foundation.dart' show kIsWeb;

/// Configurações do app. Espelham o AgenciaConfig.java do backend.
class Config {
  Config._();

  static const int numeroAgencias = 3;

  /// 4000 + OFFSET pessoal (93) - igual ao AgenciaConfig.PORTA_BASE.
  static const int portaBase = 4093;

  /// No emulador Android, 10.0.2.2 é o "localhost" do computador.
  /// No Flutter web (Chrome), o próprio localhost. Em celular físico,
  /// troque na tela de login pelo IP do computador na rede (ex.: 192.168.0.10).
  static String get hostPadrao => kIsWeb ? 'localhost' : '10.0.2.2';

  /// Intervalo do polling de GET /bully/lider (painel de liderança).
  static const Duration intervaloLideranca = Duration(seconds: 3);

  /// Timeout das chamadas de liderança (curto: a tela não pode travar).
  static const Duration timeoutLideranca = Duration(milliseconds: 1500);

  /// Timeout das operações bancárias.
  static const Duration timeoutRequisicao = Duration(seconds: 4);

  /// De quanto em quanto tempo o app tenta esvaziar a fila de pendentes
  /// (além da tentativa imediata quando a conectividade volta).
  static const Duration intervaloSincronizacao = Duration(seconds: 5);

  /// Mesma regra de partição do backend: conta pertence à agência id % 3.
  static int agenciaDaConta(int idConta) => idConta % numeroAgencias;
}

String formatarReais(double valor) => 'R\$ ${valor.toStringAsFixed(2)}';

String formatarHora(DateTime data) {
  String dois(int n) => n.toString().padLeft(2, '0');
  return '${dois(data.hour)}:${dois(data.minute)}:${dois(data.second)}';
}
