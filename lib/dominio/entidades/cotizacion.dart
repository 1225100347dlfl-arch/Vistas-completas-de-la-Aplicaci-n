import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Cotización de un pedido: versión, líneas por servicio, total y estado (pendiente, aceptada o rechazada).
class Cotizacion {
  const Cotizacion({
    required this.id,
    required this.pedidoId,
    required this.version,
    required this.precioEstimado,
    required this.estado,
    required this.fechaCreacion,
    this.numeroPedido,
    this.observaciones,
    this.fechaRespuesta,
    this.responsableNombre,
    this.comentarioRespuesta,
    this.lineas = const [],
  });

  final String id;
  final String pedidoId;
  final int? numeroPedido;
  final int version;
  final double precioEstimado;
  final String? observaciones;
  final EstadoCotizacion estado;
  final DateTime fechaCreacion;
  final DateTime? fechaRespuesta;
  final String? responsableNombre;
  final String? comentarioRespuesta;
  final List<LineaCotizacion> lineas;

  /// "C-1024-v2"
  String get folio => 'C-${numeroPedido ?? '?'}-v$version';

  factory Cotizacion.desdeMapa(Map<String, dynamic> m) {
    final pedido = Json.mapa(m['pedido']);
    final resp = Json.mapa(m['responsable']);
    return Cotizacion(
      id: Json.texto(m['id']),
      pedidoId: Json.texto(m['pedido_id']),
      numeroPedido: pedido == null ? null : Json.entero(pedido['numero_pedido']),
      version: Json.entero(m['version'], 1),
      precioEstimado: Json.dbl(m['precio_estimado']),
      observaciones: Json.textoN(m['observaciones']),
      estado: EstadoCotizacion.desde(m['estado'] as String?),
      fechaCreacion: Json.fecha(m['fecha_creacion']) ?? DateTime.now(),
      fechaRespuesta: Json.fecha(m['fecha_respuesta']),
      responsableNombre: resp == null ? null : '${Json.texto(resp['nombre'])} ${Json.texto(resp['apellidos'])}'.trim(),
      comentarioRespuesta: Json.textoN(m['comentario_respuesta']),
      lineas: Json.lista(m['lineas']).map(LineaCotizacion.desdeMapa).toList(),
    );
  }
}

/// Renglón de una cotización: servicio, cantidad, precio unitario e importe.
class LineaCotizacion {
  const LineaCotizacion({required this.detalleId, required this.precioUnitario, required this.subtotal});

  final String detalleId;
  final double precioUnitario;
  final double subtotal;

  factory LineaCotizacion.desdeMapa(Map<String, dynamic> m) => LineaCotizacion(
        detalleId: Json.texto(m['detalle_pedido_id']),
        precioUnitario: Json.dbl(m['precio_unitario']),
        subtotal: Json.dbl(m['subtotal']),
      );
}
