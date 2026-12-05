import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';
import 'pago.dart';

/// Pedido de lavandería: cliente, servicios, estado, fechas, precios estimado y final, repartidor y pagos.
class Pedido {
  const Pedido({
    required this.id,
    required this.numero,
    required this.clienteId,
    required this.estado,
    required this.prioridad,
    required this.fechaCreacion,
    this.clienteNombre,
    this.clienteTelefono,
    this.empleadoId,
    this.empleadoNombre,
    this.direccionId,
    this.direccionEntrega,
    this.requiereEntrega = false,
    this.pedidoOrigenId,
    this.fechaEnvio,
    this.fechaEntregaDeseada,
    this.fechaEntregaConfirmada,
    this.comentarios,
    this.motivoCancelacion,
    this.subtotal = 0,
    this.total = 0,
    this.fechaActualizacion,
    this.detalles = const [],
    this.metodoPago = 'efectivo',
    this.pagos = const [],
    this.repartidorId,
    this.repartidorNombre,
    this.fechaRecoleccion,
    this.notasRepartidor,
    this.precioEstimado,
    this.latitudEntrega,
    this.longitudEntrega,
  });

  final String id;
  final int numero;
  final String clienteId;
  final String? clienteNombre;
  final String? clienteTelefono;
  final String? empleadoId;
  final String? empleadoNombre;
  final String? direccionId;
  final String? direccionEntrega;
  final bool requiereEntrega;
  final String? pedidoOrigenId;
  final DateTime fechaCreacion;
  final DateTime? fechaEnvio;
  final DateTime? fechaEntregaDeseada;
  final DateTime? fechaEntregaConfirmada;
  final EstadoPedido estado;
  final Prioridad prioridad;
  final String? comentarios;
  final String? motivoCancelacion;
  final double subtotal;

  /// Total aprobado: suma de los subtotales con precios de la cotización aceptada.
  /// Es 0 mientras no haya cotización aceptada.
  final double total;
  final DateTime? fechaActualizacion;
  final List<DetallePedido> detalles;

  /// Clave del método de pago elegido (tabla metodos_pago).
  final String metodoPago;

  /// Pagos registrados (confirmados, por verificar o rechazados).
  final List<Pago> pagos;

  /// Repartidor asignado (opcional; solo pedidos a domicilio).
  final String? repartidorId;
  final String? repartidorNombre;

  /// Fecha y hora de recolección en un solo dato.
  final DateTime? fechaRecoleccion;
  final String? notasRepartidor;

  /// Copia del precio de referencia al solicitar. El precio final es [total].
  final double? precioEstimado;

  /// Coordenadas copiadas de la dirección al enviar.
  final double? latitudEntrega;
  final double? longitudEntrega;

  bool get tieneUbicacionEntrega => latitudEntrega != null && longitudEntrega != null;

  double get totalPagado => EstadoCobro.totalConfirmado(pagos);
  double get saldo => (total - totalPagado).clamp(0, double.infinity).toDouble();
  EstadoCobro get estadoCobro => EstadoCobro.calcular(total: tieneTotalAprobado ? total : 0, pagos: pagos);
  bool get tienePagoEnCurso => pagos.any((p) => p.estado == EstadoPago.pendiente || p.estado == EstadoPago.confirmado);

  bool get tieneTotalAprobado => total > 0 && _conTotalAprobado.contains(estado);

  static const _conTotalAprobado = {
    EstadoPedido.confirmado,
    EstadoPedido.enRecoleccion,
    EstadoPedido.enProduccion,
    EstadoPedido.listo,
    EstadoPedido.enCamino,
    EstadoPedido.entregado,
  };

  /// Etapas que se muestran en la línea de progreso de este pedido.
  List<EstadoPedido> get etapas => EstadoPedido.etapasPara(
        aDomicilio: requiereEntrega,
        cotizadoAntesDeRecoger: estado == EstadoPedido.enRecoleccion && total > 0,
      );

  /// Fecha que se le muestra a la persona: la confirmada, o la deseada.
  DateTime? get fechaEntrega => fechaEntregaConfirmada ?? fechaEntregaDeseada;

  String get resumenServicios {
    if (detalles.isEmpty) return 'Sin servicios';
    final nombres = detalles.map((d) => d.servicioNombre).toSet().toList();
    if (nombres.length <= 2) return nombres.join(' · ');
    return '${nombres.take(2).join(' · ')} y ${nombres.length - 2} más';
  }

  factory Pedido.desdeMapa(Map<String, dynamic> m) {
    final cliente = Json.mapa(m['cliente']);
    final empleado = Json.mapa(m['empleado']);
    final repartidor = Json.mapa(m['repartidor']);
    return Pedido(
      id: Json.texto(m['id']),
      numero: Json.entero(m['numero_pedido']),
      clienteId: Json.texto(m['cliente_id']),
      clienteNombre: cliente == null ? null : '${Json.texto(cliente['nombre'])} ${Json.texto(cliente['apellidos'])}'.trim(),
      clienteTelefono: cliente == null ? null : Json.textoN(cliente['telefono']),
      empleadoId: Json.textoN(m['empleado_asignado_id']),
      empleadoNombre: empleado == null ? null : '${Json.texto(empleado['nombre'])} ${Json.texto(empleado['apellidos'])}'.trim(),
      direccionId: Json.textoN(m['direccion_id']),
      direccionEntrega: Json.textoN(m['direccion_entrega']),
      requiereEntrega: m['requiere_entrega'] == true,
      pedidoOrigenId: Json.textoN(m['pedido_origen_id']),
      fechaCreacion: Json.fecha(m['fecha_creacion']) ?? DateTime.now(),
      fechaEnvio: Json.fecha(m['fecha_envio']),
      fechaEntregaDeseada: Json.fecha(m['fecha_entrega_deseada']),
      fechaEntregaConfirmada: Json.fecha(m['fecha_entrega_confirmada']),
      estado: EstadoPedido.desde(m['estado'] as String?),
      prioridad: Prioridad.desde(m['prioridad'] as String?),
      comentarios: Json.textoN(m['comentarios']),
      motivoCancelacion: Json.textoN(m['motivo_cancelacion']),
      subtotal: Json.dbl(m['subtotal']),
      total: Json.dbl(m['total']),
      fechaActualizacion: Json.fecha(m['fecha_actualizacion']),
      detalles: Json.lista(m['detalles']).map(DetallePedido.desdeMapa).toList(),
      metodoPago: Json.texto(m['metodo_pago'], 'efectivo'),
      pagos: Json.lista(m['pagos']).map(Pago.desdeMapa).toList()..sort((a, b) => a.fechaCreacion.compareTo(b.fechaCreacion)),
      repartidorId: Json.textoN(m['repartidor_id']),
      repartidorNombre:
          repartidor == null ? null : '${Json.texto(repartidor['nombre'])} ${Json.texto(repartidor['apellidos'])}'.trim(),
      fechaRecoleccion: Json.fecha(m['fecha_recoleccion']),
      notasRepartidor: Json.textoN(m['notas_repartidor']),
      precioEstimado: Json.dblN(m['precio_estimado']),
      latitudEntrega: Json.dblN(m['latitud_entrega']),
      longitudEntrega: Json.dblN(m['longitud_entrega']),
    );
  }
}

/// Renglón de un pedido: servicio, cantidad, tamaño, material, acabado y especificaciones.
class DetallePedido {
  const DetallePedido({
    required this.id,
    required this.servicioId,
    required this.servicioNombre,
    required this.unidad,
    required this.cantidad,
    this.tamano,
    this.material,
    this.acabado,
    this.especificaciones,
    this.precioUnitarioAprobado,
    this.subtotal = 0,
    this.servicioActivo = true,
  });

  final String id;
  final String servicioId;
  final String servicioNombre;
  final String unidad;
  final double cantidad;
  final String? tamano;
  final String? material;
  final String? acabado;
  final String? especificaciones;
  final double? precioUnitarioAprobado;
  final double subtotal;
  final bool servicioActivo;

  String get descripcionCorta {
    final partes = [tamano, material, acabado].whereType<String>().where((s) => s.isNotEmpty).toList();
    return partes.join(' · ');
  }

  factory DetallePedido.desdeMapa(Map<String, dynamic> m) {
    final s = Json.mapa(m['servicio']);
    return DetallePedido(
      id: Json.texto(m['id']),
      servicioId: Json.texto(m['servicio_id']),
      servicioNombre: s == null ? 'Servicio' : Json.texto(s['nombre']),
      unidad: s == null ? '' : Json.texto(s['unidad']),
      servicioActivo: s == null || s['estado_activo'] != false,
      cantidad: Json.dbl(m['cantidad']),
      tamano: Json.textoN(m['tamano']),
      material: Json.textoN(m['material']),
      acabado: Json.textoN(m['acabado']),
      especificaciones: Json.textoN(m['especificaciones']),
      precioUnitarioAprobado: Json.dblN(m['precio_unitario_aprobado']),
      subtotal: Json.dbl(m['subtotal']),
    );
  }
}

/// Archivo adjunto a un pedido (foto o documento) guardado en Storage privado.
class ArchivoPedido {
  const ArchivoPedido({
    required this.id,
    required this.pedidoId,
    required this.nombreOriginal,
    required this.rutaStorage,
    required this.tipoArchivo,
    required this.tamanoBytes,
    required this.fechaCarga,
    required this.usuarioCargador,
  });

  final String id;
  final String pedidoId;
  final String nombreOriginal;
  final String rutaStorage;
  final String tipoArchivo;
  final int tamanoBytes;
  final DateTime fechaCarga;
  final String usuarioCargador;

  bool get esImagen => tipoArchivo.startsWith('image/');

  factory ArchivoPedido.desdeMapa(Map<String, dynamic> m) => ArchivoPedido(
        id: Json.texto(m['id']),
        pedidoId: Json.texto(m['pedido_id']),
        nombreOriginal: Json.texto(m['nombre_original']),
        rutaStorage: Json.texto(m['ruta_storage']),
        tipoArchivo: Json.texto(m['tipo_archivo']),
        tamanoBytes: Json.entero(m['tamano_bytes']),
        fechaCarga: Json.fecha(m['fecha_carga']) ?? DateTime.now(),
        usuarioCargador: Json.texto(m['usuario_cargador']),
      );
}

/// Cambio registrado en el historial de un pedido: quién lo hizo, cuándo y de qué estado a cuál.
class CambioHistorial {
  const CambioHistorial({
    required this.id,
    required this.estadoNuevo,
    required this.fecha,
    this.estadoAnterior,
    this.comentario,
    this.usuarioNombre,
  });

  final int id;
  final EstadoPedido? estadoAnterior;
  final EstadoPedido estadoNuevo;
  final String? comentario;
  final DateTime fecha;
  final String? usuarioNombre;

  factory CambioHistorial.desdeMapa(Map<String, dynamic> m) {
    final u = Json.mapa(m['usuario']);
    return CambioHistorial(
      id: Json.entero(m['id']),
      estadoAnterior: m['estado_anterior'] == null ? null : EstadoPedido.desde(m['estado_anterior'] as String),
      estadoNuevo: EstadoPedido.desde(m['estado_nuevo'] as String?),
      comentario: Json.textoN(m['comentario']),
      fecha: Json.fecha(m['fecha_cambio']) ?? DateTime.now(),
      usuarioNombre: u == null ? null : '${Json.texto(u['nombre'])} ${Json.texto(u['apellidos'])}'.trim(),
    );
  }
}

/// Comentario interno o del cliente dentro de un pedido.
class ComentarioPedido {
  const ComentarioPedido({
    required this.id,
    required this.usuarioId,
    required this.mensaje,
    required this.importante,
    required this.fecha,
    this.usuarioNombre,
  });

  final String id;
  final String usuarioId;
  final String? usuarioNombre;
  final String mensaje;
  final bool importante;
  final DateTime fecha;

  factory ComentarioPedido.desdeMapa(Map<String, dynamic> m) {
    final u = Json.mapa(m['usuario']);
    return ComentarioPedido(
      id: Json.texto(m['id']),
      usuarioId: Json.texto(m['usuario_id']),
      usuarioNombre: u == null ? null : '${Json.texto(u['nombre'])} ${Json.texto(u['apellidos'])}'.trim(),
      mensaje: Json.texto(m['mensaje']),
      importante: m['importante'] == true,
      fecha: Json.fecha(m['fecha_creacion']) ?? DateTime.now(),
    );
  }
}

/// Calificación de un pedido entregado: estrellas de 1 a 5 y comentario opcional.
class Calificacion {
  const Calificacion({required this.estrellas, required this.fecha, this.comentario});

  final int estrellas;
  final String? comentario;
  final DateTime fecha;

  factory Calificacion.desdeMapa(Map<String, dynamic> m) => Calificacion(
        estrellas: Json.entero(m['estrellas']),
        comentario: Json.textoN(m['comentario']),
        fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
      );
}

/// Calificación con su pedido, para la lista de administración.
class CalificacionListada {
  const CalificacionListada({
    required this.pedidoId,
    required this.numero,
    required this.calificacion,
    this.clienteNombre,
  });

  final String pedidoId;
  final int numero;
  final String? clienteNombre;
  final Calificacion calificacion;

  factory CalificacionListada.desdeMapa(Map<String, dynamic> m) {
    final pedido = Json.mapa(m['pedido']);
    final cliente = Json.mapa(pedido?['cliente']);
    return CalificacionListada(
      pedidoId: Json.texto(m['pedido_id']),
      numero: Json.entero(pedido?['numero_pedido']),
      clienteNombre: cliente == null ? null : '${Json.texto(cliente['nombre'])} ${Json.texto(cliente['apellidos'])}'.trim(),
      calificacion: Calificacion.desdeMapa(m),
    );
  }
}
