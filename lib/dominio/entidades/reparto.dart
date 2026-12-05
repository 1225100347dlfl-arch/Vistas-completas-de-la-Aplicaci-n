import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Una posición del repartidor con su fecha y hora.
class PosicionRepartidor {
  const PosicionRepartidor({required this.latitud, required this.longitud, required this.fecha, this.precisionM});

  final double latitud;
  final double longitud;
  final DateTime fecha;
  final double? precisionM;

  /// Una posición de más de 3 minutos ya no se considera "en vivo".
  bool reciente(DateTime ahora) => ahora.difference(fecha).inMinutes < 3;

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

  final String pedidoId;
  final EstadoPedido estado;
  final bool enRuta;
  final double? destinoLatitud;
  final double? destinoLongitud;
  final String? repartidorNombre;
  final String? repartidorTelefono;
  final PosicionRepartidor? posicion;

  bool get tieneDestino => destinoLatitud != null && destinoLongitud != null;

  /// El mapa del repartidor solo se muestra con el pedido en ruta.
  bool get mostrarMapa => enRuta && (posicion != null || tieneDestino);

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
  recoleccion('recoleccion', 'Recolección'),
  entrega('entrega', 'Entrega'),
  enSucursal('en_sucursal', 'En sucursal'),
  terminado('terminado', 'Terminado');

  const FaseServicio(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static FaseServicio desde(String? v) =>
      FaseServicio.values.firstWhere((e) => e.valor == v, orElse: () => FaseServicio.enSucursal);
}

/// Servicio en la ruta del repartidor: pedido, fase, dirección, horario y estado.
class LineaServicio {
  const LineaServicio({required this.nombre, required this.cantidad, required this.unidad});
  final String nombre;
  final double cantidad;
  final String unidad;
}

/// Un servicio asignado al repartidor, con solo los datos necesarios del
/// cliente (public.mis_servicios()).
class ServicioRuta {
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

  final String pedidoId;
  final int numero;
  final EstadoPedido estado;
  final FaseServicio fase;
  final DateTime? fechaRecoleccion;
  final DateTime? fechaEntrega;
  final String? direccion;
  final String? referencias;
  final double? latitud;
  final double? longitud;
  final String? notas;
  final String clienteNombre;
  final String? clienteTelefono;
  final String metodoPago;
  final double total;
  final double? precioEstimado;
  final double? saldo;
  final List<LineaServicio> servicios;

  bool get tieneUbicacion => latitud != null && longitud != null;
  bool get porCobrar => (saldo ?? 0) > 0;

  /// Fecha que importa para ordenar y mostrar.
  DateTime? get fechaClave => fase == FaseServicio.entrega ? fechaEntrega : fechaRecoleccion;

  String get resumen {
    if (servicios.isEmpty) return 'Sin servicios';
    return servicios.map((s) => '${s.nombre} (${Formato.cantidad(s.cantidad)} ${s.unidad})').join(' · ');
  }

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
  disponible('disponible', 'Disponible'),
  enRuta('en_ruta', 'En ruta'),
  noDisponible('no_disponible', 'No disponible'),
  inactivo('inactivo', 'Cuenta inactiva');

  const EstadoOperativo(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static EstadoOperativo desde(String? v) =>
      EstadoOperativo.values.firstWhere((e) => e.valor == v, orElse: () => EstadoOperativo.disponible);
}

/// Fila de public.repartidores_resumen() (administración).
class ResumenRepartidor {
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

  final String id;
  final String nombre;
  final String? correo;
  final String? telefono;
  final bool cuentaActiva;
  final bool disponible;
  final int serviciosActivos;
  final int enRuta;
  final int entregados30d;
  final DateTime? ultimaUbicacion;
  final EstadoOperativo estadoOperativo;

  bool get asignable => cuentaActiva && disponible;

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
