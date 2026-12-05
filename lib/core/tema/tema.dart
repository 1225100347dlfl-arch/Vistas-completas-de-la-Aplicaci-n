import 'package:flutter/material.dart';

/// Sistema visual de LavaYa.
///
///  - Primario (azul): marca, navegación y acciones principales.
///  - Secundario (turquesa): acentos y elementos de apoyo.
///  - Semánticos: éxito (verde), atención (ámbar), peligro (rojo), información (azul).
///
/// Los colores semánticos se leen con `context.colores` para que funcionen
/// igual en modo claro y oscuro con contraste adecuado.
class PaletaLava {
  const PaletaLava._();

  /// Azul principal de la marca LavaYa.
  static const Color primario = Color(0xFF2362B0);
  /// Verde azulado secundario.
  static const Color secundario = Color(0xFF0F9D8F);

  /// Degradado de la marca para encabezados y la pantalla de carga.
  static const LinearGradient degradado = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1B55A0), Color(0xFF3D8BEA)],
  );
}

@immutable
/// Colores con significado (éxito, atención, peligro, información, neutro) para el modo claro y el oscuro.
class ColoresSemanticos extends ThemeExtension<ColoresSemanticos> {
  /// Crea una instancia de [ColoresSemanticos].
  const ColoresSemanticos({
    required this.exito,
    required this.exitoSuave,
    required this.atencion,
    required this.atencionSuave,
    required this.peligro,
    required this.peligroSuave,
    required this.info,
    required this.infoSuave,
    required this.neutro,
    required this.neutroSuave,
    required this.estrella,
    required this.sombra,
  });

  /// Exito.
  final Color exito;
  /// Exito suave.
  final Color exitoSuave;
  /// Atencion.
  final Color atencion;
  /// Atencion suave.
  final Color atencionSuave;
  /// Peligro.
  final Color peligro;
  /// Peligro suave.
  final Color peligroSuave;
  /// Info.
  final Color info;
  /// Info suave.
  final Color infoSuave;
  /// Neutro.
  final Color neutro;
  /// Neutro suave.
  final Color neutroSuave;
  /// Estrella.
  final Color estrella;
  /// Sombra.
  final Color sombra;

  /// Colores semánticos del modo claro.
  static const claro = ColoresSemanticos(
    exito: Color(0xFF1E7F46),
    exitoSuave: Color(0xFFE3F5EA),
    atencion: Color(0xFF9A5B00),
    atencionSuave: Color(0xFFFFF3D6),
    peligro: Color(0xFFC62828),
    peligroSuave: Color(0xFFFDEAEA),
    info: Color(0xFF2362B0),
    infoSuave: Color(0xFFEAF2FD),
    neutro: Color(0xFF5B6B84),
    neutroSuave: Color(0xFFEEF1F6),
    estrella: Color(0xFFF5A623),
    sombra: Color(0x141B3A6B),
  );

  /// Colores semánticos del modo oscuro.
  static const oscuro = ColoresSemanticos(
    exito: Color(0xFF6DD39A),
    exitoSuave: Color(0xFF173A28),
    atencion: Color(0xFFFFC266),
    atencionSuave: Color(0xFF3D2E12),
    peligro: Color(0xFFFF8A80),
    peligroSuave: Color(0xFF3F1C1C),
    info: Color(0xFF8AB8FF),
    infoSuave: Color(0xFF1B2D4A),
    neutro: Color(0xFFAAB6C8),
    neutroSuave: Color(0xFF232B38),
    estrella: Color(0xFFFFC14D),
    sombra: Color(0x33000000),
  );

  @override
  ColoresSemanticos copyWith({Color? exito}) => this;

  @override
  ColoresSemanticos lerp(ThemeExtension<ColoresSemanticos>? other, double t) {
    if (other is! ColoresSemanticos) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return ColoresSemanticos(
      exito: l(exito, other.exito),
      exitoSuave: l(exitoSuave, other.exitoSuave),
      atencion: l(atencion, other.atencion),
      atencionSuave: l(atencionSuave, other.atencionSuave),
      peligro: l(peligro, other.peligro),
      peligroSuave: l(peligroSuave, other.peligroSuave),
      info: l(info, other.info),
      infoSuave: l(infoSuave, other.infoSuave),
      neutro: l(neutro, other.neutro),
      neutroSuave: l(neutroSuave, other.neutroSuave),
      estrella: l(estrella, other.estrella),
      sombra: l(sombra, other.sombra),
    );
  }
}

/// Atajos para leer el tema desde el [BuildContext]: `context.colores`, `context.textos`, `context.esOscuro`.
extension ContextoTema on BuildContext {
  /// Tema actual.
  ThemeData get tema => Theme.of(this);
  /// Esquema de colores del tema actual.
  ColorScheme get esquema => Theme.of(this).colorScheme;
  /// Estilos de texto del tema actual.
  TextTheme get textos => Theme.of(this).textTheme;
  /// Colores.
  ColoresSemanticos get colores =>
      Theme.of(this).extension<ColoresSemanticos>() ?? ColoresSemanticos.claro;
  /// Indica si es oscuro.
  bool get esOscuro => Theme.of(this).brightness == Brightness.dark;

  /// true en tabletas, escritorio o teléfono horizontal amplio.
  bool get esPantallaAmplia => MediaQuery.sizeOf(this).width >= 840;
}

/// Temas Material 3 de LavaYa (claro y oscuro) y medidas comunes como el radio de las tarjetas.
class TemaLava {
  const TemaLava._();

  /// Radio.
  static const double radio = 18;
  /// Radio tarjeta.
  static const double radioTarjeta = 22;

  // Se construyen una sola vez: crear un ThemeData nuevo en cada
  // reconstrucción obligaba a avisar a toda la app de un "cambio de tema"
  // (lento y fuente de errores al cambiar de pantalla).
  static final ThemeData _claro = _construir(Brightness.light);
  static final ThemeData _oscuro = _construir(Brightness.dark);
  /// Tema claro de LavaYa.
  static ThemeData claro() => _claro;
  /// Tema oscuro de LavaYa.
  static ThemeData oscuro() => _oscuro;

  static ThemeData _construir(Brightness brillo) {
    final oscuro = brillo == Brightness.dark;
    final esquema = ColorScheme.fromSeed(
      seedColor: PaletaLava.primario,
      brightness: brillo,
      primary: oscuro ? const Color(0xFF8AB8FF) : PaletaLava.primario,
      secondary: oscuro ? const Color(0xFF5FD4C6) : PaletaLava.secundario,
      surface: oscuro ? const Color(0xFF121821) : Colors.white,
      error: oscuro ? const Color(0xFFFF8A80) : const Color(0xFFC62828),
    );
    final fondo = oscuro ? const Color(0xFF0B1017) : const Color(0xFFF4F7FC);
    final borde = oscuro ? const Color(0xFF263142) : const Color(0xFFDDE5F1);
    const redondeo = BorderRadius.all(Radius.circular(radio));

    final base = ThemeData(useMaterial3: true, colorScheme: esquema, brightness: brillo);
    final textos = base.textTheme.copyWith(
      headlineMedium: base.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
      headlineSmall: base.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleLarge: base.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: base.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      labelLarge: base.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );

    return base.copyWith(
      scaffoldBackgroundColor: fondo,
      textTheme: textos,
      extensions: [oscuro ? ColoresSemanticos.oscuro : ColoresSemanticos.claro],
      dividerTheme: DividerThemeData(color: borde, space: 1),
      appBarTheme: AppBarTheme(
        backgroundColor: fondo,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: textos.titleLarge?.copyWith(
          color: esquema.onSurface,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.3,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (e) => e.contains(WidgetState.selected) ? Colors.white : (oscuro ? const Color(0xFF8A97AB) : Colors.white)),
        trackColor: WidgetStateProperty.resolveWith((e) => e.contains(WidgetState.selected)
            ? const Color(0xFF1E9E55)
            : (oscuro ? const Color(0xFF263142) : const Color(0xFFCBD5E3))),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 6,
        activeTrackColor: esquema.primary,
        inactiveTrackColor: esquema.primary.withValues(alpha: 0.15),
        thumbColor: esquema.primary,
        overlayColor: esquema.primary.withValues(alpha: 0.12),
        valueIndicatorColor: esquema.primary,
        showValueIndicator: ShowValueIndicator.onlyForDiscrete,
      ),
      cardTheme: CardThemeData(
        color: esquema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radioTarjeta),
          side: BorderSide(color: borde),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: oscuro ? const Color(0xFF161E2A) : Colors.white,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: redondeo, borderSide: BorderSide(color: borde)),
        enabledBorder: OutlineInputBorder(borderRadius: redondeo, borderSide: BorderSide(color: borde)),
        focusedBorder: OutlineInputBorder(borderRadius: redondeo, borderSide: BorderSide(color: esquema.primary, width: 2)),
        errorBorder: OutlineInputBorder(borderRadius: redondeo, borderSide: BorderSide(color: esquema.error)),
        focusedErrorBorder: OutlineInputBorder(borderRadius: redondeo, borderSide: BorderSide(color: esquema.error, width: 2)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: const RoundedRectangleBorder(borderRadius: redondeo),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 52),
          shape: const RoundedRectangleBorder(borderRadius: redondeo),
          side: BorderSide(color: borde),
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const StadiumBorder(),
        side: BorderSide(color: borde),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: esquema.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shadowColor: Colors.transparent,
        indicatorColor: esquema.primary.withValues(alpha: 0.14),
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((estados) => textos.labelSmall?.copyWith(
              fontWeight: estados.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
              color: estados.contains(WidgetState.selected) ? esquema.primary : esquema.onSurfaceVariant,
            )),
        iconTheme: WidgetStateProperty.resolveWith((estados) => IconThemeData(
              size: 24,
              color: estados.contains(WidgetState.selected) ? esquema.primary : esquema.onSurfaceVariant,
            )),
        height: 70,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: esquema.primary,
        foregroundColor: esquema.onPrimary,
        elevation: 3,
        highlightElevation: 6,
        shape: const StadiumBorder(),
        extendedTextStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      listTileTheme: const ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          shape: const StadiumBorder(),
          side: BorderSide(color: borde),
          selectedBackgroundColor: esquema.primary.withValues(alpha: 0.14),
          selectedForegroundColor: esquema.primary,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: esquema.primary,
        linearTrackColor: esquema.primary.withValues(alpha: 0.12),
        linearMinHeight: 6,
        borderRadius: const BorderRadius.all(Radius.circular(6)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: esquema.surface,
        indicatorColor: esquema.primary.withValues(alpha: 0.14),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
        backgroundColor: oscuro ? const Color(0xFFE6ECF5) : const Color(0xFF14213D),
        contentTextStyle: TextStyle(color: oscuro ? const Color(0xFF0B1017) : Colors.white, fontSize: 15),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: esquema.surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: esquema.surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24))),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
      }),
    );
  }
}
