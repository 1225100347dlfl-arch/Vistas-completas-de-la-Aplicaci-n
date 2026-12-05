import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/tema/iconos.dart';
import '../../core/tema/tema.dart';
import '../proveedores/sesion.dart';

/// Pantalla de carga del router: muestra la lavadora mientras se comprueba la
/// sesión; el router redirige al terminar.
class SplashPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [SplashPantalla].
  const SplashPantalla({super.key});

  @override
  ConsumerState<SplashPantalla> createState() => _SplashPantallaState();
}

class _SplashPantallaState extends ConsumerState<SplashPantalla> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(sesionProvider).iniciar());
  }

  @override
  Widget build(BuildContext context) {
    final sesion = ref.watch(sesionProvider);
    final error = sesion.estado == EstadoSesion.error;
    return VistaCargaLavadora(
      // Si la app ya mostró la lavadora mientras arrancaba, no se repite la entrada.
      continuar: VistaCargaLavadora.yaMostrada,
      error: error ? (sesion.error ?? 'No se pudo iniciar.') : null,
      alReintentar: () => ref.read(sesionProvider).reintentar(),
    );
  }
}

/// La lavadora que gira, burbujas, olas y mensajes. No depende de Supabase ni
/// de Riverpod, así que se dibuja desde el primer cuadro de la app.
///
/// Arranca exactamente igual que la pantalla nativa de Android (fondo azul
/// liso y la lavadora quieta al centro, al 80 %), por eso no se ve ninguna
/// pantalla azul vacía: la lavadora crece, se pone a girar y aparecen el
/// degradado y los textos.
///
/// Si el teléfono tiene activado "reducir movimiento", todo queda quieto.
class VistaCargaLavadora extends StatefulWidget {
  /// Crea una instancia de [VistaCargaLavadora].
  const VistaCargaLavadora({super.key, this.continuar = false, this.error, this.alReintentar});

  /// true cuando la lavadora ya estaba en pantalla (no repetir la entrada).
  final bool continuar;
  /// Error.
  final String? error;
  /// Se llama al reintentar.
  final VoidCallback? alReintentar;

  /// Se marca la primera vez que se dibuja, para que la pantalla de carga del
  /// router continúe la animación en lugar de empezarla otra vez.
  static bool yaMostrada = false;

  /// Dónde iba la animación al cambiar de la pantalla de arranque a la del
  /// router, para seguir justo desde ahí (sin saltos).
  static double _entradaPrevia = 0;
  static double _cicloPrevio = 0;

  /// Tamaño con que la dibuja Android al abrir la app (ver res/drawable).
  static const escalaNativa = 0.8;

  @override
  State<VistaCargaLavadora> createState() => _VistaCargaLavadoraState();
}

class _VistaCargaLavadoraState extends State<VistaCargaLavadora> with TickerProviderStateMixin {
  /// Entrada única (crecer, degradado, nombre, pie).
  late final AnimationController _entrada = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
    value: widget.continuar ? VistaCargaLavadora._entradaPrevia : 0,
  )..forward();

  /// Movimiento continuo (burbujas, olas, tambor).
  late final AnimationController _ciclo = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
    value: widget.continuar ? VistaCargaLavadora._cicloPrevio : 0,
  )..repeat();

  static const _mensajes = [
    'Recolección y entrega a domicilio',
    'Sigue a tu repartidor en el mapa',
    'Paga en efectivo, con tarjeta o por transferencia',
    'Tu ropa limpia, sin salir de casa',
  ];
  int _mensaje = 0;
  bool _sinMovimiento = false;

  Animation<double> _tramo(double a, double b, [Curve c = Curves.easeOutCubic]) =>
      CurvedAnimation(parent: _entrada, curve: Interval(a, b, curve: c));

  @override
  void initState() {
    super.initState();
    VistaCargaLavadora.yaMostrada = true;
    _rotarMensajes();
  }

  Future<void> _rotarMensajes() async {
    while (mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 2200));
      if (!mounted || _sinMovimiento) return;
      setState(() => _mensaje = (_mensaje + 1) % _mensajes.length);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sinMovimiento = MediaQuery.disableAnimationsOf(context);
    if (_sinMovimiento) {
      _entrada.value = 1;
      _ciclo.stop();
    }
  }

  @override
  void dispose() {
    VistaCargaLavadora._entradaPrevia = _entrada.value;
    VistaCargaLavadora._cicloPrevio = _ciclo.value;
    _entrada.dispose();
    _ciclo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final crecer = _tramo(0, 0.35, Curves.easeOutBack);
    final degradado = _tramo(0, 0.4);
    final nombre = _tramo(0.25, 0.7);
    final pie = _tramo(0.55, 1);
    final error = widget.error;
    const tamano = Size(150, 172);

    return Scaffold(
      // Mismo azul liso que la pantalla nativa; el degradado aparece encima.
      backgroundColor: const Color(0xFF1B55A0),
      body: Stack(children: [
        Positioned.fill(
          child: FadeTransition(
            opacity: degradado,
            child: const DecoratedBox(decoration: BoxDecoration(gradient: PaletaLava.degradado)),
          ),
        ),
        // Burbujas y olas decorativas (no se leen con el lector de pantalla).
        Positioned.fill(
          child: FadeTransition(
            opacity: degradado,
            child: ExcludeSemantics(
              child: RepaintBoundary(child: CustomPaint(painter: _PintorAgua(_ciclo))),
            ),
          ),
        ),
        // La lavadora va exactamente al centro de la pantalla, como en Android.
        Center(
          child: ScaleTransition(
            scale: Tween<double>(begin: VistaCargaLavadora.escalaNativa, end: 1).animate(crecer),
            child: Semantics(
              label: 'Logotipo de LavaYa',
              child: RepaintBoundary(
                child: CustomPaint(size: tamano, painter: _PintorLavadora(_ciclo, encendida: error == null)),
              ),
            ),
          ),
        ),
        // Nombre y mensajes, debajo de la lavadora.
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, caja) => Padding(
              padding: EdgeInsets.only(top: caja.maxHeight / 2 + tamano.height / 2 + 26),
              child: Column(children: [
                FadeTransition(
                  opacity: nombre,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.4), end: Offset.zero).animate(nombre),
                    child: const Text('LavaYa',
                        style: TextStyle(color: Colors.white, fontSize: 44, fontWeight: FontWeight.w900, letterSpacing: -1.2)),
                  ),
                ),
                const SizedBox(height: 8),
                FadeTransition(
                  opacity: pie,
                  child: SizedBox(
                    height: 44,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 450),
                      transitionBuilder: (hijo, anim) => FadeTransition(
                        opacity: anim,
                        child: SlideTransition(
                          position: Tween<Offset>(begin: const Offset(0, 0.3), end: Offset.zero).animate(anim),
                          child: hijo,
                        ),
                      ),
                      child: Padding(
                        key: ValueKey(_mensaje),
                        padding: const EdgeInsets.symmetric(horizontal: 32),
                        child: Text(_mensajes[_mensaje],
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 16, height: 1.3)),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
        // Pie: "Preparando todo…" o el aviso de error con Reintentar.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 40),
              child: FadeTransition(
                opacity: pie,
                child: error != null
                    ? Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 28),
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                          ),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Ic.wifiOff, color: Colors.white, size: 30),
                            const SizedBox(height: 10),
                            Text(error,
                                textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 15)),
                            if (widget.alReintentar != null) ...[
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white, foregroundColor: PaletaLava.primario),
                                onPressed: widget.alReintentar,
                                icon: const Icon(Ic.refresh),
                                label: const Text('Reintentar'),
                              ),
                            ],
                          ]),
                        ),
                      )
                    : Semantics(
                        label: 'Cargando',
                        child: const Text('Preparando todo…',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: Color(0xB3FFFFFF), fontSize: 13, letterSpacing: 0.3)),
                      ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Lavadora dibujada a mano: el tambor gira con agua que se mueve, ropa que
/// da vueltas y burbujas; la luz del panel parpadea mientras carga.
class _PintorLavadora extends CustomPainter {
  _PintorLavadora(this.t, {required this.encendida}) : super(repaint: t);
  final Animation<double> t;
  final bool encendida;

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;
    final w = size.width;
    final h = size.height;
    const azul = Color(0xFF2362B0);

    // Sombra y cuerpo.
    final cuerpo = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, h), const Radius.circular(30));
    canvas.drawRRect(
      cuerpo.shift(const Offset(0, 12)),
      Paint()
        ..color = const Color(0x40000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawRRect(cuerpo, Paint()..color = Colors.white);

    // Panel superior con perilla y luz.
    canvas.drawLine(const Offset(16, 38), Offset(w - 16, 38), Paint()
      ..color = const Color(0xFFDDE7F5)
      ..strokeWidth = 2);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(20, 15, 34, 9), const Radius.circular(5)),
        Paint()..color = const Color(0xFFDDE7F5));
    final luz = encendida ? (0.45 + 0.55 * (0.5 + 0.5 * math.sin(v * math.pi * 12))) : 0.35;
    canvas.drawCircle(Offset(w - 28, 20), 6, Paint()..color = const Color(0xFF2ECC71).withValues(alpha: luz));
    canvas.drawCircle(Offset(w - 46, 20), 4, Paint()..color = const Color(0xFFDDE7F5));

    // Puerta.
    final centro = Offset(w / 2, 38 + (h - 38) / 2 + 2);
    final rPuerta = math.min(w, h - 38) * 0.40;
    canvas.drawCircle(centro, rPuerta + 8, Paint()..color = const Color(0xFFE8EFF9));
    canvas.drawCircle(centro, rPuerta + 8, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = azul);

    // Interior del tambor (recortado al vidrio).
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: centro, radius: rPuerta)));
    canvas.drawCircle(centro, rPuerta, Paint()..color = const Color(0xFFEAF3FF));

    final giro = encendida ? v * math.pi * 2 * 3 : 0.0;
    // Ropa que da vueltas.
    for (final (i, color) in const [Color(0xFFFF8A65), Color(0xFFFFD166), Color(0xFF7C9CFF)].indexed) {
      final ang = giro + i * (math.pi * 2 / 3);
      final p = centro + Offset(math.cos(ang), math.sin(ang)) * rPuerta * 0.5;
      canvas.save();
      canvas.translate(p.dx, p.dy);
      canvas.rotate(ang * 1.5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 20, height: 12), const Radius.circular(5)),
        Paint()..color = color,
      );
      canvas.restore();
    }

    // Agua con olas.
    void ola(double nivel, double amp, double fase, Color color) {
      final base = centro.dy + rPuerta * nivel;
      final camino = Path()..moveTo(centro.dx - rPuerta, centro.dy + rPuerta);
      for (double x = -rPuerta; x <= rPuerta; x += 3) {
        camino.lineTo(centro.dx + x, base + math.sin(x / rPuerta * math.pi * 1.6 + giro * 1.2 + fase) * amp);
      }
      camino
        ..lineTo(centro.dx + rPuerta, centro.dy + rPuerta)
        ..close();
      canvas.drawPath(camino, Paint()..color = color);
    }

    ola(0.05, 5, 0, const Color(0xFF6FB1FF).withValues(alpha: 0.55));
    ola(0.15, 4, math.pi, const Color(0xFF3D8BEA).withValues(alpha: 0.75));

    // Burbujas dentro del tambor.
    for (var i = 0; i < 6; i++) {
      final p = ((encendida ? v * 2 : 0) + i / 6) % 1.0;
      final x = centro.dx + math.sin(i * 1.7 + p * 6) * rPuerta * 0.55;
      final y = centro.dy + rPuerta * (0.9 - p * 1.1);
      canvas.drawCircle(Offset(x, y), 2.5 + (i % 3), Paint()..color = Colors.white.withValues(alpha: 0.85));
    }
    canvas.restore();

    // Reflejo del vidrio.
    canvas.drawArc(
      Rect.fromCircle(center: centro, radius: rPuerta - 6),
      math.pi * 1.1,
      math.pi * 0.45,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5
        ..color = Colors.white.withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(covariant _PintorLavadora oldDelegate) => oldDelegate.encendida != encendida;
}

/// Burbujas que suben y dos olas suaves en la parte baja.
class _PintorAgua extends CustomPainter {
  _PintorAgua(this.t) : super(repaint: t);
  final Animation<double> t;

  // Posición horizontal (0-1), tamaño, velocidad y desfase de cada burbuja.
  static const _burbujas = [
    (0.08, 10.0, 1.0, 0.0), (0.18, 22.0, 0.7, 0.35), (0.3, 8.0, 1.3, 0.6), (0.42, 16.0, 0.9, 0.15),
    (0.55, 12.0, 1.1, 0.8), (0.66, 26.0, 0.6, 0.5), (0.78, 9.0, 1.2, 0.25), (0.88, 18.0, 0.8, 0.7),
    (0.95, 11.0, 1.0, 0.45), (0.25, 14.0, 1.15, 0.9), (0.72, 7.0, 1.4, 0.05),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final v = t.value;

    // Burbujas.
    final relleno = Paint()..color = Colors.white.withValues(alpha: 0.10);
    final borde = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Colors.white.withValues(alpha: 0.28);
    for (final (x, r, vel, fase) in _burbujas) {
      final p = (v * vel + fase) % 1.0;
      final y = size.height * (1.05 - p * 1.15);
      final dx = math.sin((p + fase) * math.pi * 4) * 10;
      final c = Offset(size.width * x + dx, y);
      canvas.drawCircle(c, r, relleno);
      canvas.drawCircle(c, r, borde);
      canvas.drawCircle(c + Offset(-r * 0.35, -r * 0.35), r * 0.18, Paint()..color = Colors.white.withValues(alpha: 0.5));
    }

    // Olas.
    void ola(double alto, double amplitud, double desfase, double opacidad) {
      final base = size.height - alto;
      final camino = Path()..moveTo(0, size.height);
      for (double x = 0; x <= size.width; x += 6) {
        final y = base + math.sin((x / size.width * 2 * math.pi) + v * 2 * math.pi + desfase) * amplitud;
        camino.lineTo(x, y);
      }
      camino
        ..lineTo(size.width, size.height)
        ..close();
      canvas.drawPath(camino, Paint()..color = Colors.white.withValues(alpha: opacidad));
    }

    ola(size.height * 0.13, 10, 0, 0.08);
    ola(size.height * 0.10, 8, math.pi / 1.5, 0.10);
  }

  @override
  bool shouldRepaint(covariant _PintorAgua oldDelegate) => false;
}
