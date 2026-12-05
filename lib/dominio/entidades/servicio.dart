import '../../core/formato.dart';

/// Servicio del catálogo (por ejemplo, lavado y planchado) con precio de referencia y tiempo de producción.
class Servicio {
  /// Crea una instancia de [Servicio].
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

  /// Identificador.
  final String id;
  /// Nombre.
  final String nombre;
  /// Descripción.
  final String descripcion;

  /// kg, pieza, par, carga...
  final String unidad;

  /// Precio orientativo para el personal al cotizar (no es un precio final).
  final double? precioReferencia;

  /// Datos del estimador de entrega. Si faltan, la fecha queda "pendiente".
  final double? horasBase;
  /// Horas por unidad.
  final double? horasPorUnidad;
  /// Indica si está activo.
  final bool activo;
  /// Fecha de creación.
  final DateTime? fechaCreacion;
  /// Fecha de actualización.
  final DateTime? fechaActualizacion;

  /// Indica si tiene tiempo producción.
  bool get tieneTiempoProduccion => horasBase != null && horasPorUnidad != null;

  /// Crea una instancia de [Servicio] a partir de un mapa (fila de Supabase).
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

  /// Convierte el objeto en un mapa para guardarlo en Supabase.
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
