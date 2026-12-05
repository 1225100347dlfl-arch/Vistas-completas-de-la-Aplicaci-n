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
enum EventoSesion {
  /// Se inició sesión.
  inicio,
  /// Se cerró la sesión.
  cierre,
  /// Se abrió un enlace de recuperación de contraseña.
  recuperacion,
  /// Cambiaron los datos de la persona usuaria.
  actualizado,
}

/// Contrato de autenticación: iniciar sesión, registrarse, recuperar contraseña y cerrar sesión.
abstract class AuthRepositorio {
  /// Identificador de usuario.
  String? get usuarioId;
  /// Eventos.
  Stream<EventoSesion> get eventos;

  /// Inicia sesión con correo y contraseña.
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

  /// Envía al [correo] el enlace para restablecer la contraseña.
  Future<void> recuperarContrasena(String correo);
  /// Cambia la contraseña de la sesión actual por [nueva].
  Future<void> cambiarContrasena(String nueva);
  /// Cierra la sesión y revoca su token.
  Future<void> cerrarSesion();
}

/// Cuentas guardadas en el teléfono para cambiar de usuario con un toque.
abstract class CuentasRepositorio {
  /// Lista las cuentas guardadas en el teléfono, de la usada más recientemente a la más antigua.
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
  /// Perfil de la persona con sesión abierta, o `null` si no hay sesión.
  Future<Perfil?> miPerfil();
  /// Lista los perfiles que coinciden con la [busqueda], el rol, el [nivel] y si están [activos].
  Future<List<Perfil>> listar({String? busqueda, int? rolId, bool? activos, NivelRol? nivel});
  /// Obtiene el perfil con el [id] indicado.
  Future<Perfil> obtener(String id);
  /// Actualiza el nombre, los apellidos y el teléfono de la persona con sesión abierta.
  Future<void> actualizarMiPerfil({required String nombre, required String apellidos, String? telefono});
  /// Actualiza los datos y el rol de otro usuario. Solo administración (lo valida la base de datos).
  Future<void> adminActualizar({
    required String id,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
    required bool activo,
  });
  /// Crea una cuenta de personal (por ejemplo, un repartidor) mediante la Edge Function de administración. Devuelve su id.
  Future<String> adminCrear({
    required String correo,
    required String contrasenaTemporal,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
  });
  /// Cambia el correo de inicio de sesión de otro usuario. Solo administración.
  Future<void> adminCambiarCorreo({required String id, required String correo});

  /// Solicitudes de rol pendientes (solo administración).
  Future<List<SolicitudRol>> solicitudes();
  /// Aprueba o rechaza la solicitud de rol del usuario y le envía un aviso.
  Future<void> resolverSolicitud(String usuarioId, {required bool aprobar});
}

/// Contrato para administrar roles y sus permisos.
abstract class RolesRepositorio {
  /// Lista los roles; con [conConteo] incluye cuántos usuarios tiene cada uno.
  Future<List<Rol>> listar({bool conConteo = true});
  /// Crea un rol personalizado con su [nivel] de permisos.
  Future<void> crear({required String nombre, String? descripcion, required NivelRol nivel, bool activo = true});
  /// Actualiza el nombre, la descripción y si el rol está activo.
  Future<void> actualizar({required int id, required String nombre, String? descripcion, required bool activo});
  /// Elimina un rol personalizado que no tenga usuarios asignados.
  Future<void> eliminar(int id);
}

/// Contrato del catálogo de servicios.
abstract class ServiciosRepositorio {
  /// Lista los servicios del catálogo; con [soloActivos] omite los desactivados.
  Future<List<Servicio>> listar({bool soloActivos = false});
  /// Crea un servicio nuevo o, si se pasa [id], actualiza el existente.
  Future<void> guardar(Servicio servicio, {String? id});
}

/// Contrato de las direcciones guardadas del cliente.
abstract class DireccionesRepositorio {
  /// Direcciones activas de la persona con sesión abierta.
  Future<List<Direccion>> mias();
  /// Crea una dirección nueva o, si se pasa [id], actualiza la existente. Devuelve la dirección guardada.
  Future<Direccion> guardar(Direccion d, {String? id});
  /// Da de baja la dirección (baja lógica: se conserva en los pedidos anteriores).
  Future<void> desactivar(String id);
}

/// Filtros de la lista de pedidos: estado, cliente, fechas y texto de búsqueda.
class FiltroPedidos {
  /// Crea una instancia de [FiltroPedidos].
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

  /// Estados.
  final List<EstadoPedido>? estados;
  /// Fecha inicial del periodo.
  final DateTime? desde;
  /// Fecha final del periodo.
  final DateTime? hasta;

  /// Pedidos del cliente que consulta (la RLS ya lo garantiza para clientes).
  final bool soloMios;
  /// Asignados a.
  final String? asignadosA;
  /// Indica si está sin asignar.
  final bool sinAsignar;
  /// Identificador de cliente.
  final String? clienteId;
  /// Limite.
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
  /// Lista los pedidos que cumplen el [filtro]. La RLS limita los resultados a lo que la persona puede ver.
  Future<List<Pedido>> listar(FiltroPedidos filtro);
  /// Obtiene el pedido con el [id] indicado, con sus detalles y pagos.
  Future<Pedido> obtener(String id);

  /// Crea un pedido en borrador con los datos del asistente. Devuelve su id.
  Future<String> crearBorrador({
    String? comentarios,
    DateTime? fechaDeseada,
    bool requiereEntrega = false,
    String? direccionId,
    String metodoPago = 'efectivo',
    DateTime? fechaRecoleccion,
    String? notasRepartidor,
  });
  /// Guarda los cambios del borrador.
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
  /// Elimina un borrador que todavía no se envía.
  Future<void> eliminarBorrador(String id);
  /// Envía el borrador para que la lavandería lo revise y lo cotice.
  Future<void> enviar(String id);

  /// Cambia el estado del pedido. La base de datos valida la transición y, para el repartidor, la evidencia.
  Future<void> cambiarEstado(String id, EstadoPedido nuevo, {String? comentario});
  /// Cancela el pedido y guarda el [motivo].
  Future<void> cancelar(String id, String motivo);
  /// Asigna la [prioridad] de producción del pedido.
  Future<void> asignarPrioridad(String id, Prioridad prioridad);
  /// Asigna el empleado responsable del pedido (o lo quita con `null`).
  Future<void> asignarEmpleado(String id, String? empleadoId);
  /// Confirma la fecha de entrega comprometida.
  Future<void> confirmarFecha(String id, DateTime fecha);

  /// Devuelve el id del nuevo borrador y los servicios que se omitieron.
  Future<({String pedidoId, List<String> omitidos})> repetir(String id);
  /// Califica un pedido entregado con [estrellas] de 1 a 5 y un [comentario] opcional.
  Future<void> calificar(String id, int estrellas, String? comentario);
  /// Calificación del pedido, o `null` si todavía no se califica.
  Future<Calificacion?> calificacion(String id);

  /// Cambios de estado del pedido, del más reciente al más antiguo.
  Future<List<CambioHistorial>> historial(String id);
  /// Comentarios del pedido que la persona puede ver.
  Future<List<ComentarioPedido>> comentarios(String id);
  /// Agrega un comentario al pedido; con [importante] se resalta para el personal.
  Future<void> comentar(String id, String mensaje, {bool importante = false});

  /// Estima la fecha de entrega según las [lineas] del borrador y la carga de la lavandería.
  Future<EstimacionEntrega> estimar(List<LineaBorrador> lineas);
  /// Estima la fecha de entrega de un pedido ya creado.
  Future<EstimacionEntrega> estimarPedido(String id);
}

/// Contrato de cotizaciones de un pedido.
abstract class CotizacionesRepositorio {
  /// Lista las cotizaciones, opcionalmente solo las que tienen el [estado] indicado.
  Future<List<Cotizacion>> listar({EstadoCotizacion? estado});
  /// Cotizaciones (versiones) del pedido indicado.
  Future<List<Cotizacion>> dePedido(String pedidoId);

  /// [precios]: id de detalle → precio unitario.
  Future<void> crear(String pedidoId, Map<String, double> precios, String? observaciones);
  /// Acepta o rechaza la cotización (según [aceptar]) con un [comentario] opcional.
  Future<void> responder(String cotizacionId, {required bool aceptar, String? comentario});
}

/// Pagos. Ningún pago se marca confirmado sin que una persona del personal
/// lo verifique (o, en el futuro, el webhook de un procesador real).
abstract class PagosRepositorio {
  /// Métodos de pago; con [soloActivos] omite los desactivados.
  Future<List<MetodoPago>> metodos({bool soloActivos = true});
  /// Actualiza el nombre, la descripción y si el método de pago está activo.
  Future<void> actualizarMetodo(String clave, {required String nombre, required String descripcion, required bool activo});
  /// Cambia el método de pago elegido para el pedido.
  Future<void> cambiarMetodo(String pedidoId, String clave);

  /// El cliente informa una transferencia (queda por verificar).
  Future<void> informar(String pedidoId, {required String referencia, required double monto, String? comprobante});

  /// El personal registra un pago recibido (efectivo, terminal, transferencia verificada).
  Future<void> registrar(String pedidoId, {required String metodo, required double monto, String? referencia});
  /// Confirma un pago informado por el cliente. Solo el personal puede hacerlo.
  Future<void> confirmar(String pagoId);

  /// Crea la orden en PayPal por el saldo del pedido y devuelve la URL
  /// de pago. El monto lo calcula el servidor, nunca la app.
  Future<Uri> iniciarPagoEnLinea(String pedidoId);
  /// Rechaza un pago informado y guarda el [motivo] para el cliente.
  Future<void> rechazar(String pagoId, String motivo);
  /// Pagos informados por los clientes que el personal aún no confirma ni rechaza.
  Future<List<Pago>> porVerificar();
  /// Total cobrado por método de pago entre [desde] y [hasta].
  Future<List<Map<String, dynamic>>> reportePorMetodo(DateTime desde, DateTime hasta);
}

/// Fotos de evidencia del reparto y comprobantes de transferencia
/// (bucket privado "evidencias").
abstract class EvidenciasRepositorio {
  /// Evidencias de recolección y entrega del pedido.
  Future<List<EvidenciaReparto>> dePedido(String pedidoId);

  /// Sube la foto y devuelve su ruta. [tipo]: recoleccion, entrega o comprobante.
  Future<String> subirFoto(String pedidoId, String tipo, Uint8List bytes, {String extension = 'jpg'});

  /// Registra la evidencia de recolección o entrega: foto, quién recibió, prendas, nota, ubicación y, en la entrega, el código del cliente.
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
  /// Archivos adjuntos del pedido.
  Future<List<ArchivoPedido>> dePedido(String pedidoId);
  /// Sube un archivo al pedido en Storage privado y devuelve su registro.
  Future<ArchivoPedido> subir({
    required String pedidoId,
    required String nombre,
    required Uint8List bytes,
    required String mime,
  });
  /// URL firmada y temporal para descargar el archivo guardado en [ruta].
  Future<String> urlDescarga(String ruta);
  /// Elimina el archivo de Storage y su registro.
  Future<void> eliminar(ArchivoPedido archivo);
}

/// Contrato de notificaciones dentro de la app y registro de dispositivos para push.
abstract class NotificacionesRepositorio {
  /// Lista en tiempo real de las notificaciones del usuario (más recientes primero).
  Stream<List<Notificacion>> observar(String usuarioId);
  /// Marca como leídas las notificaciones indicadas, o todas si no se pasan [ids].
  Future<void> marcarLeidas([List<String>? ids]);
  /// Registra el token FCM del dispositivo para recibir notificaciones push.
  Future<void> registrarDispositivo(String token, String plataforma);
  /// Desactiva el token FCM al cerrar sesión.
  Future<void> desactivarDispositivo(String token);
}

/// Filtros de un reporte: periodo, estado, cliente, servicio y método de pago.
class FiltroReporte {
  /// Crea una instancia de [FiltroReporte].
  const FiltroReporte({required this.desde, required this.hasta, this.estado, this.clienteId, this.servicioId});
  /// Fecha inicial del periodo.
  final DateTime desde;
  /// Fecha final del periodo.
  final DateTime hasta;
  /// Estado.
  final EstadoPedido? estado;
  /// Identificador de cliente.
  final String? clienteId;
  /// Identificador de servicio.
  final String? servicioId;
}

/// Contrato para obtener los reportes del negocio.
abstract class ReportesRepositorio {
  /// Números del panel de inicio según el rol de la persona.
  Future<ResumenDashboard> resumenDashboard();
  /// Datos del reporte que cumplen el [filtro]: totales, por estado, por servicio y por cliente.
  Future<Map<String, dynamic>> reporte(FiltroReporte filtro);
  /// Eventos recientes del centro de actividad, opcionalmente de un solo [tipo].
  Future<List<Actividad>> actividad({int limite = 60, String? tipo});
  /// Configuración general del negocio.
  Future<ConfiguracionSistema> configuracion();
  /// Guarda un valor de la configuración general.
  Future<void> guardarConfiguracion(String clave, Object valor);
  /// Agenda de entregas desde [desde] durante los próximos [dias] días.
  Future<Agenda> agenda(DateTime desde, {int dias = 14});
  /// Resumen de calificaciones entre [desde] y [hasta].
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
  /// Guarda la ubicación del repartidor mientras va en ruta con el pedido.
  Future<void> registrarUbicacion(String pedidoId, double latitud, double longitud, {double? precision});
  /// Marca al repartidor como disponible o no disponible.
  Future<void> cambiarDisponibilidad(bool disponible, {String? usuarioId});
  /// Resumen de cada repartidor: estado operativo, servicios del día y ubicación.
  Future<List<ResumenRepartidor>> repartidores();
  /// Asigna el repartidor del pedido (o lo quita con `null`).
  Future<void> asignarRepartidor(String pedidoId, String? repartidorId);
  /// El repartidor toma un pedido sin asignar.
  Future<void> tomarPedido(String pedidoId);
  /// Cambia la fecha de recolección del pedido.
  Future<void> reprogramarRecoleccion(String pedidoId, DateTime fecha);
}

/// Avisos de cambios en tiempo real (Supabase Realtime). Se usan para
/// refrescar listas cuando otra persona o dispositivo cambia algo.
abstract class TiempoReal {
  /// Emite un evento cada vez que cambian filas de [tabla] (Supabase Realtime), opcionalmente filtradas por [columna] = [valor].
  Stream<void> cambios(String tabla, {String? columna, String? valor});
}
