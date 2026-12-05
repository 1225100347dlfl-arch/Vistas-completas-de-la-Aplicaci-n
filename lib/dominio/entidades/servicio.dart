import '../../core/formato.dart';

/// Servicio del catálogo (por ejemplo, lavado y planchado) con precio de referencia y tiempo de producción.
class Servicio {
  const Servicio({
    required this.id,
    required this.nombre,
    required this.descripcion,
    required this.unidad,
    this.precioReferencia,
    this.horasBase,
    this.horasPorUnidad,
    this.activo = true,
    this.fechaCreacion,
    this.fechaActualizacion,
  });

  final String id;
  final String nombre;
  final String descripcion;

  /// kg, pieza, par, carga...
  final String unidad;

  /// Precio orientativo para el personal al cotizar (no es un precio final).
  final double? precioReferencia;

  /// Datos del estimador de entrega. Si faltan, la fecha queda "pendiente".
  final double? horasBase;
  final double? horasPorUnidad;
  final bool activo;
  final DateTime? fechaCreacion;
  final DateTime? fechaActualizacion;

  bool get tieneTiempoProduccion => horasBase != null && horasPorUnidad != null;

  factory Servicio.desdeMapa(Map<String, dynamic> m) => Servicio(
        id: Json.texto(m['id']),
        nombre: Json.texto(m['nombre']),
        descripcion: Json.texto(m['descripcion']),
        unidad: Json.texto(m['unidad'], 'pieza'),
        precioReferencia: Json.dblN(m['precio_referencia']),
        horasBase: Json.dblN(m['horas_base']),
        horasPorUnidad: Json.dblN(m['horas_por_unidad']),
        activo: m['estado_activo'] != false,
        fechaCreacion: Json.fecha(m['fecha_creacion']),
        fechaActualizacion: Json.fecha(m['fecha_actualizacion']),
      );

  Map<String, dynamic> aMapa() => {
        'nombre': nombre.trim(),
        'descripcion': descripcion.trim(),
        'unidad': unidad.trim(),
        'precio_referencia': precioReferencia,
        'horas_base': horasBase,
        'horas_por_unidad': horasPorUnidad,
        'estado_activo': activo,
      };
}
