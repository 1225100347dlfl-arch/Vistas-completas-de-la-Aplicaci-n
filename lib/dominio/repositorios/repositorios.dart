import 'dart:typed_data';

import '../entidades/cuenta_guardada.dart';
import '../entidades/evidencia.dart';
import '../entidades/agenda_satisfaccion.dart';
import '../entidades/cotizacion.dart';
import '../entidades/direccion.dart';
import '../entidades/pago.dart';
import '../entidades/pedido.dart';
import '../entidades/perfil.dart';
import '../entidades/reparto.dart';
import '../entidades/servicio.dart';
import '../entidades/varios.dart';
import '../reglas/borrador_pedido.dart';
import '../reglas/estados_pedido.dart';
import '../reglas/nivel_rol.dart';

/// Contratos de acceso a datos. La capa "datos" los implementa con Supabase;
/// las pruebas los implementan con versiones en memoria.

/// Eventos de autenticación que escucha [SesionControlador].
enum EventoSesion { inicio, cierre, recuperacion, actualizado }

/// Contrato de autenticación: iniciar sesión, registrarse, recuperar contraseña y cerrar sesión.
abstract class AuthRepositorio {
  String? get usuarioId;
  Stream<EventoSesion> get eventos;

  Future<void> iniciarSesion({required String correo, required String contrasena});

  /// Devuelve true si la sesión quedó abierta (sin confirmación por correo).
  Future<bool> registrar({
    required String nombre,
    required String apellidos,
    required String correo,
    required String telefono,
    required String contrasena,

    /// Repartidor o administrador quedan como solicitud; la cuenta entra
    /// como Cliente hasta que administración la apruebe.
    NivelRol rolSolicitado = NivelRol.cliente,
  });

  Future<void> recuperarContrasena(String correo);
  Future<void> cambiarContrasena(String nueva);
  Future<void> cerrarSesion();
}

/// Cuentas guardadas en el teléfono para cambiar de usuario con un toque.
abstract class CuentasRepositorio {
  Future<List<CuentaGuardada>> listar();

  /// Guarda o actualiza la cuenta con la sesión abierta en este momento.
  Future<void> recordar(Perfil perfil);

  /// Quita la cuenta del teléfono (no la borra de LavaYa).
  Future<void> olvidar(String usuarioId);

  /// Abre la sesión de otra cuenta guardada sin pedir contraseña. Si su
  /// sesión ya expiró, la quita, regresa a la cuenta anterior y lanza un
  /// error pidiendo volver a entrar con contraseña.
  Future<void> cambiarA(String usuarioId);
}

/// Contrato para leer y editar perfiles de usuario.
abstract class PerfilesRepositorio {
  Future<Perfil?> miPerfil();
  Future<List<Perfil>> listar({String? busqueda, int? rolId, bool? activos, NivelRol? nivel});
  Future<Perfil> obtener(String id);
  Future<void> actualizarMiPerfil({required String nombre, required String apellidos, String? telefono});
  Future<void> adminActualizar({
    required String id,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
    required bool activo,
  });
  Future<String> adminCrear({
    required String correo,
    required String contrasenaTemporal,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
  });
  Future<void> adminCambiarCorreo({required String id, required String correo});

  /// Solicitudes de rol pendientes (solo administración).
  Future<List<SolicitudRol>> solicitudes();
  Future<void> resolverSolicitud(String usuarioId, {required bool aprobar});
}

/// Contrato para administrar roles y sus permisos.
abstract class RolesRepositorio {
  Future<List<Rol>> listar({bool conConteo = true});
  Future<void> crear({required String nombre, String? descripcion, required NivelRol nivel, bool activo = true});
  Future<void> actualizar({required int id, required String nombre, String? descripcion, required bool activo});
  Future<void> eliminar(int id);
}

/// Contrato del catálogo de servicios.
abstract class ServiciosRepositorio {
  Future<List<Servicio>> listar({bool soloActivos = false});
  Future<void> guardar(Servicio servicio, {String? id});
}

/// Contrato de las direcciones guardadas del cliente.
abstract class DireccionesRepositorio {
  Future<List<Direccion>> mias();
  Future<Direccion> guardar(Direccion d, {String? id});
  Future<void> desactivar(String id);
}

/// Filtros de la lista de pedidos: estado, cliente, fechas y texto de búsqueda.
class FiltroPedidos {
  const FiltroPedidos({
    this.estados,
    this.desde,
    this.hasta,
    this.soloMios = false,
    this.asignadosA,
    this.sinAsignar = false,
    this.clienteId,
    this.limite = 200,
  });

  final List<EstadoPedido>? estados;
  final DateTime? desde;
  final DateTime? hasta;

  /// Pedidos del cliente que consulta (la RLS ya lo garantiza para clientes).
  final bool soloMios;
  final String? asignadosA;
  final bool sinAsignar;
  final String? clienteId;
  final int limite;

  @override
  bool operator ==(Object other) =>
      other is FiltroPedidos &&
      _listasIguales(other.estados, estados) &&
      other.desde == desde &&
      other.hasta == hasta &&
      other.soloMios == soloMios &&
      other.asignadosA == asignadosA &&
      other.sinAsignar == sinAsignar &&
      other.clienteId == clienteId &&
      other.limite == limite;

  @override
  int get hashCode => Object.hash(
      estados == null ? null : Object.hashAll(estados!), desde, hasta, soloMios, asignadosA, sinAsignar, clienteId, limite);

  static bool _listasIguales(List<EstadoPedido>? a, List<EstadoPedido>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Contrato de pedidos: crear, consultar, filtrar y cambiar estado.
abstract class PedidosRepositorio {
  Future<List<Pedido>> listar(FiltroPedidos filtro);
  Future<Pedido> obtener(String id);

  Future<String> crearBorrador({
    String? comentarios,
    DateTime? fechaDeseada,
    bool requiereEntrega = false,
    String? direccionId,
    String metodoPago = 'efectivo',
    DateTime? fechaRecoleccion,
    String? notasRepartidor,
  });
  Future<void> actualizarBorrador(
    String id, {
    String? comentarios,
    DateTime? fechaDeseada,
    required bool requiereEntrega,
    String? direccionId,
    String metodoPago = 'efectivo',
    DateTime? fechaRecoleccion,
    String? notasRepartidor,
  });

  /// Deja en la base exactamente las líneas indicadas. Devuelve las líneas con
  /// su id de servidor.
  Future<List<LineaBorrador>> sincronizarDetalles(String pedidoId, List<LineaBorrador> lineas);
  Future<void> eliminarBorrador(String id);
  Future<void> enviar(String id);

  Future<void> cambiarEstado(String id, EstadoPedido nuevo, {String? comentario});
  Future<void> cancelar(String id, String motivo);
  Future<void> asignarPrioridad(String id, Prioridad prioridad);
  Future<void> asignarEmpleado(String id, String? empleadoId);
  Future<void> confirmarFecha(String id, DateTime fecha);

  /// Devuelve el id del nuevo borrador y los servicios que se omitieron.
  Future<({String pedidoId, List<String> omitidos})> repetir(String id);
  Future<void> calificar(String id, int estrellas, String? comentario);
  Future<Calificacion?> calificacion(String id);

  Future<List<CambioHistorial>> historial(String id);
  Future<List<ComentarioPedido>> comentarios(String id);
  Future<void> comentar(String id, String mensaje, {bool importante = false});

  Future<EstimacionEntrega> estimar(List<LineaBorrador> lineas);
  Future<EstimacionEntrega> estimarPedido(String id);
}

/// Contrato de cotizaciones de un pedido.
abstract class CotizacionesRepositorio {
  Future<List<Cotizacion>> listar({EstadoCotizacion? estado});
  Future<List<Cotizacion>> dePedido(String pedidoId);

  /// [precios]: id de detalle → precio unitario.
  Future<void> crear(String pedidoId, Map<String, double> precios, String? observaciones);
  Future<void> responder(String cotizacionId, {required bool aceptar, String? comentario});
}

/// Pagos. Ningún pago se marca confirmado sin que una persona del personal
/// lo verifique (o, en el futuro, el webhook de un procesador real).
abstract class PagosRepositorio {
  Future<List<MetodoPago>> metodos({bool soloActivos = true});
  Future<void> actualizarMetodo(String clave, {required String nombre, required String descripcion, required bool activo});
  Future<void> cambiarMetodo(String pedidoId, String clave);

  /// El cliente informa una transferencia (queda por verificar).
  Future<void> informar(String pedidoId, {required String referencia, required double monto, String? comprobante});

  /// El personal registra un pago recibido (efectivo, terminal, transferencia verificada).
  Future<void> registrar(String pedidoId, {required String metodo, required double monto, String? referencia});
  Future<void> confirmar(String pagoId);

  /// Crea la orden en PayPal por el saldo del pedido y devuelve la URL
  /// de pago. El monto lo calcula el servidor, nunca la app.
  Future<Uri> iniciarPagoEnLinea(String pedidoId);
  Future<void> rechazar(String pagoId, String motivo);
  Future<List<Pago>> porVerificar();
  Future<List<Map<String, dynamic>>> reportePorMetodo(DateTime desde, DateTime hasta);
}

/// Fotos de evidencia del reparto y comprobantes de transferencia
/// (bucket privado "evidencias").
abstract class EvidenciasRepositorio {
  Future<List<EvidenciaReparto>> dePedido(String pedidoId);

  /// Sube la foto y devuelve su ruta. [tipo]: recoleccion, entrega o comprobante.
  Future<String> subirFoto(String pedidoId, String tipo, Uint8List bytes, {String extension = 'jpg'});

  Future<void> registrar({
    required String pedidoId,
    required TipoEvidencia tipo,
    required String fotoRuta,
    String? recibio,
    int? prendas,
    String? nota,
    double? latitud,
    double? longitud,
    double? precision,
    String? codigo,
  });

  /// URL temporal para ver una foto privada.
  Future<String> urlFoto(String ruta);

  /// Código de 4 dígitos que el cliente dicta al repartidor (solo el
  /// cliente dueño lo puede leer). Null si el pedido no va en camino.
  Future<String?> codigoEntrega(String pedidoId);
}

/// Contrato para subir, listar y descargar archivos de un pedido.
abstract class ArchivosRepositorio {
  Future<List<ArchivoPedido>> dePedido(String pedidoId);
  Future<ArchivoPedido> subir({
    required String pedidoId,
    required String nombre,
    required Uint8List bytes,
    required String mime,
  });
  Future<String> urlDescarga(String ruta);
  Future<void> eliminar(ArchivoPedido archivo);
}

/// Contrato de notificaciones dentro de la app y registro de dispositivos para push.
abstract class NotificacionesRepositorio {
  /// Lista en tiempo real de las notificaciones del usuario (más recientes primero).
  Stream<List<Notificacion>> observar(String usuarioId);
  Future<void> marcarLeidas([List<String>? ids]);
  Future<void> registrarDispositivo(String token, String plataforma);
  Future<void> desactivarDispositivo(String token);
}

/// Filtros de un reporte: periodo, estado, cliente, servicio y método de pago.
class FiltroReporte {
  const FiltroReporte({required this.desde, required this.hasta, this.estado, this.clienteId, this.servicioId});
  final DateTime desde;
  final DateTime hasta;
  final EstadoPedido? estado;
  final String? clienteId;
  final String? servicioId;
}

/// Contrato para obtener los reportes del negocio.
abstract class ReportesRepositorio {
  Future<ResumenDashboard> resumenDashboard();
  Future<Map<String, dynamic>> reporte(FiltroReporte filtro);
  Future<List<Actividad>> actividad({int limite = 60, String? tipo});
  Future<ConfiguracionSistema> configuracion();
  Future<void> guardarConfiguracion(String clave, Object valor);
  Future<Agenda> agenda(DateTime desde, {int dias = 14});
  Future<Satisfaccion> satisfaccion(DateTime desde, DateTime hasta);

  /// Calificaciones recientes con el número de pedido (personal).
  Future<List<CalificacionListada>> calificaciones({int limite = 100});
}

/// Recolección y entrega a domicilio.
abstract class RepartoRepositorio {
  /// Servicios asignados al repartidor que consulta.
  Future<List<ServicioRuta>> misServicios({bool incluirTerminados = false});

  /// Posición del repartidor y datos de contacto, solo mientras el pedido
  /// está en ruta (la base lo garantiza).
  Future<Seguimiento> seguimiento(String pedidoId);
  Future<void> registrarUbicacion(String pedidoId, double latitud, double longitud, {double? precision});
  Future<void> cambiarDisponibilidad(bool disponible, {String? usuarioId});
  Future<List<ResumenRepartidor>> repartidores();
  Future<void> asignarRepartidor(String pedidoId, String? repartidorId);
  Future<void> tomarPedido(String pedidoId);
  Future<void> reprogramarRecoleccion(String pedidoId, DateTime fecha);
}

/// Avisos de cambios en tiempo real (Supabase Realtime). Se usan para
/// refrescar listas cuando otra persona o dispositivo cambia algo.
abstract class TiempoReal {
  Stream<void> cambios(String tabla, {String? columna, String? valor});
}
