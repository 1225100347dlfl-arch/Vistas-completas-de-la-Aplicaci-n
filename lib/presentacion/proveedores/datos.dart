import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../dominio/reglas/tendencia.dart';
import '../../dominio/entidades/agenda_satisfaccion.dart';
import '../../dominio/entidades/evidencia.dart';
import '../../dominio/entidades/cotizacion.dart';
import '../../dominio/entidades/direccion.dart';
import '../../dominio/entidades/pago.dart';
import '../../dominio/entidades/pedido.dart';
import '../../dominio/entidades/perfil.dart';
import '../../dominio/entidades/reparto.dart';
import '../../dominio/entidades/servicio.dart';
import '../../dominio/entidades/varios.dart';
import '../../dominio/reglas/estados_pedido.dart';
import '../../dominio/reglas/nivel_rol.dart';
import '../../dominio/repositorios/repositorios.dart';
import 'base.dart';
import 'sesion.dart';

// ---------------------------------------------------------------------
// Catálogos
// ---------------------------------------------------------------------
/// Servicios del catálogo; el parámetro indica si solo se listan los activos.
final serviciosProvider = FutureProvider.autoDispose.family<List<Servicio>, bool>((ref, soloActivos) async {
  refrescarConCambios(ref, const ['servicios']);
  return ref.watch(serviciosRepoProvider).listar(soloActivos: soloActivos);
});

/// Roles disponibles.
final rolesProvider = FutureProvider.autoDispose<List<Rol>>((ref) async {
  return ref.watch(rolesRepoProvider).listar();
});

/// Filtros de la lista de usuarios: texto, rol y si están activos.
typedef FiltroUsuarios = ({String busqueda, int? rolId, bool? activos});

/// Usuarios que cumplen un [FiltroUsuarios].
final usuariosProvider = FutureProvider.autoDispose.family<List<Perfil>, FiltroUsuarios>((ref, f) async {
  return ref.watch(perfilesRepoProvider).listar(busqueda: f.busqueda, rolId: f.rolId, activos: f.activos);
});

/// Perfil de un usuario por su id.
final usuarioProvider = FutureProvider.autoDispose.family<Perfil, String>((ref, id) async {
  return ref.watch(perfilesRepoProvider).obtener(id);
});

/// Personal que puede recibir pedidos (empleados y administradores activos).
final personalProvider = FutureProvider.autoDispose<List<Perfil>>((ref) async {
  final repo = ref.watch(perfilesRepoProvider);
  final empleados = await repo.listar(nivel: NivelRol.empleado, activos: true);
  final admins = await repo.listar(nivel: NivelRol.administrador, activos: true);
  return [...empleados, ...admins];
});

/// Lista de clientes (para el personal).
final clientesProvider = FutureProvider.autoDispose<List<Perfil>>((ref) async {
  return ref.watch(perfilesRepoProvider).listar(nivel: NivelRol.cliente);
});

/// Direcciones del cliente actual.
final direccionesProvider = FutureProvider.autoDispose<List<Direccion>>((ref) async {
  return ref.watch(direccionesRepoProvider).mias();
});

/// Métodos de pago; el parámetro indica si solo se listan los activos.
final metodosPagoProvider = FutureProvider.autoDispose.family<List<MetodoPago>, bool>((ref, soloActivos) async {
  return ref.watch(pagosRepoProvider).metodos(soloActivos: soloActivos);
});

/// Transferencias informadas por clientes que el personal debe verificar.
final pagosPorVerificarProvider = FutureProvider.autoDispose<List<Pago>>((ref) async {
  refrescarConCambios(ref, const ['pagos']);
  return ref.watch(pagosRepoProvider).porVerificar();
});

/// Agenda de entregas a partir de una fecha (14 días), en tiempo real.
final agendaProvider = FutureProvider.autoDispose.family<Agenda, DateTime>((ref, desde) async {
  refrescarConCambios(ref, const ['pedidos']);
  return ref.watch(reportesRepoProvider).agenda(desde);
});

/// Pedidos de los últimos 14 días para la tendencia semanal (solo administración).
final tendenciaPedidosProvider = FutureProvider.autoDispose<TendenciaSemanal>((ref) async {
  refrescarConCambios(ref, const ['pedidos']);
  final hoy = DateTime.now();
  final fin = DateTime(hoy.year, hoy.month, hoy.day);
  final datos = await ref
      .watch(reportesRepoProvider)
      .reporte(FiltroReporte(desde: fin.subtract(const Duration(days: 13)), hasta: fin));
  return tendenciaSemanal(porDiaDesdeReporte(datos['por_dia']), hoy);
});

/// Satisfacción de los últimos 30 días (dashboard de administración).
final satisfaccion30Provider = FutureProvider.autoDispose<Satisfaccion>((ref) async {
  final hoy = DateTime.now();
  final fin = DateTime(hoy.year, hoy.month, hoy.day);
  return ref.watch(reportesRepoProvider).satisfaccion(fin.subtract(const Duration(days: 30)), fin);
});

/// Configuración general del negocio.
final configuracionProvider = FutureProvider.autoDispose<ConfiguracionSistema>((ref) async {
  return ref.watch(reportesRepoProvider).configuracion();
});

// ---------------------------------------------------------------------
// Pedidos (con actualización en tiempo real)
// ---------------------------------------------------------------------
/// Pedidos que cumplen un [FiltroPedidos].
final pedidosProvider = FutureProvider.autoDispose.family<List<Pedido>, FiltroPedidos>((ref, filtro) async {
  refrescarConCambios(ref, const ['pedidos']);
  return ref.watch(pedidosRepoProvider).listar(filtro);
});

/// Un pedido por su id.
final pedidoProvider = FutureProvider.autoDispose.family<Pedido, String>((ref, id) async {
  refrescarConCambios(ref, const ['pedidos'], columna: 'id', valor: id);
  refrescarConCambios(ref, const ['detalles_pedido'], columna: 'pedido_id', valor: id);
  refrescarConCambios(ref, const ['pagos'], columna: 'pedido_id', valor: id);
  return ref.watch(pedidosRepoProvider).obtener(id);
});

/// Historial de cambios de un pedido.
final historialProvider = FutureProvider.autoDispose.family<List<CambioHistorial>, String>((ref, id) async {
  refrescarConCambios(ref, const ['historial_pedidos'], columna: 'pedido_id', valor: id);
  return ref.watch(pedidosRepoProvider).historial(id);
});

/// Comentarios de un pedido.
final comentariosProvider = FutureProvider.autoDispose.family<List<ComentarioPedido>, String>((ref, id) async {
  refrescarConCambios(ref, const ['comentarios_pedido'], columna: 'pedido_id', valor: id);
  return ref.watch(pedidosRepoProvider).comentarios(id);
});

/// Archivos adjuntos de un pedido.
final archivosProvider = FutureProvider.autoDispose.family<List<ArchivoPedido>, String>((ref, id) async {
  refrescarConCambios(ref, const ['archivos'], columna: 'pedido_id', valor: id);
  return ref.watch(archivosRepoProvider).dePedido(id);
});

/// Cotizaciones de un pedido.
final cotizacionesPedidoProvider = FutureProvider.autoDispose.family<List<Cotizacion>, String>((ref, id) async {
  refrescarConCambios(ref, const ['cotizaciones'], columna: 'pedido_id', valor: id);
  return ref.watch(cotizacionesRepoProvider).dePedido(id);
});

/// Calificación de un pedido, o `null` si aún no se califica.
final calificacionProvider = FutureProvider.autoDispose.family<Calificacion?, String>((ref, id) async {
  return ref.watch(pedidosRepoProvider).calificacion(id);
});

/// Fecha estimada de entrega de un pedido.
final estimacionPedidoProvider = FutureProvider.autoDispose.family<EstimacionEntrega, String>((ref, id) async {
  return ref.watch(pedidosRepoProvider).estimarPedido(id);
});

/// Cotizaciones filtradas por estado (todas si es `null`).
final cotizacionesProvider = FutureProvider.autoDispose.family<List<Cotizacion>, EstadoCotizacion?>((ref, estado) async {
  refrescarConCambios(ref, const ['cotizaciones']);
  return ref.watch(cotizacionesRepoProvider).listar(estado: estado);
});

// ---------------------------------------------------------------------
// Dashboard, actividad y notificaciones
// ---------------------------------------------------------------------
/// Números del panel de inicio según el rol.
final resumenDashboardProvider = FutureProvider.autoDispose<ResumenDashboard>((ref) async {
  refrescarConCambios(ref, const ['pedidos', 'cotizaciones', 'notificaciones']);
  return ref.watch(reportesRepoProvider).resumenDashboard();
});

/// Eventos del centro de actividad, opcionalmente de un solo tipo.
final actividadProvider = FutureProvider.autoDispose.family<List<Actividad>, String?>((ref, tipo) async {
  refrescarConCambios(ref, const ['actividad']);
  return ref.watch(reportesRepoProvider).actividad(tipo: tipo);
});

/// Notificaciones del usuario en tiempo real (sincronizadas entre dispositivos).
final notificacionesProvider = StreamProvider<List<Notificacion>>((ref) {
  final uid = ref.watch(sesionProvider.select((s) => s.estado == EstadoSesion.autenticado ? s.usuarioId : null));
  if (uid == null) return Stream.value(const <Notificacion>[]);
  return ref.watch(notificacionesRepoProvider).observar(uid);
});

/// Cantidad de notificaciones sin leer.
final noLeidasProvider = Provider<int>((ref) {
  final lista = ref.watch(notificacionesProvider).maybeWhen(data: (l) => l, orElse: () => const <Notificacion>[]);
  return lista.where((n) => !n.leida).length;
});

// ---------------------------------------------------------------------
// Recolección y entrega a domicilio
// ---------------------------------------------------------------------

/// Servicios del repartidor (activos, o también los terminados del último mes).
final misServiciosProvider = FutureProvider.autoDispose.family<List<ServicioRuta>, bool>((ref, incluirTerminados) async {
  refrescarConCambios(ref, const ['pedidos']);
  return ref.watch(repartoRepoProvider).misServicios(incluirTerminados: incluirTerminados);
});

/// Seguimiento de un pedido: se refresca con cada posición nueva del repartidor.
final seguimientoProvider = FutureProvider.autoDispose.family<Seguimiento, String>((ref, pedidoId) async {
  refrescarConCambios(ref, const ['ubicaciones_repartidor'], columna: 'pedido_id', valor: pedidoId);
  refrescarConCambios(ref, const ['pedidos'], columna: 'id', valor: pedidoId);
  return ref.watch(repartoRepoProvider).seguimiento(pedidoId);
});

/// Resumen de repartidores para administración.
final repartidoresProvider = FutureProvider.autoDispose<List<ResumenRepartidor>>((ref) async {
  refrescarConCambios(ref, const ['pedidos']);
  return ref.watch(repartoRepoProvider).repartidores();
});

/// Calificaciones de los clientes para el personal.
final calificacionesProvider = FutureProvider.autoDispose<List<CalificacionListada>>((ref) async {
  refrescarConCambios(ref, const ['calificaciones']);
  return ref.watch(reportesRepoProvider).calificaciones();
});

/// Pedidos del cliente que siguen en curso (para el inicio y el seguimiento).
final pedidosActivosClienteProvider = FutureProvider.autoDispose<List<Pedido>>((ref) async {
  refrescarConCambios(ref, const ['pedidos']);
  final lista = await ref.watch(pedidosRepoProvider).listar(const FiltroPedidos(soloMios: true, limite: 50));
  return lista.where((p) => p.estado.activo).toList();
});

/// Solicitudes para ser repartidor o administrador (solo administración).
final solicitudesRolProvider = FutureProvider.autoDispose<List<SolicitudRol>>((ref) async {
  refrescarConCambios(ref, const ['notificaciones']);
  return ref.watch(perfilesRepoProvider).solicitudes();
});

/// Evidencias de recolección y entrega de un pedido (se refresca en vivo).
final evidenciasProvider = FutureProvider.autoDispose.family<List<EvidenciaReparto>, String>((ref, pedidoId) async {
  refrescarConCambios(ref, const ['evidencias_reparto'], columna: 'pedido_id', valor: pedidoId);
  return ref.watch(evidenciasRepoProvider).dePedido(pedidoId);
});

/// Código de entrega que ve el cliente mientras su pedido va en camino.
final codigoEntregaProvider = FutureProvider.autoDispose.family<String?, String>((ref, pedidoId) async {
  return ref.watch(evidenciasRepoProvider).codigoEntrega(pedidoId);
});

/// URL temporal de una foto privada (evidencia o comprobante).
final urlFotoProvider = FutureProvider.autoDispose.family<String, String>((ref, ruta) async {
  return ref.watch(evidenciasRepoProvider).urlFoto(ruta);
});
