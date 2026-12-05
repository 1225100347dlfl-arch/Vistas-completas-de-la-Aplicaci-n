import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Una posición del repartidor con su fecha y hora.
class PosicionRepartidor {
  /// Crea una instancia de [PosicionRepartidor].
  const PosicionRepartidor({required this.latitud, required this.longitud, required this.fecha, this.precisionM});

  /// Latitud.
  final double latitud;
  /// Longitud.
  final double longitud;
  /// Fecha.
  final DateTime fecha;
  /// Precisión m.
  final double? precisionM;

  /// Una posición de más de 3 minutos ya no se considera "en vivo".
  bool reciente(DateTime ahora) => ahora.difference(fecha).inMinutes < 3;

  /// Lee la posición del repartidor desde el JSON de la base, o `null` si no la compartió.
  static PosicionRepartidor? desdeMapa(Object? v) {
    final m = Json.mapa(v);
    if (m == null || m['latitud'] == null || m['longitud'] == null) return null;
    return PosicionRepartidor(
      latitud: Json.dbl(m['latitud']),
      longitud: Json.dbl(m['longitud']),
      fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
      precisionM: Json.dblN(m['precision_m']),
    );
  }
}

/// Lo que devuelve public.seguimiento_pedido(). La posición y el teléfono
/// solo vienen mientras el pedido está en ruta.
class Seguimiento {
  /// Crea una instancia de [Seguimiento].
  const Seguimiento({
    required this.pedidoId,
    required this.estado,
    required this.enRuta,
    this.destinoLatitud,
    this.destinoLongitud,
    this.repartidorNombre,
    this.repartidorTelefono,
    this.posicion,
  });

  /// Identificador de pedido.
  final String pedidoId;
  /// Estado.
  final EstadoPedido estado;
  /// Indica si está ruta de en.
  final bool enRuta;
  /// Destino de latitud.
  final double? destinoLatitud;
  /// Destino de longitud.
  final double? destinoLongitud;
  /// Nombre de repartidor.
  final String? repartidorNombre;
  /// Teléfono de repartidor.
  final String? repartidorTelefono;
  /// Posición.
  final PosicionRepartidor? posicion;

  /// Indica si tiene destino.
  bool get tieneDestino => destinoLatitud != null && destinoLongitud != null;

  /// El mapa del repartidor solo se muestra con el pedido en ruta.
  bool get mostrarMapa => enRuta && (posicion != null || tieneDestino);

  /// Crea una instancia de [Seguimiento] a partir de un mapa (fila de Supabase).
  factory Seguimiento.desdeMapa(Map<String, dynamic> m) {
    final destino = Json.mapa(m['destino']);
    final rep = Json.mapa(m['repartidor']);
    return Seguimiento(
      pedidoId: Json.texto(m['pedido_id']),
      estado: EstadoPedido.desde(m['estado'] as String?),
      enRuta: m['en_ruta'] == true,
      destinoLatitud: destino == null ? null : Json.dblN(destino['latitud']),
      destinoLongitud: destino == null ? null : Json.dblN(destino['longitud']),
      repartidorNombre: rep == null ? null : Json.textoN(rep['nombre']),
      repartidorTelefono: rep == null ? null : Json.textoN(rep['telefono']),
      posicion: PosicionRepartidor.desdeMapa(m['ubicacion']),
    );
  }
}

/// Tramo del servicio que atiende el repartidor: recolección o entrega.
enum FaseServicio {
  /// Recolección.
  recoleccion('recoleccion', 'Recolección'),
  /// Entrega.
  entrega('entrega', 'Entrega'),
  /// En sucursal.
  enSucursal('en_sucursal', 'En sucursal'),
  /// Terminado.
  terminado('terminado', 'Terminado');

  const FaseServicio(this.valor, this.etiqueta);
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Texto que se muestra al usuario.
  final String etiqueta;

  /// Convierte el texto guardado en la base de datos en un [FaseServicio].
  static FaseServicio desde(String? v) =>
      FaseServicio.values.firstWhere((e) => e.valor == v, orElse: () => FaseServicio.enSucursal);
}

/// Servicio en la ruta del repartidor: pedido, fase, dirección, horario y estado.
class LineaServicio {
  /// Crea una instancia de [LineaServicio].
  const LineaServicio({required this.nombre, required this.cantidad, required this.unidad});
  /// Nombre.
  final String nombre;
  /// Cantidad.
  final double cantidad;
  /// Unidad.
  final String unidad;
}

/// Un servicio asignado al repartidor, con solo los datos necesarios del
/// cliente (public.mis_servicios()).
class ServicioRuta {
  /// Crea una instancia de [ServicioRuta].
  const ServicioRuta({
    required this.pedidoId,
    required this.numero,
    required this.estado,
    required this.fase,
    this.fechaRecoleccion,
    this.fechaEntrega,
    this.direccion,
    this.referencias,
    this.latitud,
    this.longitud,
    this.notas,
    this.clienteNombre = '',
    this.clienteTelefono,
    this.metodoPago = 'efectivo',
    this.total = 0,
    this.precioEstimado,
    this.saldo,
    this.servicios = const [],
  });

  /// Identificador de pedido.
  final String pedidoId;
  /// Número.
  final int numero;
  /// Estado.
  final EstadoPedido estado;
  /// Fase.
  final FaseServicio fase;
  /// Fecha de recolección.
  final DateTime? fechaRecoleccion;
  /// Fecha de entrega.
  final DateTime? fechaEntrega;
  /// Dirección.
  final String? direccion;
  /// Referencias.
  final String? referencias;
  /// Latitud.
  final double? latitud;
  /// Longitud.
  final double? longitud;
  /// Notas.
  final String? notas;
  /// Nombre de cliente.
  final String clienteNombre;
  /// Teléfono de cliente.
  final String? clienteTelefono;
  /// Método de pago.
  final String metodoPago;
  /// Total.
  final double total;
  /// Precio estimado.
  final double? precioEstimado;
  /// Saldo.
  final double? saldo;
  /// Servicios.
  final List<LineaServicio> servicios;

  /// Indica si tiene ubicación.
  bool get tieneUbicacion => latitud != null && longitud != null;
  /// Indica si está por cobrar.
  bool get porCobrar => (saldo ?? 0) > 0;

  /// Fecha que importa para ordenar y mostrar.
  DateTime? get fechaClave => fase == FaseServicio.entrega ? fechaEntrega : fechaRecoleccion;

  /// Resumen.
  String get resumen {
    if (servicios.isEmpty) return 'Sin servicios';
    return servicios.map((s) => '${s.nombre} (${Formato.cantidad(s.cantidad)} ${s.unidad})').join(' · ');
  }

  /// Crea una instancia de [ServicioRuta] a partir de un mapa (fila de Supabase).
  factory ServicioRuta.desdeMapa(Map<String, dynamic> m) => ServicioRuta(
        pedidoId: Json.texto(m['id']),
        numero: Json.entero(m['numero_pedido']),
        estado: EstadoPedido.desde(m['estado'] as String?),
        fase: FaseServicio.desde(m['fase'] as String?),
        fechaRecoleccion: Json.fecha(m['fecha_recoleccion']),
        fechaEntrega: Json.fecha(m['fecha_entrega']),
        direccion: Json.textoN(m['direccion']),
        referencias: Json.textoN(m['referencias']),
        latitud: Json.dblN(m['latitud']),
        longitud: Json.dblN(m['longitud']),
        notas: Json.textoN(m['notas_repartidor']),
        clienteNombre: Json.texto(m['cliente_nombre']),
        clienteTelefono: Json.textoN(m['cliente_telefono']),
        metodoPago: Json.texto(m['metodo_pago'], 'efectivo'),
        total: Json.dbl(m['total']),
        precioEstimado: Json.dblN(m['precio_estimado']),
        saldo: Json.dblN(m['saldo']),
        servicios: Json.lista(m['servicios'])
            .map((s) => LineaServicio(
                  nombre: Json.texto(s['nombre']),
                  cantidad: Json.dbl(s['cantidad']),
                  unidad: Json.texto(s['unidad']),
                ))
            .toList(),
      );
}

/// Situación del repartidor para administración: disponible, en ruta, ocupado o fuera de servicio.
enum EstadoOperativo {
  /// Disponible.
  disponible('disponible', 'Disponible'),
  /// En ruta.
  enRuta('en_ruta', 'En ruta'),
  /// No disponible.
  noDisponible('no_disponible', 'No disponible'),
  /// Cuenta inactiva.
  inactivo('inactivo', 'Cuenta inactiva');

  const EstadoOperativo(this.valor, this.etiqueta);
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Texto que se muestra al usuario.
  final String etiqueta;

  /// Convierte el texto guardado en la base de datos en un [EstadoOperativo].
  static EstadoOperativo desde(String? v) =>
      EstadoOperativo.values.firstWhere((e) => e.valor == v, orElse: () => EstadoOperativo.disponible);
}

/// Fila de public.repartidores_resumen() (administración).
class ResumenRepartidor {
  /// Crea una instancia de [ResumenRepartidor].
  const ResumenRepartidor({
    required this.id,
    required this.nombre,
    required this.estadoOperativo,
    this.correo,
    this.telefono,
    this.cuentaActiva = true,
    this.disponible = true,
    this.serviciosActivos = 0,
    this.enRuta = 0,
    this.entregados30d = 0,
    this.ultimaUbicacion,
  });

  /// Identificador.
  final String id;
  /// Nombre.
  final String nombre;
  /// Correo.
  final String? correo;
  /// Teléfono.
  final String? telefono;
  /// Indica si está cuenta activa.
  final bool cuentaActiva;
  /// Indica si está disponible.
  final bool disponible;
  /// Servicios activos.
  final int serviciosActivos;
  /// Ruta de en.
  final int enRuta;
  /// Entregados30d.
  final int entregados30d;
  /// Última ubicación.
  final DateTime? ultimaUbicacion;
  /// Estado de operativo.
  final EstadoOperativo estadoOperativo;

  /// Indica si está asignable.
  bool get asignable => cuentaActiva && disponible;

  /// Crea una instancia de [ResumenRepartidor] a partir de un mapa (fila de Supabase).
  factory ResumenRepartidor.desdeMapa(Map<String, dynamic> m) => ResumenRepartidor(
        id: Json.texto(m['id']),
        nombre: Json.texto(m['nombre']),
        correo: Json.textoN(m['correo']),
        telefono: Json.textoN(m['telefono']),
        cuentaActiva: m['cuenta_activa'] != false,
        disponible: m['disponibilidad'] != 'no_disponible',
        serviciosActivos: Json.entero(m['servicios_activos']),
        enRuta: Json.entero(m['en_ruta']),
        entregados30d: Json.entero(m['entregados_30d']),
        ultimaUbicacion: Json.fecha(m['ultima_ubicacion']),
        estadoOperativo: EstadoOperativo.desde(m['estado_operativo'] as String?),
      );
}
