import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';
import 'pago.dart';

/// Pedido de lavandería: cliente, servicios, estado, fechas, precios estimado y final, repartidor y pagos.
class Pedido {
  /// Crea una instancia de [Pedido].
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

  /// Identificador.
  final String id;
  /// Número.
  final int numero;
  /// Identificador de cliente.
  final String clienteId;
  /// Nombre de cliente.
  final String? clienteNombre;
  /// Teléfono de cliente.
  final String? clienteTelefono;
  /// Identificador de empleado.
  final String? empleadoId;
  /// Empleado nombre.
  final String? empleadoNombre;
  /// Identificador de dirección.
  final String? direccionId;
  /// Dirección de entrega.
  final String? direccionEntrega;
  /// Indica si requiere entrega.
  final bool requiereEntrega;
  /// Identificador de pedido origen.
  final String? pedidoOrigenId;
  /// Fecha de creación.
  final DateTime fechaCreacion;
  /// Fecha de envío.
  final DateTime? fechaEnvio;
  /// Fecha de entrega deseada.
  final DateTime? fechaEntregaDeseada;
  /// Fecha de entrega confirmada.
  final DateTime? fechaEntregaConfirmada;
  /// Estado.
  final EstadoPedido estado;
  /// Prioridad.
  final Prioridad prioridad;
  /// Comentarios.
  final String? comentarios;
  /// Motivo de cancelación.
  final String? motivoCancelacion;
  /// Subtotal.
  final double subtotal;

  /// Total aprobado: suma de los subtotales con precios de la cotización aceptada.
  /// Es 0 mientras no haya cotización aceptada.
  final double total;
  /// Fecha de actualización.
  final DateTime? fechaActualizacion;
  /// Detalles.
  final List<DetallePedido> detalles;

  /// Clave del método de pago elegido (tabla metodos_pago).
  final String metodoPago;

  /// Pagos registrados (confirmados, por verificar o rechazados).
  final List<Pago> pagos;

  /// Repartidor asignado (opcional; solo pedidos a domicilio).
  final String? repartidorId;
  /// Nombre de repartidor.
  final String? repartidorNombre;

  /// Fecha y hora de recolección en un solo dato.
  final DateTime? fechaRecoleccion;
  /// Notas de repartidor.
  final String? notasRepartidor;

  /// Copia del precio de referencia al solicitar. El precio final es [total].
  final double? precioEstimado;

  /// Coordenadas copiadas de la dirección al enviar.
  final double? latitudEntrega;
  /// Longitud entrega.
  final double? longitudEntrega;

  /// Indica si tiene ubicación entrega.
  bool get tieneUbicacionEntrega => latitudEntrega != null && longitudEntrega != null;

  /// Suma de los pagos confirmados del pedido.
  double get totalPagado => EstadoCobro.totalConfirmado(pagos);
  /// Lo que falta por pagar (nunca negativo).
  double get saldo => (total - totalPagado).clamp(0, double.infinity).toDouble();
  /// Estado de cobro del pedido (sin pagar, parcial, pagado…).
  EstadoCobro get estadoCobro => EstadoCobro.calcular(total: tieneTotalAprobado ? total : 0, pagos: pagos);
  /// Indica si tiene pago en curso.
  bool get tienePagoEnCurso => pagos.any((p) => p.estado == EstadoPago.pendiente || p.estado == EstadoPago.confirmado);

  /// Indica si tiene total aprobado.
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

  /// Resumen de servicios.
  String get resumenServicios {
    if (detalles.isEmpty) return 'Sin servicios';
    final nombres = detalles.map((d) => d.servicioNombre).toSet().toList();
    if (nombres.length <= 2) return nombres.join(' · ');
    return '${nombres.take(2).join(' · ')} y ${nombres.length - 2} más';
  }

  /// Crea una instancia de [Pedido] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [DetallePedido].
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

  /// Identificador.
  final String id;
  /// Identificador de servicio.
  final String servicioId;
  /// Nombre de servicio.
  final String servicioNombre;
  /// Unidad.
  final String unidad;
  /// Cantidad.
  final double cantidad;
  /// Tamaño.
  final String? tamano;
  /// Material.
  final String? material;
  /// Acabado.
  final String? acabado;
  /// Especificaciones.
  final String? especificaciones;
  /// Precio unitario aprobado.
  final double? precioUnitarioAprobado;
  /// Subtotal.
  final double subtotal;
  /// Indica si está servicio activo.
  final bool servicioActivo;

  /// Descripción corta.
  String get descripcionCorta {
    final partes = [tamano, material, acabado].whereType<String>().where((s) => s.isNotEmpty).toList();
    return partes.join(' · ');
  }

  /// Crea una instancia de [DetallePedido] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [ArchivoPedido].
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

  /// Identificador.
  final String id;
  /// Identificador de pedido.
  final String pedidoId;
  /// Nombre de original.
  final String nombreOriginal;
  /// Ruta de storage.
  final String rutaStorage;
  /// Tipo de archivo.
  final String tipoArchivo;
  /// Tamaño bytes.
  final int tamanoBytes;
  /// Fecha de carga.
  final DateTime fechaCarga;
  /// Usuario cargador.
  final String usuarioCargador;

  /// Indica si es imagen.
  bool get esImagen => tipoArchivo.startsWith('image/');

  /// Crea una instancia de [ArchivoPedido] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [CambioHistorial].
  const CambioHistorial({
    required this.id,
    required this.estadoNuevo,
    required this.fecha,
    this.estadoAnterior,
    this.comentario,
    this.usuarioNombre,
  });

  /// Identificador.
  final int id;
  /// Estado de anterior.
  final EstadoPedido? estadoAnterior;
  /// Estado nuevo.
  final EstadoPedido estadoNuevo;
  /// Comentario.
  final String? comentario;
  /// Fecha.
  final DateTime fecha;
  /// Nombre de usuario.
  final String? usuarioNombre;

  /// Crea una instancia de [CambioHistorial] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [ComentarioPedido].
  const ComentarioPedido({
    required this.id,
    required this.usuarioId,
    required this.mensaje,
    required this.importante,
    required this.fecha,
    this.usuarioNombre,
  });

  /// Identificador.
  final String id;
  /// Identificador de usuario.
  final String usuarioId;
  /// Nombre de usuario.
  final String? usuarioNombre;
  /// Mensaje.
  final String mensaje;
  /// Indica si está importante.
  final bool importante;
  /// Fecha.
  final DateTime fecha;

  /// Crea una instancia de [ComentarioPedido] a partir de un mapa (fila de Supabase).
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
  /// Crea una instancia de [Calificacion].
  const Calificacion({required this.estrellas, required this.fecha, this.comentario});

  /// Estrellas.
  final int estrellas;
  /// Comentario.
  final String? comentario;
  /// Fecha.
  final DateTime fecha;

  /// Crea una instancia de [Calificacion] a partir de un mapa (fila de Supabase).
  factory Calificacion.desdeMapa(Map<String, dynamic> m) => Calificacion(
        estrellas: Json.entero(m['estrellas']),
        comentario: Json.textoN(m['comentario']),
        fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
      );
}

/// Calificación con su pedido, para la lista de administración.
class CalificacionListada {
  /// Crea una instancia de [CalificacionListada].
  const CalificacionListada({
    required this.pedidoId,
    required this.numero,
    required this.calificacion,
    this.clienteNombre,
  });

  /// Identificador de pedido.
  final String pedidoId;
  /// Número.
  final int numero;
  /// Nombre de cliente.
  final String? clienteNombre;
  /// Calificación.
  final Calificacion calificacion;

  /// Crea una instancia de [CalificacionListada] a partir de un mapa (fila de Supabase).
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
