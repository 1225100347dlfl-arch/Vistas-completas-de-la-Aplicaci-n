import '../../core/formato.dart';
import 'pago.dart';

/// Aviso dentro de la app para una persona usuaria, ligado opcionalmente a un pedido.
class Notificacion {
  /// Crea una instancia de [Notificacion].
  const Notificacion({
    required this.id,
    required this.titulo,
    required this.mensaje,
    required this.tipo,
    required this.leida,
    required this.fecha,
    this.pedidoId,
    this.cotizacionId,
  });

  /// Identificador.
  final String id;
  /// Identificador de pedido.
  final String? pedidoId;
  /// Identificador de cotización.
  final String? cotizacionId;
  /// Título.
  final String titulo;
  /// Mensaje.
  final String mensaje;
  /// Tipo.
  final String tipo;
  /// Indica si está leida.
  final bool leida;
  /// Fecha.
  final DateTime fecha;

  /// Pantalla que abre al tocarla.
  /// Los avisos de ruta abren el seguimiento con el mapa; los demás, el pedido.
  String get ruta => pedidoId == null
      ? '/notificaciones'
      : (tipo == 'pedido_ruta' ? '/seguimiento/$pedidoId' : '/pedidos/$pedidoId');

  /// Nombre legible del tipo de actividad.
  String get etiquetaTipo => switch (tipo) {
        'pedido_nuevo' => 'Nuevo pedido',
        'pedido_revision' => 'En revisión',
        'pedido_confirmado' => 'Confirmado',
        'pedido_produccion' => 'Producción',
        'pedido_listo' => 'Listo',
        'pedido_entregado' => 'Entregado',
        'pedido_cancelado' => 'Cancelado',
        'pedido_asignado' => 'Asignado',
        'pedido_ruta' => 'En ruta',
        'solicitud_rol' => 'Solicitud de rol',
        'cotizacion_nueva' => 'Cotización',
        'cotizacion_aceptada' => 'Cotización aceptada',
        'cotizacion_rechazada' => 'Cotización rechazada',
        'cambio_fecha' => 'Fecha de entrega',
        'pago_pendiente' => 'Pago por verificar',
        'pago_confirmado' => 'Pago confirmado',
        'pago_rechazado' => 'Pago rechazado',
        'recordatorio' => 'Recordatorio',
        'mensaje' => 'Mensaje',
        _ => 'Aviso',
      };

  /// Crea una instancia de [Notificacion] a partir de un mapa (fila de Supabase).
  factory Notificacion.desdeMapa(Map<String, dynamic> m) => Notificacion(
        id: Json.texto(m['id']),
        pedidoId: Json.textoN(m['pedido_id']),
        cotizacionId: Json.textoN(m['cotizacion_id']),
        titulo: Json.texto(m['titulo']),
        mensaje: Json.texto(m['mensaje']),
        tipo: Json.texto(m['tipo']),
        leida: m['leida'] == true,
        fecha: Json.fecha(m['fecha_creacion']) ?? DateTime.now(),
      );
}

/// Evento del centro de actividad (pedido creado, pago confirmado, cambio de estado…).
class Actividad {
  /// Crea una instancia de [Actividad].
  const Actividad({
    required this.id,
    required this.tipo,
    required this.descripcion,
    required this.fecha,
    this.pedidoId,
    this.actorNombre,
  });

  /// Identificador.
  final int id;
  /// Tipo.
  final String tipo;
  /// Descripción.
  final String descripcion;
  /// Identificador de pedido.
  final String? pedidoId;
  /// Nombre de actor.
  final String? actorNombre;
  /// Fecha.
  final DateTime fecha;

  /// Crea una instancia de [Actividad] a partir de un mapa (fila de Supabase).
  factory Actividad.desdeMapa(Map<String, dynamic> m) {
    final a = Json.mapa(m['actor']);
    return Actividad(
      id: Json.entero(m['id']),
      tipo: Json.texto(m['tipo']),
      descripcion: Json.texto(m['descripcion']),
      pedidoId: Json.textoN(m['pedido_id']),
      actorNombre: a == null ? null : '${Json.texto(a['nombre'])} ${Json.texto(a['apellidos'])}'.trim(),
      fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
    );
  }
}

/// Resultado del estimador de entrega (public.estimar_entrega).
class EstimacionEntrega {
  /// Crea una instancia de [EstimacionEntrega].
  const EstimacionEntrega({
    required this.estimada,
    this.fecha,
    this.horasTrabajo,
    this.horasEnCola,
    this.capacidadDiaria,
    this.faltan = const [],
  });

  /// Indica si está estimada.
  final bool estimada;
  /// Fecha.
  final DateTime? fecha;
  /// Horas de trabajo.
  final double? horasTrabajo;
  /// Horas en cola.
  final double? horasEnCola;
  /// Capacidad diaria.
  final double? capacidadDiaria;

  /// Datos que faltan para poder estimar (se muestran a la persona).
  final List<String> faltan;

  /// Crea una instancia de [EstimacionEntrega] a partir de un mapa (fila de Supabase).
  factory EstimacionEntrega.desdeMapa(Map<String, dynamic> m) => EstimacionEntrega(
        estimada: m['estado'] == 'estimada' && m['fecha'] != null,
        fecha: Json.fecha(m['fecha']),
        horasTrabajo: Json.dblN(m['horas_trabajo']),
        horasEnCola: Json.dblN(m['horas_en_cola']),
        capacidadDiaria: Json.dblN(m['capacidad_diaria']),
        faltan: (m['faltan'] is List) ? (m['faltan'] as List).map((e) => e.toString()).toList() : const [],
      );

  /// Estimación vacía mientras se calcula.
  static const pendiente = EstimacionEntrega(estimada: false);
}

/// Contadores del dashboard (public.resumen_dashboard). Se guarda el mapa
/// completo porque cada rol recibe claves distintas.
class ResumenDashboard {
  /// Crea una instancia de [ResumenDashboard].
  const ResumenDashboard(this.datos);
  /// Datos.
  final Map<String, dynamic> datos;

  /// Valor entero de la [clave].
  int entero(String clave) => Json.entero(datos[clave]);
  /// Valor numérico de la [clave], o `null`.
  double? numero(String clave) => Json.dblN(datos[clave]);
  /// Fecha de la [clave], o `null`.
  DateTime? fecha(String clave) => Json.fecha(datos[clave]);
}

/// Ajustes generales del negocio: capacidad diaria, tamaño máximo de archivos, datos bancarios.
class ConfiguracionSistema {
  /// Crea una instancia de [ConfiguracionSistema].
  const ConfiguracionSistema({
    this.horasPorDia,
    this.diasLaborales = const [],
    this.tamanoMaxMb = 10,
    this.tiposPermitidos = const {},
    this.datosTransferencia = const DatosTransferencia(),
  });

  /// Horas por día.
  final double? horasPorDia;
  /// Días de laborales.
  final List<int> diasLaborales;
  /// Tamaño máximo mb.
  final double tamanoMaxMb;

  /// extensión → MIME
  final Map<String, String> tiposPermitidos;

  /// Cuenta para pagos por transferencia SPEI.
  final DatosTransferencia datosTransferencia;

  /// Tipos por defecto.
  static const Map<String, String> tiposPorDefecto = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'pdf': 'application/pdf',
  };

  /// Crea una instancia de [ConfiguracionSistema] a partir de filas.
  factory ConfiguracionSistema.desdeFilas(List<Map<String, dynamic>> filas) {
    double? horas;
    var dias = <int>[];
    var mb = 10.0;
    var tipos = Map<String, String>.from(tiposPorDefecto);
    var banco = const DatosTransferencia();
    for (final f in filas) {
      final v = f['valor'];
      switch (f['clave']) {
        case 'horas_produccion_por_dia':
          horas = Json.dblN(v);
        case 'dias_laborales':
          if (v is List) dias = v.map((e) => Json.entero(e)).toList();
        case 'archivos_tamano_max_mb':
          mb = Json.dbl(v, 10);
        case 'archivos_tipos_permitidos':
          if (v is Map) tipos = v.map((k, e) => MapEntry(k.toString(), e.toString()));
        case 'datos_transferencia':
          banco = DatosTransferencia.desdeMapa(Json.mapa(v));
      }
    }
    return ConfiguracionSistema(
        horasPorDia: horas, diasLaborales: dias, tamanoMaxMb: mb, tiposPermitidos: tipos, datosTransferencia: banco);
  }
}
