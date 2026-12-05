import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Gráfica de línea pequeña (sparkline) que se dibuja de izquierda a derecha,
/// con relleno degradado y un punto en el último valor.
class LineaTendencia extends StatelessWidget {
  /// Crea una instancia de [LineaTendencia].
  const LineaTendencia({super.key, required this.valores, this.color = Colors.white, this.alto = 64});
  /// Valores.
  final List<int> valores;
  /// Color.
  final Color color;
  /// Alto.
  final double alto;

  @override
  Widget build(BuildContext context) {
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: sinMovimiento ? 1 : 0, end: 1),
        duration: const Duration(milliseconds: 1100),
        curve: Curves.easeOutCubic,
        builder: (_, avance, __) => CustomPaint(
          size: Size(double.infinity, alto),
          painter: _PintorLinea(valores, color, avance),
        ),
      ),
    );
  }
}

class _PintorLinea extends CustomPainter {
  _PintorLinea(this.valores, this.color, this.avance);
  final List<int> valores;
  final Color color;
  final double avance;

  @override
  void paint(Canvas canvas, Size size) {
    if (valores.length < 2) return;
    final maximo = math.max(1, valores.reduce(math.max)).toDouble();
    final paso = size.width / (valores.length - 1);
    final puntos = [
      for (var i = 0; i < valores.length; i++)
        Offset(i * paso, size.height - 6 - (valores[i] / maximo) * (size.height - 14)),
    ];

    // Curva suave entre puntos.
    final linea = Path()..moveTo(puntos.first.dx, puntos.first.dy);
    for (var i = 1; i < puntos.length; i++) {
      final a = puntos[i - 1];
      final b = puntos[i];
      final medio = (a.dx + b.dx) / 2;
      linea.cubicTo(medio, a.dy, medio, b.dy, b.dx, b.dy);
    }

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * avance + 4, size.height));
    final relleno = Path.from(linea)
      ..lineTo(puntos.last.dx, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      relleno,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      linea,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
    canvas.restore();

    if (avance > 0.98) {
      canvas.drawCircle(puntos.last, 7, Paint()..color = color.withValues(alpha: 0.3));
      canvas.drawCircle(puntos.last, 4, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _PintorLinea o) => o.avance != avance || o.valores != valores || o.color != color;
}

/// Segmento de una gráfica de dona con valor, etiqueta y color.
class SegmentoDona {
  /// Crea una instancia de [SegmentoDona].
  const SegmentoDona(this.valor, this.color);
  /// Valor que se guarda en la base de datos.
  final double valor;
  /// Color.
  final Color color;
}

/// Gráfica de dona animada con un texto al centro.
class Dona extends StatelessWidget {
  /// Crea una instancia de [Dona].
  const Dona({super.key, required this.segmentos, this.tamano = 132, this.centro});
  /// Segmentos.
  final List<SegmentoDona> segmentos;
  /// Tamaño.
  final double tamano;
  /// Centro.
  final Widget? centro;

  @override
  Widget build(BuildContext context) {
    final sinMovimiento = MediaQuery.disableAnimationsOf(context);
    final fondo = Theme.of(context).dividerColor;
    return SizedBox(
      width: tamano,
      height: tamano,
      child: Stack(alignment: Alignment.center, children: [
        ExcludeSemantics(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: sinMovimiento ? 1 : 0, end: 1),
            duration: const Duration(milliseconds: 1000),
            curve: Curves.easeOutCubic,
            builder: (_, avance, __) =>
                CustomPaint(size: Size.square(tamano), painter: _PintorDona(segmentos, avance, fondo)),
          ),
        ),
        if (centro != null) centro!,
      ]),
    );
  }
}

class _PintorDona extends CustomPainter {
  _PintorDona(this.segmentos, this.avance, this.fondo);
  final List<SegmentoDona> segmentos;
  final double avance;
  final Color fondo;

  @override
  void paint(Canvas canvas, Size size) {
    const grosor = 16.0;
    final rect = (Offset.zero & size).deflate(grosor / 2);
    canvas.drawArc(rect, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = grosor
      ..color = fondo);
    final total = segmentos.fold<double>(0, (a, s) => a + s.valor);
    if (total <= 0) return;
    var inicio = -math.pi / 2;
    const separacion = 0.04;
    for (final s in segmentos) {
      if (s.valor <= 0) continue;
      final barrido = (s.valor / total) * math.pi * 2 * avance;
      canvas.drawArc(
        rect,
        inicio + separacion / 2,
        math.max(0.0, barrido - separacion),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = grosor
          ..strokeCap = StrokeCap.round
          ..color = s.color,
      );
      inicio += barrido;
    }
  }

  @override
  bool shouldRepaint(covariant _PintorDona o) => o.avance != avance || o.segmentos != segmentos;
}
