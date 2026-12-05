import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/entorno.dart';
import '../../core/errores.dart';
import '../../core/formato.dart';
import '../../dominio/entidades/perfil.dart';
import '../../dominio/reglas/nivel_rol.dart';
import '../../dominio/repositorios/repositorios.dart';

/// Ejecuta una operación y convierte cualquier error en [ErrorApp].
Future<T> intentar<T>(Future<T> Function() operacion) async {
  try {
    return await operacion();
  } catch (e) {
    throw traducirError(e);
  }
}

/// Quita caracteres que romperían un filtro "or" de PostgREST.
String limpiarBusqueda(String texto) => texto.replaceAll(RegExp(r'[,()*%\\]'), ' ').trim();

/// Implementación de [AuthRepositorio] con Supabase Auth: inicio de sesión, registro, recuperación y cierre.
class AuthRepositorioSupabase implements AuthRepositorio {
  /// Crea una instancia de [AuthRepositorioSupabase].
  AuthRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  String? get usuarioId => _db.auth.currentUser?.id;

  @override
  Stream<EventoSesion> get eventos => _db.auth.onAuthStateChange
      .map<EventoSesion?>((estado) => switch (estado.event) {
            AuthChangeEvent.signedIn => EventoSesion.inicio,
            AuthChangeEvent.initialSession => estado.session == null ? EventoSesion.cierre : EventoSesion.inicio,
            AuthChangeEvent.signedOut => EventoSesion.cierre,
            AuthChangeEvent.passwordRecovery => EventoSesion.recuperacion,
            AuthChangeEvent.userUpdated => EventoSesion.actualizado,
            _ => null,
          })
      .where((e) => e != null)
      .cast<EventoSesion>();

  @override
  Future<void> iniciarSesion({required String correo, required String contrasena}) => intentar(() async {
        await _db.auth.signInWithPassword(email: correo.trim().toLowerCase(), password: contrasena);
      });

  @override
  Future<bool> registrar({
    required String nombre,
    required String apellidos,
    required String correo,
    required String telefono,
    required String contrasena,
    NivelRol rolSolicitado = NivelRol.cliente,
  }) =>
      intentar(() async {
        // La base de datos asigna siempre "Cliente"; repartidor o
        // administrador solo se guardan como solicitud por aprobar.
        final r = await _db.auth.signUp(
          email: correo.trim().toLowerCase(),
          password: contrasena,
          emailRedirectTo: Entorno.redirectLogin,
          data: {
            'nombre': nombre.trim(),
            'apellidos': apellidos.trim(),
            'telefono': telefono.replaceAll(RegExp(r'\D'), ''),
            'acepto_terminos': true,
            if (rolSolicitado == NivelRol.repartidor || rolSolicitado == NivelRol.administrador)
              'rol_solicitado': rolSolicitado.valor,
          },
        );
        return r.session != null;
      });

  @override
  Future<void> recuperarContrasena(String correo) => intentar(
      () => _db.auth.resetPasswordForEmail(correo.trim().toLowerCase(), redirectTo: Entorno.redirectRecuperar));

  @override
  Future<void> cambiarContrasena(String nueva) =>
      intentar(() async => _db.auth.updateUser(UserAttributes(password: nueva)));

  @override
  Future<void> cerrarSesion() => intentar(() => _db.auth.signOut());
}

/// Implementación de [PerfilesRepositorio] sobre la tabla `perfiles` (protegida con RLS).
class PerfilesRepositorioSupabase implements PerfilesRepositorio {
  /// Crea una instancia de [PerfilesRepositorioSupabase].
  PerfilesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  static const _seleccion = '*, rol:roles(*)';

  @override
  Future<Perfil?> miPerfil() => intentar(() async {
        final uid = _db.auth.currentUser?.id;
        if (uid == null) return null;
        final fila = await _db.from('perfiles').select(_seleccion).eq('id', uid).maybeSingle();
        return fila == null ? null : Perfil.desdeMapa(fila);
      });

  @override
  Future<List<Perfil>> listar({String? busqueda, int? rolId, bool? activos, NivelRol? nivel}) => intentar(() async {
        var q = _db.from('perfiles').select(nivel == null ? _seleccion : '*, rol:roles!inner(*)');
        if (nivel != null) q = q.eq('rol.nivel', nivel.valor);
        if (rolId != null) q = q.eq('rol_id', rolId);
        if (activos != null) q = q.eq('estado', activos ? 'activo' : 'inactivo');
        final b = limpiarBusqueda(busqueda ?? '');
        if (b.isNotEmpty) {
          q = q.or('nombre.ilike.%$b%,apellidos.ilike.%$b%,correo.ilike.%$b%,telefono.ilike.%$b%');
        }
        final filas = await q.order('fecha_registro', ascending: false).limit(500);
        return filas.map(Perfil.desdeMapa).toList();
      });

  @override
  Future<Perfil> obtener(String id) => intentar(() async {
        final fila = await _db.from('perfiles').select(_seleccion).eq('id', id).single();
        return Perfil.desdeMapa(fila);
      });

  @override
  Future<void> actualizarMiPerfil({required String nombre, required String apellidos, String? telefono}) =>
      intentar(() async {
        final uid = _db.auth.currentUser!.id;
        final tel = (telefono ?? '').replaceAll(RegExp(r'\D'), '');
        await _db.from('perfiles').update({
          'nombre': nombre.trim(),
          'apellidos': apellidos.trim(),
          'telefono': tel.isEmpty ? null : tel,
        }).eq('id', uid);
      });

  @override
  Future<void> adminActualizar({
    required String id,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
    required bool activo,
  }) =>
      intentar(() => _db.rpc('admin_actualizar_usuario', params: {
            'p_usuario': id,
            'p_nombre': nombre,
            'p_apellidos': apellidos,
            'p_telefono': telefono,
            'p_rol': rolId,
            'p_estado': activo ? 'activo' : 'inactivo',
          }));

  @override
  Future<String> adminCrear({
    required String correo,
    required String contrasenaTemporal,
    required String nombre,
    required String apellidos,
    String? telefono,
    required int rolId,
  }) =>
      intentar(() async {
        final r = await _db.functions.invoke('admin-usuarios', body: {
          'accion': 'crear',
          'correo': correo,
          'password': contrasenaTemporal,
          'nombre': nombre,
          'apellidos': apellidos,
          'telefono': telefono,
          'rol_id': rolId,
        });
        final datos = r.data;
        if (r.status >= 300 || datos is! Map || datos['ok'] != true) {
          throw ErrorApp(datos is Map && datos['error'] != null ? datos['error'].toString() : 'No se pudo crear el usuario.');
        }
        return datos['usuario_id'].toString();
      });

  @override
  Future<void> adminCambiarCorreo({required String id, required String correo}) => intentar(() async {
        final r = await _db.functions.invoke('admin-usuarios', body: {
          'accion': 'cambiar_correo',
          'usuario_id': id,
          'correo': correo,
        });
        final datos = r.data;
        if (r.status >= 300 || datos is! Map || datos['ok'] != true) {
          throw ErrorApp(datos is Map && datos['error'] != null ? datos['error'].toString() : 'No se pudo cambiar el correo.');
        }
      });
  @override
  Future<List<SolicitudRol>> solicitudes() => intentar(() async {
        final r = await _db.rpc('solicitudes_rol');
        return Json.lista(r).map(SolicitudRol.desdeMapa).toList();
      });

  @override
  Future<void> resolverSolicitud(String usuarioId, {required bool aprobar}) => intentar(
      () => _db.rpc('resolver_solicitud_rol', params: {'p_usuario': usuarioId, 'p_aprobar': aprobar}));
}

/// Implementación de [RolesRepositorio] sobre la tabla `roles` y sus permisos.
class RolesRepositorioSupabase implements RolesRepositorio {
  /// Crea una instancia de [RolesRepositorioSupabase].
  RolesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<List<Rol>> listar({bool conConteo = true}) => intentar(() async {
        final filas = await _db.from('roles').select(conConteo ? '*, perfiles(count)' : '*').order('id');
        return filas.map(Rol.desdeMapa).toList();
      });

  @override
  Future<void> crear({required String nombre, String? descripcion, required NivelRol nivel, bool activo = true}) =>
      intentar(() => _db.from('roles').insert({
            'nombre': nombre.trim(),
            'descripcion': (descripcion ?? '').trim().isEmpty ? null : descripcion!.trim(),
            'nivel': nivel.valor,
            'activo': activo,
          }));

  @override
  Future<void> actualizar({required int id, required String nombre, String? descripcion, required bool activo}) =>
      intentar(() => _db.from('roles').update({
            'nombre': nombre.trim(),
            'descripcion': (descripcion ?? '').trim().isEmpty ? null : descripcion!.trim(),
            'activo': activo,
          }).eq('id', id));

  @override
  Future<void> eliminar(int id) => intentar(() => _db.from('roles').delete().eq('id', id));
}
