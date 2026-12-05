import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/errores.dart';
import '../../dominio/entidades/cuenta_guardada.dart';
import '../../dominio/entidades/perfil.dart';
import '../../dominio/reglas/nivel_rol.dart';
import '../../dominio/repositorios/repositorios.dart';
import '../../servicios/servicio_push.dart';
import 'base.dart';

/// Estados posibles de la sesión que el router usa para decidir la pantalla.
enum EstadoSesion {
  /// La app está revisando si hay una sesión guardada.
  iniciando,
  /// No hay sesión: se muestra el inicio de sesión.
  sinSesion,
  /// Hay sesión y el perfil ya se cargó.
  autenticado,
  /// La persona abrió el enlace para cambiar su contraseña.
  recuperacion,
  /// La cuenta o su rol están desactivados.
  inactivo,
  /// No se pudo cargar el perfil.
  error,
}

/// Estado global de la sesión. El router lo escucha para decidir a qué
/// pantalla ir (splash, login, dashboard del rol, cuenta inactiva...).
class SesionControlador extends ChangeNotifier {
  /// Crea una instancia de [SesionControlador].
  SesionControlador({
    required AuthRepositorio auth,
    required PerfilesRepositorio perfiles,
    ServicioPush? push,
    CuentasRepositorio? cuentas,
    Future<bool> Function()? leerBienvenidaVista,
    Future<void> Function()? guardarBienvenidaVista,
  })  : _auth = auth,
        _perfiles = perfiles,
        _push = push,
        _cuentas = cuentas,
        _leerBienvenida = leerBienvenidaVista ?? _leerBienvenidaPrefs,
        _guardarBienvenida = guardarBienvenidaVista ?? _guardarBienvenidaPrefs;

  static const _claveBienvenida = 'lavaya.bienvenida_vista';
  final Future<bool> Function() _leerBienvenida;
  final Future<void> Function() _guardarBienvenida;

  /// true la primera vez que se abre la app (muestra las pantallas de bienvenida).
  bool _bienvenidaPendiente = false;
  /// Indica si está bienvenida pendiente.
  bool get bienvenidaPendiente => _bienvenidaPendiente;

  static Future<bool> _leerBienvenidaPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_claveBienvenida) ?? false;
    } catch (_) {
      return true; // si no se puede leer, no bloquea el acceso
    }
  }

  static Future<void> _guardarBienvenidaPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_claveBienvenida, true);
    } catch (_) {}
  }

  /// Guarda que la persona ya vio la bienvenida.
  Future<void> marcarBienvenidaVista() async {
    _bienvenidaPendiente = false;
    notifyListeners();
    await _guardarBienvenida();
  }

  final AuthRepositorio _auth;
  final PerfilesRepositorio _perfiles;
  final ServicioPush? _push;
  final CuentasRepositorio? _cuentas;
  StreamSubscription<EventoSesion>? _sub;

  EstadoSesion _estado = EstadoSesion.iniciando;
  /// Estado.
  EstadoSesion get estado => _estado;

  Perfil? _perfil;
  /// Perfil.
  Perfil? get perfil => _perfil;

  String? _error;
  /// Error.
  String? get error => _error;

  /// Identificador de usuario.
  String? get usuarioId => _auth.usuarioId;
  /// Nivel.
  NivelRol get nivel => _perfil?.nivel ?? NivelRol.cliente;
  /// Indica si la persona con sesión tiene el permiso [p].
  bool puede(Permiso p) => _perfil?.puede(p) ?? false;

  bool _iniciado = false;

  /// Arranque: espera al menos [minimo] para que se vea la animación del splash.
  Future<void> iniciar({Duration minimo = const Duration(milliseconds: 1600)}) async {
    if (_iniciado) return;
    _iniciado = true;
    _sub = _auth.eventos.listen(_alEvento);
    await Future.wait<void>([
      _resolverSesionActual(),
      Future<void>.delayed(minimo),
      _leerBienvenida().then((vista) => _bienvenidaPendiente = !vista),
    ]);
    notifyListeners();
  }

  /// Vuelve a intentar cargar el perfil después de un error.
  Future<void> reintentar() async {
    _estado = EstadoSesion.iniciando;
    _error = null;
    notifyListeners();
    await _resolverSesionActual();
    notifyListeners();
  }

  Future<void> _resolverSesionActual() async {
    if (_auth.usuarioId == null) {
      _perfil = null;
      _estado = EstadoSesion.sinSesion;
      return;
    }
    await _cargarPerfil();
  }

  Future<void> _cargarPerfil() async {
    try {
      final p = await _perfiles.miPerfil();
      if (p == null) {
        _perfil = null;
        _estado = EstadoSesion.sinSesion;
        return;
      }
      final cambioDeUsuario = _perfil?.id != p.id;
      _perfil = p;
      _error = null;
      if (!p.activo || !p.rol.activo) {
        _estado = EstadoSesion.inactivo;
        return;
      }
      _estado = EstadoSesion.autenticado;
      final cuentas = _cuentas;
      if (cuentas != null) unawaited(cuentas.recordar(p).catchError((_) {}));
      final push = _push;
      if (cambioDeUsuario && push != null) unawaited(push.vincularUsuario());
    } catch (e) {
      _error = traducirError(e).mensaje;
      _estado = EstadoSesion.error;
    }
  }

  Future<void> _alEvento(EventoSesion e) async {
    switch (e) {
      case EventoSesion.inicio:
        if (_estado == EstadoSesion.recuperacion) return;
        if (_estado == EstadoSesion.autenticado && _perfil?.id == _auth.usuarioId) return;
        await _cargarPerfil();
      case EventoSesion.cierre:
        _perfil = null;
        _estado = EstadoSesion.sinSesion;
      case EventoSesion.recuperacion:
        _estado = EstadoSesion.recuperacion;
      case EventoSesion.actualizado:
        if (_estado == EstadoSesion.autenticado) await _cargarPerfil();
    }
    notifyListeners();
  }

  /// Después de cambiar la contraseña desde el enlace de recuperación.
  Future<void> terminarRecuperacion() async {
    await _cargarPerfil();
    notifyListeners();
  }

  /// Vuelve a cargar el perfil desde la base de datos.
  Future<void> recargarPerfil() async {
    await _cargarPerfil();
    notifyListeners();
  }

  /// true si este teléfono permite cambiar de cuenta con un toque.
  bool get cambioDeCuentaDisponible => _cuentas != null;

  /// Cuentas guardadas en el teléfono para cambiar de usuario.
  Future<List<CuentaGuardada>> cuentasGuardadas() async => await _cuentas?.listar() ?? const [];

  /// Cambia a otra cuenta guardada (cliente, repartidor o administrador) sin
  /// pedir contraseña. Los permisos son los de esa cuenta, no se heredan.
  Future<void> cambiarDeCuenta(String usuarioId) async {
    final cuentas = _cuentas;
    if (cuentas == null || usuarioId == _perfil?.id) return;
    await _push?.desvincularUsuario();
    try {
      await cuentas.cambiarA(usuarioId);
    } finally {
      // Se recarga el perfil de la cuenta que haya quedado abierta (la nueva,
      // o la anterior si la otra sesión ya había expirado).
      _perfil = null;
      await _resolverSesionActual();
      notifyListeners();
    }
  }

  /// Entra con otra cuenta sin cerrar la actual, que queda guardada.
  Future<void> agregarCuenta({required String correo, required String contrasena}) async {
    await _push?.desvincularUsuario();
    try {
      await _auth.iniciarSesion(correo: correo, contrasena: contrasena);
    } catch (_) {
      final push = _push;
      if (push != null && _estado == EstadoSesion.autenticado) unawaited(push.vincularUsuario());
      rethrow;
    }
    _perfil = null;
    await _resolverSesionActual();
    notifyListeners();
  }

  /// Quita una cuenta guardada del teléfono.
  Future<void> olvidarCuenta(String usuarioId) async => _cuentas?.olvidar(usuarioId);

  /// Cierra la sesión, la quita del teléfono y desvincula las notificaciones push.
  Future<void> cerrarSesion() async {
    final id = _auth.usuarioId;
    if (id != null) await _cuentas?.olvidar(id);
    await _push?.desvincularUsuario();
    await _auth.cerrarSesion();
    _perfil = null;
    _estado = EstadoSesion.sinSesion;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}

/// Controlador de la sesión actual, compartido en toda la app.
final sesionProvider = ChangeNotifierProvider<SesionControlador>((ref) {
  return SesionControlador(
    auth: ref.watch(authRepoProvider),
    perfiles: ref.watch(perfilesRepoProvider),
    push: ref.watch(servicioPushProvider),
    cuentas: ref.watch(cuentasRepoProvider),
  );
});

/// Perfil del usuario actual (null sin sesión).
final perfilActualProvider = Provider<Perfil?>((ref) => ref.watch(sesionProvider).perfil);

// ---------------------------------------------------------------------
// Modo claro / oscuro (se recuerda en el dispositivo)
// ---------------------------------------------------------------------
/// Guarda en el teléfono si la app usa modo claro, oscuro o el del sistema.
class ModoTemaControlador extends Notifier<ThemeMode> {
  static const _clave = 'lavaya.modo_tema';

  @override
  ThemeMode build() {
    _cargar();
    return ThemeMode.system;
  }

  Future<void> _cargar() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getString(_clave);
      state = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
    } catch (_) {}
  }

  /// Cambia el modo de tema y lo guarda.
  Future<void> cambiar(ThemeMode modo) async {
    state = modo;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_clave, modo.name);
    } catch (_) {}
  }
}

/// Modo de tema elegido (claro, oscuro o sistema).
final modoTemaProvider = NotifierProvider<ModoTemaControlador, ThemeMode>(ModoTemaControlador.new);
