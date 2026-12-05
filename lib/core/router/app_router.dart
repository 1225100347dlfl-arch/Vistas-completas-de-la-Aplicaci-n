import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../dominio/reglas/nivel_rol.dart';
import '../../presentacion/pantallas/actividad/actividad_pantalla.dart';
import '../../presentacion/pantallas/agenda/agenda_pantalla.dart';
import '../../presentacion/pantallas/auth/auth_pantallas.dart';
import '../../presentacion/pantallas/auth/bienvenida_pantalla.dart';
import '../../presentacion/pantallas/calculadora/calculadora_pantalla.dart';
import '../../presentacion/pantallas/catalogo/catalogo_pantallas.dart';
import '../../presentacion/pantallas/configuracion/configuracion_pantalla.dart';
import '../../presentacion/pantallas/cotizaciones/cotizaciones_pantalla.dart';
import '../../presentacion/pantallas/dashboard/dashboard_pantalla.dart';
import '../../presentacion/pantallas/notificaciones/notificaciones_pantalla.dart';
import '../../presentacion/pantallas/pedidos/crear_pedido_pantalla.dart';
import '../../presentacion/pantallas/pedidos/detalle_pedido_pantalla.dart';
import '../../presentacion/pantallas/pedidos/pedidos_pantalla.dart';
import '../../presentacion/pantallas/perfil/perfil_pantallas.dart';
import '../../presentacion/pantallas/reparto/reparto_pantallas.dart';
import '../../presentacion/pantallas/reportes/reportes_pantalla.dart';
import '../../presentacion/pantallas/roles/roles_pantalla.dart';
import '../../presentacion/pantallas/seguimiento/seguimiento_pantalla.dart';
import '../../presentacion/pantallas/servicios/servicios_pantalla.dart';
import '../../presentacion/pantallas/shell/app_shell.dart';
import '../../presentacion/pantallas/splash_pantalla.dart';
import '../../presentacion/pantallas/usuarios/usuarios_pantallas.dart';
import '../../presentacion/proveedores/sesion.dart';

const _rutasPublicas = {'/login', '/registro', '/recuperar', '/bienvenida'};
const _rutasEspeciales = {'/splash', '/nueva-contrasena', '/cuenta-inactiva'};

/// ¿Puede este nivel abrir la ruta? (La base de datos vuelve a validar todo.)
bool rutaPermitida(NivelRol nivel, String ruta) {
  bool empieza(String p) => ruta == p || ruta.startsWith('$p/');
  if (empieza('/servicios')) return nivel.puede(Permiso.gestionarServicios);
  if (empieza('/usuarios')) return nivel.puede(Permiso.gestionarUsuarios);
  if (empieza('/roles')) return nivel.puede(Permiso.gestionarRoles);
  if (empieza('/reportes')) return nivel.puede(Permiso.verReportes);
  if (empieza('/configuracion')) return nivel.puede(Permiso.configurarSistema);
  if (ruta == '/pedidos/nuevo') return nivel.puede(Permiso.crearPedido);
  if (empieza('/perfil/direcciones')) return nivel == NivelRol.cliente;
  if (empieza('/mas')) return nivel.esPersonal;
  if (empieza('/agenda')) return nivel.esPersonal;
  if (empieza('/repartidores')) return nivel.esPersonal;
  if (empieza('/calificaciones')) return nivel.esPersonal;
  if (empieza('/reparto')) return nivel.puede(Permiso.atenderRutas);
  if (ruta == '/seguimiento') return nivel == NivelRol.cliente;
  if (empieza('/seguimiento')) return nivel == NivelRol.cliente || nivel.esPersonal;
  if (empieza('/cotizaciones')) return nivel.puede(Permiso.verCotizaciones);
  if (empieza('/actividad')) return nivel.puede(Permiso.verActividad);
  // El repartidor trabaja con sus servicios (/reparto), no con la lista general.
  if (empieza('/pedidos')) return nivel != NivelRol.repartidor;
  return true;
}

/// Las notificaciones abren /pedidos/<id> o /seguimiento/<id>; para el
/// repartidor se traducen a la pantalla de su servicio.
String? _rutaEquivalente(NivelRol? nivel, String ubicacion) {
  if (nivel != NivelRol.repartidor) return null;
  final m = RegExp(r'^/(?:pedidos|seguimiento)/([0-9a-fA-F-]{36})$').firstMatch(ubicacion);
  return m == null ? null : '/reparto/${m.group(1)}';
}

/// Decide a dónde ir según el [estado] de la sesión, el [nivel] del rol y la
/// [ubicacion] actual. Devuelve `null` si puede quedarse donde está. Es una
/// función pura, así que se prueba sin levantar la app.
///
/// ```dart
/// redirigir(EstadoSesion.sinSesion, null, '/pedidos');              // '/login'
/// redirigir(EstadoSesion.autenticado, NivelRol.cliente, '/login');  // '/inicio'
/// redirigir(EstadoSesion.autenticado, NivelRol.cliente, '/usuarios'); // '/inicio'
/// ```
String? redirigir(EstadoSesion estado, NivelRol? nivel, String ubicacion, {bool bienvenidaPendiente = false}) {
  switch (estado) {
    case EstadoSesion.iniciando:
    case EstadoSesion.error:
      return ubicacion == '/splash' ? null : '/splash';
    case EstadoSesion.sinSesion:
      if (bienvenidaPendiente) return ubicacion == '/bienvenida' ? null : '/bienvenida';
      if (ubicacion == '/bienvenida') return '/login';
      return _rutasPublicas.contains(ubicacion) ? null : '/login';
    case EstadoSesion.recuperacion:
      return ubicacion == '/nueva-contrasena' ? null : '/nueva-contrasena';
    case EstadoSesion.inactivo:
      return ubicacion == '/cuenta-inactiva' ? null : '/cuenta-inactiva';
    case EstadoSesion.autenticado:
      if (_rutasPublicas.contains(ubicacion) || _rutasEspeciales.contains(ubicacion)) return '/inicio';
      final equivalente = _rutaEquivalente(nivel, ubicacion);
      if (equivalente != null) return equivalente;
      if (nivel != null && !rutaPermitida(nivel, ubicacion)) return '/inicio';
      return null;
  }
}

/// Navegador raiz key.
final navegadorRaizKey = GlobalKey<NavigatorState>();

/// Router de la app (GoRouter). Redirige según el estado de la sesión y el rol del usuario.
final routerProvider = Provider<GoRouter>((ref) {
  final sesion = ref.read(sesionProvider);
  final router = GoRouter(
    navigatorKey: navegadorRaizKey,
    initialLocation: '/splash',
    refreshListenable: sesion,
    redirect: (context, state) => redirigir(sesion.estado, sesion.perfil?.nivel, state.matchedLocation,
        bienvenidaPendiente: sesion.bienvenidaPendiente),
    routes: [
      // Enlaces externos (p. ej. io.lavaya.app://pago) sin ruta llegan a "/".
      GoRoute(path: '/', redirect: (_, __) => '/inicio'),
      GoRoute(path: '/splash', builder: (_, __) => const SplashPantalla()),
      GoRoute(path: '/bienvenida', builder: (_, __) => const BienvenidaPantalla()),
      GoRoute(path: '/login', builder: (_, __) => const LoginPantalla()),
      GoRoute(path: '/registro', builder: (_, __) => const RegistroPantalla()),
      GoRoute(path: '/recuperar', builder: (_, __) => const RecuperarPantalla()),
      GoRoute(path: '/nueva-contrasena', builder: (_, __) => const NuevaContrasenaPantalla()),
      GoRoute(path: '/cuenta-inactiva', builder: (_, __) => const CuentaInactivaPantalla()),
      ShellRoute(
        builder: (context, state, child) => AppShell(ubicacion: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/inicio', pageBuilder: (_, s) => _pagina(s, const DashboardPantalla())),
          GoRoute(
            path: '/pedidos',
            pageBuilder: (_, s) => _pagina(s, const PedidosPantalla()),
            routes: [
              GoRoute(
                path: 'nuevo',
                builder: (_, s) => CrearPedidoPantalla(
                  borradorId: s.uri.queryParameters['borrador'],
                ),
              ),
              GoRoute(
                path: ':id',
                builder: (_, s) => DetallePedidoPantalla(pedidoId: s.pathParameters['id']!),
              ),
            ],
          ),
          GoRoute(path: '/cotizaciones', pageBuilder: (_, s) => _pagina(s, const CotizacionesPantalla())),
          GoRoute(path: '/servicios', pageBuilder: (_, s) => _pagina(s, const ServiciosPantalla())),
          GoRoute(
            path: '/usuarios',
            pageBuilder: (_, s) => _pagina(s, const UsuariosPantalla()),
            routes: [
              GoRoute(
                path: 'nuevo',
                builder: (_, s) => FormularioUsuarioPantalla(
                  nivelInicial: s.uri.queryParameters['nivel'] == null
                      ? null
                      : NivelRol.desde(s.uri.queryParameters['nivel']),
                ),
              ),
              GoRoute(path: ':id', builder: (_, s) => FormularioUsuarioPantalla(usuarioId: s.pathParameters['id'])),
            ],
          ),
          GoRoute(path: '/roles', pageBuilder: (_, s) => _pagina(s, const RolesPantalla())),
          GoRoute(path: '/notificaciones', pageBuilder: (_, s) => _pagina(s, const NotificacionesPantalla())),
          GoRoute(path: '/reportes', pageBuilder: (_, s) => _pagina(s, const ReportesPantalla())),
          GoRoute(path: '/actividad', pageBuilder: (_, s) => _pagina(s, const ActividadPantalla())),
          GoRoute(path: '/agenda', pageBuilder: (_, s) => _pagina(s, const AgendaPantalla())),
          GoRoute(path: '/configuracion', pageBuilder: (_, s) => _pagina(s, const ConfiguracionPantalla())),
          GoRoute(path: '/mas', pageBuilder: (_, s) => _pagina(s, const MasPantalla())),
          GoRoute(path: '/catalogo', builder: (_, __) => const CatalogoPantalla()),
          GoRoute(path: '/calculadora', builder: (_, __) => const CalculadoraPantalla()),
          GoRoute(path: '/repartidores', pageBuilder: (_, s) => _pagina(s, const RepartidoresPantalla())),
          GoRoute(path: '/calificaciones', pageBuilder: (_, s) => _pagina(s, const CalificacionesPantalla())),
          GoRoute(
            path: '/seguimiento',
            pageBuilder: (_, s) => _pagina(s, const SeguimientoPantalla()),
            routes: [
              GoRoute(path: ':id', builder: (_, s) => SeguimientoPantalla(pedidoId: s.pathParameters['id'])),
            ],
          ),
          GoRoute(
            path: '/reparto/:id',
            builder: (_, s) => ServicioRutaPantalla(pedidoId: s.pathParameters['id']!),
          ),
          GoRoute(
            path: '/perfil',
            pageBuilder: (_, s) => _pagina(s, const PerfilPantalla()),
            routes: [
              GoRoute(path: 'direcciones', builder: (_, __) => const DireccionesPantalla()),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(),
      body: Center(child: Text('No encontramos esa pantalla (${state.uri.path}).')),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Transición suave (fundido) entre pestañas principales.
CustomTransitionPage<void> _pagina(GoRouterState s, Widget hijo) => CustomTransitionPage<void>(
      key: s.pageKey,
      child: hijo,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      transitionsBuilder: (_, animacion, __, child) =>
          FadeTransition(opacity: CurvedAnimation(parent: animacion, curve: Curves.easeOut), child: child),
    );
