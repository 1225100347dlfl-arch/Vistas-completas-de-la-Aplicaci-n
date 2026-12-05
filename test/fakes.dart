import 'dart:async';
import 'dart:typed_data';

import 'package:lavaya/core/errores.dart';
import 'package:lavaya/dominio/entidades/cotizacion.dart';
import 'package:lavaya/dominio/entidades/direccion.dart';
import 'package:lavaya/dominio/entidades/pago.dart';
import 'package:lavaya/dominio/entidades/pedido.dart';
import 'package:lavaya/dominio/entidades/cuenta_guardada.dart';
import 'package:lavaya/dominio/entidades/perfil.dart';
import 'package:lavaya/dominio/entidades/reparto.dart';
import 'package:lavaya/dominio/entidades/servicio.dart';
import 'package:lavaya/dominio/entidades/varios.dart';
import 'package:lavaya/dominio/reglas/borrador_pedido.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/reglas/nivel_rol.dart';
import 'package:lavaya/dominio/repositorios/repositorios.dart';
import 'package:lavaya/servicios/servicio_ubicacion.dart';

/// Implementaciones en memoria de los repositorios para pruebas sin red.
/// Replican las reglas principales que impone la base de datos, para que
/// las pruebas de UI y de controladores ejerciten los mismos caminos.

const rolAdmin = Rol(id: 1, nombre: 'Administrador', nivel: NivelRol.administrador, esSistema: true);
const rolEmpleado = Rol(id: 2, nombre: 'Empleado', nivel: NivelRol.empleado, esSistema: true);
const rolCliente = Rol(id: 3, nombre: 'Cliente', nivel: NivelRol.cliente, esSistema: true);
const rolRepartidor = Rol(id: 4, nombre: 'Repartidor', nivel: NivelRol.repartidor, esSistema: true);

Perfil perfilDe(String id, Rol rol, {bool activo = true}) => Perfil(
      id: id,
      nombre: 'Nombre $id',
      apellidos: 'Apellido',
      correo: '$id@prueba.mx',
      rol: rol,
      activo: activo,
    );

const servicioLavado = Servicio(id: 's1', nombre: 'Solo lavado', descripcion: '', unidad: 'kg', precioReferencia: 28, horasBase: 2, horasPorUnidad: 0.25);
const servicioPlanchado = Servicio(id: 's2', nombre: 'Planchado', descripcion: '', unidad: 'pieza', precioReferencia: 15);
const servicioInactivo = Servicio(id: 's3', nombre: 'Tintorería', descripcion: '', unidad: 'pieza', activo: false);

class FakeAuth implements AuthRepositorio {
  final _eventos = StreamController<EventoSesion>.broadcast();
  final Map<String, (String contrasena, Perfil perfil)> cuentas = {};
  String? _uid;
  int registros = 0;
  NivelRol? ultimoRolSolicitado;
  String? ultimoCorreoRecuperacion;
  bool confirmarCorreo = true;

  @override
  String? get usuarioId => _uid;

  /// Usado por [FakeCuentas] para simular que se restauró otra sesión.
  void abrirComo(String? id) => _uid = id;

  @override
  Stream<EventoSesion> get eventos => _eventos.stream;

  @override
  Future<void> iniciarSesion({required String correo, required String contrasena}) async {
    final c = cuentas[correo.trim().toLowerCase()];
    if (c == null || c.$1 != contrasena) throw const ErrorApp('Correo o contraseña incorrectos.');
    _uid = c.$2.id;
    _eventos.add(EventoSesion.inicio);
  }

  @override
  Future<bool> registrar({
    required String nombre,
    required String apellidos,
    required String correo,
    required String telefono,
    required String contrasena,
    NivelRol rolSolicitado = NivelRol.cliente,
  }) async {
    registros++;
    ultimoRolSolicitado = rolSolicitado;
    final clave = correo.trim().toLowerCase();
    if (cuentas.containsKey(clave)) throw const ErrorApp('Ya existe una cuenta con ese correo.');
    // Igual que el trigger de la base: el registro público siempre es Cliente.
    final p = Perfil(id: 'u$registros', nombre: nombre, apellidos: apellidos, correo: clave, rol: rolCliente);
    cuentas[clave] = (contrasena, p);
    if (confirmarCorreo) return false;
    _uid = p.id;
    _eventos.add(EventoSesion.inicio);
    return true;
  }

  @override
  Future<void> recuperarContrasena(String correo) async => ultimoCorreoRecuperacion = correo;

  @override
  Future<void> cambiarContrasena(String nueva) async {}

  @override
  Future<void> cerrarSesion() async {
    _uid = null;
    _eventos.add(EventoSesion.cierre);
  }

  Perfil? perfilActual() {
    for (final c in cuentas.values) {
      if (c.$2.id == _uid) return c.$2;
    }
    return null;
  }
}

class FakePerfiles implements PerfilesRepositorio {
  FakePerfiles(this.auth);
  final FakeAuth auth;
  Object? errorAlCargar;

  @override
  Future<Perfil?> miPerfil() async {
    if (errorAlCargar != null) throw errorAlCargar!;
    return auth.perfilActual();
  }

  @override
  Future<List<Perfil>> listar({String? busqueda, int? rolId, bool? activos, NivelRol? nivel}) async =>
      auth.cuentas.values.map((c) => c.$2).where((p) => nivel == null || p.nivel == nivel).toList();

  @override
  Future<Perfil> obtener(String id) async => auth.cuentas.values.map((c) => c.$2).firstWhere((p) => p.id == id);

  @override
  Future<void> actualizarMiPerfil({required String nombre, required String apellidos, String? telefono}) async {}

  @override
  Future<void> adminActualizar({
    required String id,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
    required bool activo,
  }) async {
    final yo = auth.perfilActual();
    if (yo == null || yo.nivel != NivelRol.administrador) {
      throw const ErrorApp('Solo un administrador puede editar usuarios.', sinPermiso: true);
    }
    if (yo.id == id) throw const ErrorApp('No puedes cambiar tu propio rol ni tu estado.', sinPermiso: true);
  }

  @override
  Future<String> adminCrear({
    required String correo,
    required String contrasenaTemporal,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
  }) async =>
      'nuevo';

  @override
  Future<void> adminCambiarCorreo({required String id, required String correo}) async {}

  final List<SolicitudRol> pendientes = [];

  @override
  Future<List<SolicitudRol>> solicitudes() async => List.of(pendientes);

  @override
  Future<void> resolverSolicitud(String usuarioId, {required bool aprobar}) async =>
      pendientes.removeWhere((s) => s.usuarioId == usuarioId);
}

class FakePedidos implements PedidosRepositorio {
  /// Fecha de recolección que llegó al "servidor" por pedido.
  final Map<String, DateTime?> recolecciones = {};

  FakePedidos({this.clienteId = 'c1'});
  String clienteId;
  final Map<String, Pedido> pedidos = {};
  final Map<String, List<LineaBorrador>> detalles = {};
  final List<String> enviados = [];
  final Map<String, String> metodosGuardados = {};
  int _sec = 0;
  int numero = 1000;
  int llamadasEstimar = 0;
  EstimacionEntrega estimacion = EstimacionEntrega(estimada: true, fecha: DateTime(2030, 1, 10), horasTrabajo: 4);

  @override
  Future<List<Pedido>> listar(FiltroPedidos filtro) async => pedidos.values
      .where((p) => filtro.estados == null || filtro.estados!.contains(p.estado))
      .where((p) => !filtro.soloMios || p.clienteId == clienteId)
      .toList();

  @override
  Future<Pedido> obtener(String id) async {
    final p = pedidos[id];
    if (p == null) throw const ErrorApp('No se encontró la información solicitada.');
    return p;
  }

  @override
  Future<String> crearBorrador({
      String? comentarios,
      DateTime? fechaDeseada,
      bool requiereEntrega = false,
      String? direccionId,
      String metodoPago = 'efectivo',
      DateTime? fechaRecoleccion,
      String? notasRepartidor}) async {
    final id = 'p${++_sec}';
    pedidos[id] = Pedido(
      id: id,
      numero: ++numero,
      clienteId: clienteId,
      estado: EstadoPedido.borrador,
      prioridad: Prioridad.normal,
      fechaCreacion: DateTime(2030),
      comentarios: comentarios,
      fechaEntregaDeseada: fechaDeseada,
      requiereEntrega: requiereEntrega,
      direccionId: direccionId,
      metodoPago: metodoPago,
      fechaRecoleccion: fechaRecoleccion,
      notasRepartidor: notasRepartidor,
    );
    recolecciones[id] = fechaRecoleccion;
    detalles[id] = [];
    return id;
  }

  @override
  Future<void> actualizarBorrador(String id,
      {String? comentarios,
      DateTime? fechaDeseada,
      required bool requiereEntrega,
      String? direccionId,
      String metodoPago = 'efectivo',
      DateTime? fechaRecoleccion,
      String? notasRepartidor}) async {
    metodosGuardados[id] = metodoPago;
    recolecciones[id] = fechaRecoleccion;
    if (pedidos[id]?.estado != EstadoPedido.borrador) throw const ErrorApp('Este pedido ya fue enviado.');
  }

  @override
  Future<List<LineaBorrador>> sincronizarDetalles(String pedidoId, List<LineaBorrador> lineas) async {
    if (pedidos[pedidoId]?.estado != EstadoPedido.borrador) {
      throw const ErrorApp('Solo se pueden modificar los servicios de un pedido en borrador.');
    }
    for (final l in lineas) {
      if (l.idServidor == null && !l.servicio.activo) throw const ErrorApp('El servicio seleccionado no está disponible.');
      if (l.cantidad <= 0) throw const ErrorApp('Algún dato no cumple las reglas.');
    }
    final r = [for (final l in lineas) l.idServidor == null ? l.copiarCon(idServidor: 'd${++_sec}') : l];
    detalles[pedidoId] = r;
    return r;
  }

  @override
  Future<void> eliminarBorrador(String id) async => pedidos.remove(id);

  @override
  Future<void> enviar(String id) async {
    final p = pedidos[id]!;
    if (p.estado != EstadoPedido.borrador) throw const ErrorApp('Este pedido ya fue enviado.');
    if ((detalles[id] ?? []).isEmpty) throw const ErrorApp('Agrega al menos un servicio antes de enviar el pedido.');
    enviados.add(id);
    pedidos[id] = Pedido(
      id: id,
      numero: p.numero,
      clienteId: p.clienteId,
      estado: EstadoPedido.recibido,
      prioridad: p.prioridad,
      fechaCreacion: p.fechaCreacion,
    );
  }

  @override
  Future<void> cambiarEstado(String id, EstadoPedido nuevo, {String? comentario}) async {
    final p = pedidos[id]!;
    if (!p.estado.puedePasarA(nuevo)) throw const ErrorApp('Cambio de estado no permitido.');
  }

  @override
  Future<void> cancelar(String id, String motivo) async {}
  @override
  Future<void> asignarPrioridad(String id, Prioridad prioridad) async {}
  @override
  Future<void> asignarEmpleado(String id, String? empleadoId) async {}
  @override
  Future<void> confirmarFecha(String id, DateTime fecha) async {}
  @override
  Future<({String pedidoId, List<String> omitidos})> repetir(String id) async => (pedidoId: 'p99', omitidos: <String>[]);
  @override
  Future<void> calificar(String id, int estrellas, String? comentario) async {}
  @override
  Future<Calificacion?> calificacion(String id) async => null;
  @override
  Future<List<CambioHistorial>> historial(String id) async => const [];
  @override
  Future<List<ComentarioPedido>> comentarios(String id) async => const [];
  @override
  Future<void> comentar(String id, String mensaje, {bool importante = false}) async {}

  @override
  Future<EstimacionEntrega> estimar(List<LineaBorrador> lineas) async {
    llamadasEstimar++;
    return estimacion;
  }

  @override
  Future<EstimacionEntrega> estimarPedido(String id) async => estimacion;
}

class FakeArchivos implements ArchivosRepositorio {
  final Map<String, List<ArchivoPedido>> porPedido = {};
  int _n = 0;

  @override
  Future<List<ArchivoPedido>> dePedido(String pedidoId) async => [...?porPedido[pedidoId]];

  @override
  Future<ArchivoPedido> subir({required String pedidoId, required String nombre, required Uint8List bytes, required String mime}) async {
    final a = ArchivoPedido(
      id: 'a${++_n}',
      pedidoId: pedidoId,
      nombreOriginal: nombre,
      rutaStorage: '$pedidoId/$_n',
      tipoArchivo: mime,
      tamanoBytes: bytes.length,
      fechaCarga: DateTime(2030),
      usuarioCargador: 'c1',
    );
    porPedido.putIfAbsent(pedidoId, () => []).add(a);
    return a;
  }

  @override
  Future<String> urlDescarga(String ruta) async => 'https://firmada.example/$ruta?token=x';

  @override
  Future<void> eliminar(ArchivoPedido archivo) async => porPedido[archivo.pedidoId]?.removeWhere((a) => a.id == archivo.id);
}

class FakeCotizaciones implements CotizacionesRepositorio {
  final List<Cotizacion> lista = [];
  final Set<String> aceptadas = {};

  @override
  Future<List<Cotizacion>> listar({EstadoCotizacion? estado}) async =>
      lista.where((c) => estado == null || c.estado == estado).toList();

  @override
  Future<List<Cotizacion>> dePedido(String pedidoId) async => lista.where((c) => c.pedidoId == pedidoId).toList();

  @override
  Future<void> crear(String pedidoId, Map<String, double> precios, String? observaciones) async {
    if (precios.values.any((p) => p < 0)) throw const ErrorApp('Los precios deben ser cero o mayores.');
    lista.add(Cotizacion(
      id: 'q${lista.length + 1}',
      pedidoId: pedidoId,
      version: lista.where((c) => c.pedidoId == pedidoId).length + 1,
      precioEstimado: precios.values.fold(0, (a, b) => a + b),
      estado: EstadoCotizacion.enviada,
      fechaCreacion: DateTime(2030),
    ));
  }

  @override
  Future<void> responder(String cotizacionId, {required bool aceptar, String? comentario}) async {
    if (aceptadas.contains(cotizacionId)) throw const ErrorApp('Esta cotización ya fue aceptada.');
    if (aceptar) aceptadas.add(cotizacionId);
  }
}

class FakeNotificaciones implements NotificacionesRepositorio {
  final controlador = StreamController<List<Notificacion>>.broadcast();
  List<Notificacion> actuales = [];
  final List<String> tokens = [];
  List<String>? ultimasMarcadas;

  void emitir(List<Notificacion> n) {
    actuales = n;
    controlador.add(n);
  }

  @override
  Stream<List<Notificacion>> observar(String usuarioId) async* {
    yield actuales;
    yield* controlador.stream;
  }

  @override
  Future<void> marcarLeidas([List<String>? ids]) async {
    ultimasMarcadas = ids ?? ['todas'];
    emitir([
      for (final n in actuales)
        (ids == null || ids.contains(n.id))
            ? Notificacion(id: n.id, titulo: n.titulo, mensaje: n.mensaje, tipo: n.tipo, leida: true, fecha: n.fecha, pedidoId: n.pedidoId)
            : n,
    ]);
  }

  @override
  Future<void> registrarDispositivo(String token, String plataforma) async {
    if (!tokens.contains(token)) tokens.add(token);
  }

  @override
  Future<void> desactivarDispositivo(String token) async => tokens.remove(token);
}

class FakeTiempoReal implements TiempoReal {
  final Map<String, StreamController<void>> _c = {};

  @override
  Stream<void> cambios(String tabla, {String? columna, String? valor}) =>
      _c.putIfAbsent(tabla, () => StreamController<void>.broadcast()).stream;

  void simularCambio(String tabla) => _c[tabla]?.add(null);
}

class FakeServicios implements ServiciosRepositorio {
  final List<Servicio> lista = [servicioLavado, servicioPlanchado, servicioInactivo];
  @override
  Future<List<Servicio>> listar({bool soloActivos = false}) async => lista.where((s) => !soloActivos || s.activo).toList();
  @override
  Future<void> guardar(Servicio servicio, {String? id}) async {
    if (servicio.nombre.trim().length < 3) throw const ErrorApp('Algún dato no cumple las reglas.');
    if (id == null) {
      lista.add(servicio);
    } else {
      final i = lista.indexWhere((s) => s.id == id);
      lista[i] = servicio;
    }
  }
}

class FakeDirecciones implements DireccionesRepositorio {
  final List<Direccion> lista = [];
  @override
  Future<List<Direccion>> mias() async => lista;
  @override
  Future<Direccion> guardar(Direccion d, {String? id}) async {
    lista.add(d);
    return d;
  }

  @override
  Future<void> desactivar(String id) async => lista.removeWhere((d) => d.id == id);
}

/// Pagos en memoria con las mismas reglas que las RPC de la migración 6.
class FakePagos implements PagosRepositorio {
  FakePagos({this.total = 100, this.metodoPedido = 'transferencia', this.esPersonal = false});
  double total;
  String metodoPedido;
  bool esPersonal;
  final List<Pago> pagos = [];
  int _n = 0;

  static const catalogo = [
    MetodoPago(clave: 'efectivo', nombre: 'Efectivo al entregar', orden: 1),
    MetodoPago(clave: 'tarjeta_entrega', nombre: 'Tarjeta al entregar', orden: 2),
    MetodoPago(clave: 'transferencia', nombre: 'Transferencia SPEI', requiereReferencia: true, orden: 3),
    MetodoPago(clave: 'pago_en_linea', nombre: 'Pago en línea', enLinea: true, activo: false, orden: 4),
  ];

  double _saldo({required bool conPendientes}) => total -
      pagos
          .where((p) => p.estado == EstadoPago.confirmado || (conPendientes && p.estado == EstadoPago.pendiente))
          .fold(0.0, (a, p) => a + p.monto);

  Pago _nuevo(double monto, String metodo, EstadoPago estado, String? ref) =>
      Pago(id: 'pg${++_n}', pedidoId: 'p1', monto: monto, estado: estado, metodo: metodo, referencia: ref, fechaCreacion: DateTime(2030));

  @override
  Future<Uri> iniciarPagoEnLinea(String pedidoId) async {
    if (total <= 0) throw const ErrorApp('Podrás pagar cuando aceptes la cotización.');
    return Uri.parse('https://www.sandbox.paypal.com/checkoutnow?token=PRUEBA-$pedidoId');
  }

  @override
  Future<List<MetodoPago>> metodos({bool soloActivos = true}) async => catalogo.where((m) => !soloActivos || m.activo).toList();

  @override
  Future<void> actualizarMetodo(String clave, {required String nombre, required String descripcion, required bool activo}) async {
    if (catalogo.firstWhere((m) => m.clave == clave).enLinea && activo) {
      throw const ErrorApp('El pago en línea requiere integrar un procesador de pagos antes de activarse.');
    }
  }

  @override
  Future<void> cambiarMetodo(String pedidoId, String clave) async {
    if (pagos.any((p) => p.estado == EstadoPago.pendiente || p.estado == EstadoPago.confirmado)) {
      throw const ErrorApp('Ya hay un pago registrado para este pedido; no se puede cambiar el método.');
    }
    if (!catalogo.any((m) => m.clave == clave && m.activo)) throw const ErrorApp('Ese método de pago no está disponible.');
    metodoPedido = clave;
  }

  @override
  Future<void> informar(String pedidoId, {required String referencia, required double monto, String? comprobante}) async {
    if (metodoPedido != 'transferencia') throw const ErrorApp('Con este método el pago se registra al entregar.');
    if (referencia.trim().length < 4) throw const ErrorApp('Escribe la referencia.');
    if (monto <= 0 || monto > _saldo(conPendientes: true)) throw const ErrorApp('El monto supera el saldo pendiente.');
    pagos.add(_nuevo(monto, metodoPedido, EstadoPago.pendiente, referencia));
  }

  @override
  Future<void> registrar(String pedidoId, {required String metodo, required double monto, String? referencia}) async {
    if (!esPersonal) throw const ErrorApp('Solo el empleado asignado o administración registran pagos.', sinPermiso: true);
    if (catalogo.firstWhere((m) => m.clave == metodo).enLinea) throw const ErrorApp('Método de pago no válido para registro manual.');
    if (monto <= 0 || monto > _saldo(conPendientes: false)) throw const ErrorApp('El monto supera el saldo pendiente.');
    pagos.add(_nuevo(monto, metodo, EstadoPago.confirmado, referencia));
  }

  void _cambiar(String id, EstadoPago nuevo) {
    if (!esPersonal) throw const ErrorApp('Solo el empleado asignado o administración revisan pagos.', sinPermiso: true);
    final i = pagos.indexWhere((p) => p.id == id);
    final p = pagos[i];
    if (p.estado != EstadoPago.pendiente) throw ErrorApp('Este pago ya fue ${p.estado.valor}.');
    pagos[i] = Pago(id: p.id, pedidoId: p.pedidoId, monto: p.monto, estado: nuevo, metodo: p.metodo, referencia: p.referencia, fechaCreacion: p.fechaCreacion);
  }

  @override
  Future<void> confirmar(String pagoId) async => _cambiar(pagoId, EstadoPago.confirmado);

  @override
  Future<void> rechazar(String pagoId, String motivo) async => _cambiar(pagoId, EstadoPago.rechazado);

  @override
  Future<List<Pago>> porVerificar() async => pagos.where((p) => p.estado == EstadoPago.pendiente).toList();

  @override
  Future<List<Map<String, dynamic>>> reportePorMetodo(DateTime desde, DateTime hasta) async => const [];
}

/// GPS de prueba: devuelve posiciones fijas o un error.
class FakeUbicacion implements FuenteUbicacion {
  FakeUbicacion({this.error});
  Object? error;
  final controlador = StreamController<PosicionGps>.broadcast();

  @override
  Future<PosicionGps> actual() async {
    if (error != null) throw error!;
    return const PosicionGps(21.15, -100.93, precision: 5);
  }

  @override
  Stream<PosicionGps> flujo({int metros = 25}) {
    if (error != null) return Stream.error(error!);
    return controlador.stream;
  }
}

class FakeReparto implements RepartoRepositorio {
  final List<ServicioRuta> servicios = [];
  final List<(String, double, double)> ubicaciones = [];
  bool? ultimaDisponibilidad;
  Object? errorUbicacion;

  @override
  Future<List<ServicioRuta>> misServicios({bool incluirTerminados = false}) async =>
      servicios.where((s) => incluirTerminados || s.fase != FaseServicio.terminado).toList();

  @override
  Future<Seguimiento> seguimiento(String pedidoId) async =>
      Seguimiento(pedidoId: pedidoId, estado: EstadoPedido.recibido, enRuta: false);

  @override
  Future<void> registrarUbicacion(String pedidoId, double latitud, double longitud, {double? precision}) async {
    if (errorUbicacion != null) throw errorUbicacion!;
    ubicaciones.add((pedidoId, latitud, longitud));
  }

  @override
  Future<void> cambiarDisponibilidad(bool disponible, {String? usuarioId}) async => ultimaDisponibilidad = disponible;

  @override
  Future<List<ResumenRepartidor>> repartidores() async => const [];

  @override
  Future<void> asignarRepartidor(String pedidoId, String? repartidorId) async {}

  @override
  Future<void> tomarPedido(String pedidoId) async {}

  @override
  Future<void> reprogramarRecoleccion(String pedidoId, DateTime fecha) async {}
}


/// Cuentas guardadas en memoria (sin tokens reales).
class FakeCuentas implements CuentasRepositorio {
  FakeCuentas(this.auth);
  final FakeAuth auth;
  final Map<String, CuentaGuardada> guardadas = {};
  final Set<String> expiradas = {};

  @override
  Future<List<CuentaGuardada>> listar() async => guardadas.values.toList();

  @override
  Future<void> recordar(Perfil perfil) async {
    guardadas[perfil.id] = CuentaGuardada(
      usuarioId: perfil.id,
      nombre: perfil.nombreCompleto,
      correo: perfil.correo,
      nivel: perfil.nivel,
      rol: perfil.rol.nombre,
    );
  }

  @override
  Future<void> olvidar(String usuarioId) async => guardadas.remove(usuarioId);

  @override
  Future<void> cambiarA(String usuarioId) async {
    if (!guardadas.containsKey(usuarioId)) throw const ErrorApp('No guardada');
    if (expiradas.contains(usuarioId)) {
      guardadas.remove(usuarioId);
      throw const ErrorApp('La sesión expiró.');
    }
    auth.abrirComo(usuarioId);
  }
}
