import 'package:flutter/material.dart';

import '../../core/formato.dart';
import '../../core/tema/tema.dart';
import '../../dominio/entidades/pedido.dart';
import '../../dominio/reglas/estados_pedido.dart';
import 'componentes.dart';
import '../../core/tema/iconos.dart';

/// Línea de progreso animada del pedido (Centro inteligente de pedidos).
/// Las etapas y su orden salen de las transiciones válidas del sistema;
/// las fechas, del historial real de cambios.
class LineaProgresoPedido extends StatelessWidget {
  /// Crea una instancia de [LineaProgresoPedido].
  const LineaProgresoPedido({super.key, required this.pedido, required this.historial});

  /// Pedido.
  final Pedido pedido;
  /// Historial.
  final List<CambioHistorial> historial;

  DateTime? _fechaEtapa(EstadoPedido e) {
    DateTime? ultima;
    for (final c in historial) {
      if (c.estadoNuevo == e) ultima = c.fecha;
    }
    return ultima;
  }

  @override
  Widget build(BuildContext context) {
    final etapas = pedido.etapas;
    final actual = etapas.indexOf(pedido.estado);
    final cancelado = pedido.estado == EstadoPedido.cancelado;
    final borrador = pedido.estado == EstadoPedido.borrador;
    final ultimo = historial.isEmpty ? null : historial.last;
    final siguiente = (actual >= 0 && actual + 1 < etapas.length) ? etapas[actual + 1] : null;

    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Ic.timeline, color: context.esquema.primary),
          const SizedBox(width: 8),
          Expanded(child: Text('Seguimiento', style: context.textos.titleMedium)),
          ChipEstado(pedido.estado),
        ]),
        const SizedBox(height: 6),
        if (ultimo != null)
          Text('Último movimiento: ${Formato.fechaHora(ultimo.fecha)}',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
        if (cancelado) ...[
          const SizedBox(height: 12),
          _Aviso(
            icono: Ic.cancel,
            color: context.colores.peligro,
            fondo: context.colores.peligroSuave,
            texto: 'Pedido cancelado${pedido.motivoCancelacion == null ? '' : ': ${pedido.motivoCancelacion}'}',
          ),
        ] else if (borrador) ...[
          const SizedBox(height: 12),
          _Aviso(
            icono: Ic.editNote,
            color: context.colores.neutro,
            fondo: context.colores.neutroSuave,
            texto: 'Este pedido es un borrador. Envíalo para que lo revisemos.',
          ),
        ] else ...[
          const SizedBox(height: 16),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: (actual + 1).toDouble()),
            duration: Duration(milliseconds: 500 + 120 * (actual + 1)),
            curve: Curves.easeOutCubic,
            builder: (context, progreso, _) => Column(
              children: [
                for (var i = 0; i < etapas.length; i++)
                  _FilaEtapa(
                    etapa: etapas[i],
                    completada: progreso >= i + 1,
                    esActual: i == actual,
                    esUltima: i == etapas.length - 1,
                    llenadoLinea: (progreso - (i + 1)).clamp(0.0, 1.0),
                    fecha: _fechaEtapa(etapas[i]),
                  ),
              ],
            ),
          ),
          if (siguiente != null) ...[
            const SizedBox(height: 4),
            _Aviso(
              icono: Ic.arrowForward,
              color: context.colores.info,
              fondo: context.colores.infoSuave,
              texto: 'Próxima etapa: ${siguiente.etiqueta}',
            ),
          ],
        ],
      ]),
    );
  }
}

class _FilaEtapa extends StatelessWidget {
  const _FilaEtapa({
    required this.etapa,
    required this.completada,
    required this.esActual,
    required this.esUltima,
    required this.llenadoLinea,
    required this.fecha,
  });

  final EstadoPedido etapa;
  final bool completada;
  final bool esActual;
  final bool esUltima;
  final double llenadoLinea;
  final DateTime? fecha;

  @override
  Widget build(BuildContext context) {
    final activo = context.esquema.primary;
    final inactivo = context.colores.neutroSuave;
    final estilo = estiloEstado(context, etapa);
    final tamano = esActual ? 30.0 : 26.0;
    // Sin IntrinsicHeight: la fila toma la altura del texto y la línea que
    // une con la siguiente etapa se dibuja con un pintor (antes, un
    // FractionallySizedBox con factor 0 dentro de IntrinsicHeight daba NaN y
    // rompía la pantalla).
    return Stack(children: [
      Padding(
        padding: const EdgeInsets.only(left: 46, top: 3, bottom: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              etapa.etiqueta,
              style: context.textos.bodyLarge?.copyWith(
                fontWeight: esActual ? FontWeight.w800 : FontWeight.w600,
                color: completada ? null : context.colores.neutro,
              ),
            ),
            if (fecha != null && completada)
              Text(Formato.fechaHora(fecha), style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          ]),
        ),
      ),
      if (!esUltima)
        Positioned(
          left: 15.5,
          width: 3,
          top: 34,
          bottom: 2,
          child: CustomPaint(painter: _PintorConector(llenadoLinea.clamp(0.0, 1.0), activo, inactivo)),
        ),
      Positioned(
        left: 2,
        top: 0,
        width: 30,
        height: 30,
        child: Center(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: tamano,
            height: tamano,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: completada ? activo : inactivo,
              boxShadow: esActual
                  ? [BoxShadow(color: activo.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: 1)]
                  : null,
            ),
            child: Icon(
              completada ? (esActual ? estilo.icono : Ic.check) : estilo.icono,
              size: 15,
              color: completada ? context.esquema.onPrimary : context.colores.neutro,
            ),
          ),
        ),
      ),
    ]);
  }
}

/// Línea vertical entre etapas, rellena según el avance (0 a 1).
class _PintorConector extends CustomPainter {
  _PintorConector(this.llenado, this.activo, this.inactivo);
  final double llenado;
  final Color activo;
  final Color inactivo;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.height <= 0) return;
    final radio = Radius.circular(size.width / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, radio), Paint()..color = inactivo);
    if (llenado > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width, size.height * llenado), radio),
        Paint()..color = activo,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PintorConector o) =>
      o.llenado != llenado || o.activo != activo || o.inactivo != inactivo;
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icono, required this.color, required this.fondo, required this.texto});
  final IconData icono;
  final Color color;
  final Color fondo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(icono, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(texto, style: TextStyle(color: color, fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// Barra de progreso compacta para tarjetas de lista.
class MiniProgreso extends StatelessWidget {
  /// Crea una instancia de [MiniProgreso].
  const MiniProgreso(this.estado, {super.key, this.aDomicilio = false});
  /// Estado.
  final EstadoPedido estado;
  /// Indica si está a domicilio.
  final bool aDomicilio;

  @override
  Widget build(BuildContext context) {
    final etapas = EstadoPedido.etapasPara(aDomicilio: aDomicilio);
    final i = etapas.indexOf(estado);
    if (i < 0) return const SizedBox.shrink();
    final total = etapas.length;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: (i + 1) / total),
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeOutCubic,
        builder: (_, v, __) => LinearProgressIndicator(
          value: v,
          minHeight: 6,
          backgroundColor: context.colores.neutroSuave,
          color: estado == EstadoPedido.entregado ? context.colores.exito : context.esquema.primary,
        ),
      ),
    );
  }
}

/// Aviso común usado en varias pantallas.
class AvisoCaja extends _Aviso {
  /// Crea una instancia de [AvisoCaja].
  const AvisoCaja({required super.icono, required super.color, required super.fondo, required super.texto});
}
