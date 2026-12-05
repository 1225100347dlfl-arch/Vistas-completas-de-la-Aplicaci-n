import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/tema/tema.dart';

/// Texto que acompaña a cada número de estrellas.
const etiquetasEstrellas = ['Toca una estrella', 'Muy malo', 'Malo', 'Regular', 'Bueno', '¡Excelente!'];
/// Emojis estrellas.
const emojisEstrellas = ['⭐', '😞', '😕', '😐', '🙂', '🤩'];

/// Etiquetas rápidas que el cliente puede marcar según cómo le fue.
const etiquetasPositivas = ['Puntual', 'Ropa impecable', 'Buen aroma', 'Bien doblada', 'Repartidor amable', 'Buen precio'];
/// Etiquetas negativas.
const etiquetasNegativas = ['Llegó tarde', 'Faltó una prenda', 'Quedaron manchas', 'Mal doblada', 'Mala atención', 'Muy caro'];

/// Etiquetas rápidas sugeridas según las estrellas: positivas con 4 o 5, de mejora con 1 a 3.
List<String> etiquetasPara(int estrellas) => estrellas >= 4 ? etiquetasPositivas : etiquetasNegativas;

/// Une las [etiquetas] elegidas y el [texto] escrito en un solo comentario de
/// máximo 500 caracteres (lo que permite la base de datos). Devuelve `null`
/// si no hay nada que guardar.
///
/// ```dart
/// componerComentario(['Puntual', 'Ropa impecable'], 'Muy amables');
/// // 'Puntual · Ropa impecable\nMuy amables'
///
/// componerComentario([], '   '); // null
/// ```
String? componerComentario(Iterable<String> etiquetas, String texto) {
  final partes = <String>[
    if (etiquetas.isNotEmpty) etiquetas.join(' · '),
    if (texto.trim().isNotEmpty) texto.trim(),
  ];
  if (partes.isEmpty) return null;
  final unido = partes.join('\n');
  return unido.length <= 500 ? unido : unido.substring(0, 500);
}

/// Estrellas que se pueden tocar o arrastrar con el dedo para calificar.
/// Cada estrella se rellena con animación y "rebota" al elegirla.
class SelectorEstrellas extends StatefulWidget {
  /// Crea una instancia de [SelectorEstrellas].
  const SelectorEstrellas({
    super.key,
    required this.valor,
    required this.alCambiar,
    this.tamano = 46,
    this.habilitado = true,
  });

  /// Valor que se guarda en la base de datos.
  final int valor;
  /// Se llama al cambiar.
  final ValueChanged<int> alCambiar;
  /// Tamaño.
  final double tamano;
  /// Indica si está habilitado.
  final bool habilitado;

  @override
  State<SelectorEstrellas> createState() => _SelectorEstrellasState();
}

class _SelectorEstrellasState extends State<SelectorEstrellas> with SingleTickerProviderStateMixin {
  late final AnimationController _rebote =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  static const _separacion = 6.0;

  double get _anchoCelda => widget.tamano + _separacion;

  @override
  void dispose() {
    _rebote.dispose();
    super.dispose();
  }

  void _elegirEn(double x) {
    if (!widget.habilitado) return;
    final n = (x / _anchoCelda).floor() + 1;
    _elegir(n.clamp(1, 5));
  }

  void _elegir(int n) {
    if (n == widget.valor) return;
    HapticFeedback.selectionClick();
    widget.alCambiar(n);
    _rebote.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final color = context.colores.estrella;
    final vacio = context.colores.neutro.withValues(alpha: 0.35);
    final animar = !MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: 'Calificación',
      value: '${widget.valor} de 5 estrellas',
      increasedValue: '${math.min(5, widget.valor + 1)} de 5 estrellas',
      decreasedValue: '${math.max(1, widget.valor - 1)} de 5 estrellas',
      onIncrease: widget.habilitado ? () => _elegir(math.min(5, widget.valor + 1)) : null,
      onDecrease: widget.habilitado ? () => _elegir(math.max(1, widget.valor - 1)) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => _elegirEn(d.localPosition.dx),
        onHorizontalDragStart: (d) => _elegirEn(d.localPosition.dx),
        onHorizontalDragUpdate: (d) => _elegirEn(d.localPosition.dx),
        child: SizedBox(
          width: _anchoCelda * 5,
          height: widget.tamano + 12,
          child: AnimatedBuilder(
            animation: _rebote,
            builder: (context, _) => Row(children: [
              for (var i = 1; i <= 5; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: _separacion / 2),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(end: i <= widget.valor ? 1.0 : 0.0),
                    duration: animar ? Duration(milliseconds: 160 + 40 * i) : Duration.zero,
                    curve: Curves.easeOutCubic,
                    builder: (context, relleno, _) {
                      // La estrella recién elegida rebota un poco más.
                      final t = _rebote.value;
                      final extra = (animar && i == widget.valor) ? math.sin(t * math.pi) * 0.28 : 0.0;
                      return Transform.scale(
                        scale: 0.86 + 0.14 * relleno + extra,
                        child: Transform.rotate(
                          angle: (animar && i == widget.valor) ? math.sin(t * math.pi * 2) * 0.12 : 0,
                          child: CustomPaint(
                            size: Size.square(widget.tamano),
                            painter: PintorEstrella(relleno: relleno, color: color, vacio: vacio),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Estrellas solo para mostrar. Acepta decimales (por ejemplo 4.3) y rellena
/// la última estrella de forma parcial.
class EstrellasFijas extends StatelessWidget {
  /// Crea una instancia de [EstrellasFijas].
  const EstrellasFijas(this.valor, {super.key, this.tamano = 20});
  /// Valor que se guarda en la base de datos.
  final double valor;
  /// Tamaño.
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final color = context.colores.estrella;
    final vacio = context.colores.neutro.withValues(alpha: 0.3);
    return Semantics(
      label: '${valor.toStringAsFixed(valor % 1 == 0 ? 0 : 1)} de 5 estrellas',
      child: ExcludeSemantics(
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: EdgeInsets.only(right: tamano * 0.08),
              child: CustomPaint(
                size: Size.square(tamano),
                painter: PintorEstrella(relleno: (valor - i).clamp(0.0, 1.0), color: color, vacio: vacio),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Dibuja una estrella redondeada. [relleno] va de 0 (vacía) a 1 (llena) y
/// se rellena de izquierda a derecha.
class PintorEstrella extends CustomPainter {
  /// Crea una instancia de [PintorEstrella].
  const PintorEstrella({required this.relleno, required this.color, required this.vacio});
  /// Relleno.
  final double relleno;
  /// Color.
  final Color color;
  /// Vacío.
  final Color vacio;

  static Path _ruta(Size s) {
    final c = Offset(s.width / 2, s.height / 2 + s.height * 0.04);
    final rExt = s.width * 0.48;
    final rInt = rExt * 0.48;
    final puntos = <Offset>[];
    for (var k = 0; k < 10; k++) {
      final r = k.isEven ? rExt : rInt;
      final a = -math.pi / 2 + k * math.pi / 5;
      puntos.add(c + Offset(math.cos(a) * r, math.sin(a) * r));
    }
    // Esquinas suavizadas con curvas entre los puntos medios.
    final p = Path();
    Offset medio(Offset a, Offset b) => Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
    p.moveTo(medio(puntos.last, puntos.first).dx, medio(puntos.last, puntos.first).dy);
    for (var k = 0; k < 10; k++) {
      final actual = puntos[k];
      final sig = medio(actual, puntos[(k + 1) % 10]);
      final suave = k.isEven ? 0.82 : 0.6;
      final ctrl = Offset.lerp(medio(puntos[(k + 9) % 10], actual), actual, suave)!;
      p.quadraticBezierTo(ctrl.dx, ctrl.dy, sig.dx, sig.dy);
    }
    return p..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final ruta = _ruta(size);
    canvas.drawPath(ruta, Paint()..color = vacio);
    if (relleno > 0) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(0, 0, size.width * relleno, size.height));
      final rect = Offset.zero & size;
      canvas.drawPath(
        ruta,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color.lerp(color, Colors.white, 0.25)!, color],
          ).createShader(rect),
      );
      // Brillo pequeño en la punta superior.
      canvas.drawCircle(
        Offset(size.width * 0.44, size.height * 0.3),
        size.width * 0.05,
        Paint()..color = Colors.white.withValues(alpha: 0.55),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(PintorEstrella old) => old.relleno != relleno || old.color != color || old.vacio != vacio;
}
