import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Cotización de un pedido: versión, líneas por servicio, total y estado (pendiente, aceptada o rechazada).
class Cotizacion {
  /// Crea una instancia de [Cotizacion].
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

  /// Identificador.
  final String id;
  /// Identificador de pedido.
  final String pedidoId;
  /// Número de pedido.
  final int? numeroPedido;
  /// Versión.
  final int version;
  /// Precio estimado.
  final double precioEstimado;
  /// Observaciones.
  final String? observaciones;
  /// Estado.
  final EstadoCotizacion estado;
  /// Fecha de creación.
  final DateTime fechaCreacion;
  /// Fecha de respuesta.
  final DateTime? fechaRespuesta;
  /// Responsable nombre.
  final String? responsableNombre;
  /// Comentario respuesta.
  final String? comentarioRespuesta;
  /// Líneas.
  final List<LineaCotizacion> lineas;

  /// "C-1024-v2"
  String get folio => 'C-${numeroPedido ?? '?'}-v$version';

  /// Crea una instancia de [Cotizacion] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [LineaCotizacion].
  const LineaCotizacion({required this.detalleId, required this.precioUnitario, required this.subtotal});

  /// Identificador de detalle.
  final String detalleId;
  /// Precio unitario.
  final double precioUnitario;
  /// Subtotal.
  final double subtotal;

  /// Crea una instancia de [LineaCotizacion] a partir de un mapa (fila de Supabase).
  factory LineaCotizacion.desdeMapa(Map<String, dynamic> m) => LineaCotizacion(
        detalleId: Json.texto(m['detalle_pedido_id']),
        precioUnitario: Json.dbl(m['precio_unitario']),
        subtotal: Json.dbl(m['subtotal']),
      );
}
