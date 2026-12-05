import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Identidade visual do ICEIBank: um banco digital "de gelo".
/// Mesma paleta do frontend web (frontend/style.css).
class Cores {
  Cores._();

  /// Fundo do cartão de saldo e da tela de login.
  static const abismo = Color(0xFF0B1B3F);
  static const abismoClaro = Color(0xFF16306B);

  /// Cor das ações principais.
  static const geleira = Color(0xFF1E4FD8);

  /// Destaque frio (vetor da agência dona da conta, líder).
  static const gelo = Color(0xFF8BE8F5);

  /// Fundo das telas.
  static const neve = Color(0xFFEEF3F9);

  static const grafite = Color(0xFF1A2433);
  static const nevoa = Color(0xFF5B6B82);
  static const borda = Color(0xFFD9E2EE);

  static const pendente = Color(0xFFF5A524);
  static const erro = Color(0xFFE5484D);
  static const sucesso = Color(0xFF14A37F);
}

ThemeData temaIceibank() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: Cores.geleira,
      primary: Cores.geleira,
      secondary: Cores.abismoClaro,
      error: Cores.erro,
      surface: Colors.white,
    ),
    scaffoldBackgroundColor: Cores.neve,
  );

  final texto = GoogleFonts.plusJakartaSansTextTheme(base.textTheme).apply(
    bodyColor: Cores.grafite,
    displayColor: Cores.grafite,
  );

  return base.copyWith(
    textTheme: texto,
    appBarTheme: AppBarTheme(
      backgroundColor: Cores.neve,
      foregroundColor: Cores.grafite,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: texto.titleLarge?.copyWith(fontWeight: FontWeight.w800),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: Cores.borda),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Cores.borda),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Cores.borda),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Cores.geleira, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Cores.geleira,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: texto.labelLarge?.copyWith(
          fontWeight: FontWeight.w700,
          fontSize: 15,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      contentTextStyle: texto.bodyMedium?.copyWith(color: Colors.white),
    ),
  );
}

/// Valores em reais com números tabulares (não "pulam" ao mudar).
TextStyle estiloValor(double tamanho, {Color cor = Cores.grafite}) {
  return GoogleFonts.plusJakartaSans(
    fontSize: tamanho,
    fontWeight: FontWeight.w800,
    color: cor,
    letterSpacing: -0.5,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}
