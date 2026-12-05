import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errores.dart';
import '../../dominio/entidades/cuenta_guardada.dart';
import '../../dominio/entidades/perfil.dart';
import '../../dominio/reglas/nivel_rol.dart';
import '../../dominio/repositorios/repositorios.dart';

/// Guarda en el teléfono las cuentas en las que ya se entró, para cambiar de
/// usuario sin escribir la contraseña.
///
/// Seguridad:
/// - No se guarda ninguna contraseña. Solo el token de refresco de Supabase,
///   cifrado con flutter_secure_storage (Android Keystore / iOS Keychain),
///   igual que la sesión normal de la app.
/// - Cambiar de cuenta no da permisos nuevos: cada cuenta entra con su propio
///   rol y PostgreSQL lo sigue validando con RLS.
/// - "Cerrar sesión" quita la cuenta del teléfono y revoca su sesión.
class CuentasRepositorioSupabase implements CuentasRepositorio {
  /// Crea una instancia de [CuentasRepositorioSupabase].
  CuentasRepositorioSupabase(this._db, [FlutterSecureStorage? almacen])
      : _almacen = almacen ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
            ) {
    // Supabase rota el token de refresco cada vez que renueva la sesión; se
    // guarda el nuevo para que la cuenta actual siga disponible al volver.
    _sub = _db.auth.onAuthStateChange.listen((estado) {
      final s = estado.session;
      final token = s?.refreshToken;
      if (s != null && token != null && token.isNotEmpty) {
        unawaited(_actualizarToken(s.user.id, token));
      }
    }, onError: (_) {});
  }

  static const _clave = 'lavaya.cuentas_guardadas';
  /// Máximo.
  static const maximo = 5;

  final SupabaseClient _db;
  final FlutterSecureStorage _almacen;
  // ignore: unused_field
  StreamSubscription<AuthState>? _sub;

  /// Serializa las escrituras para no perder cambios simultáneos.
  Future<void> _cola = Future.value();
  Future<T> _enCola<T>(Future<T> Function() tarea) {
    final r = _cola.then((_) => tarea());
    _cola = r.then((_) {}, onError: (_) {});
    return r;
  }

  Future<List<Map<String, dynamic>>> _leer() async {
    try {
      final texto = await _almacen.read(key: _clave);
      if (texto == null || texto.isEmpty) return [];
      return (jsonDecode(texto) as List).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _escribir(List<Map<String, dynamic>> cuentas) =>
      _almacen.write(key: _clave, value: jsonEncode(cuentas));

  Future<void> _actualizarToken(String usuarioId, String token) => _enCola(() async {
        final cuentas = await _leer();
        final i = cuentas.indexWhere((c) => c['id'] == usuarioId);
        if (i < 0 || cuentas[i]['token'] == token) return;
        cuentas[i]['token'] = token;
        await _escribir(cuentas);
      });

  @override
  Future<List<CuentaGuardada>> listar() async {
    final cuentas = await _leer();
    final lista = [
      for (final c in cuentas)
        CuentaGuardada(
          usuarioId: c['id'] as String,
          nombre: (c['nombre'] as String?) ?? '',
          correo: (c['correo'] as String?) ?? '',
          nivel: NivelRol.desde(c['nivel'] as String?),
          rol: (c['rol'] as String?) ?? NivelRol.desde(c['nivel'] as String?).etiqueta,
          ultimoUso: DateTime.tryParse((c['uso'] as String?) ?? ''),
        ),
    ];
    lista.sort((a, b) => (b.ultimoUso ?? DateTime(2000)).compareTo(a.ultimoUso ?? DateTime(2000)));
    return lista;
  }

  @override
  Future<void> recordar(Perfil perfil) => _enCola(() async {
        final sesion = _db.auth.currentSession;
        final token = sesion?.refreshToken;
        if (sesion == null || token == null || sesion.user.id != perfil.id) return;
        final cuentas = await _leer()..removeWhere((c) => c['id'] == perfil.id);
        cuentas.insert(0, {
          'id': perfil.id,
          'nombre': perfil.nombreCompleto,
          'correo': perfil.correo,
          'nivel': perfil.nivel.valor,
          'rol': perfil.rol.nombre,
          'token': token,
          'uso': DateTime.now().toIso8601String(),
        });
        await _escribir(cuentas.take(maximo).toList());
      });

  @override
  Future<void> olvidar(String usuarioId) => _enCola(() async {
        final cuentas = await _leer()..removeWhere((c) => c['id'] == usuarioId);
        await _escribir(cuentas);
      });

  @override
  Future<void> cambiarA(String usuarioId) async {
    final destino = (await _leer()).where((c) => c['id'] == usuarioId).firstOrNull;
    final token = destino?['token'] as String?;
    if (destino == null || token == null || token.isEmpty) {
      throw const ErrorApp('Esa cuenta ya no está guardada en este teléfono. Entra con su contraseña.');
    }
    final anterior = _db.auth.currentSession;
    if (anterior?.user.id == usuarioId) return;
    final tokenAnterior = anterior?.refreshToken;
    if (anterior != null && tokenAnterior != null) await _actualizarToken(anterior.user.id, tokenAnterior);

    try {
      final r = await _db.auth.setSession(token);
      if (r.session?.user.id != usuarioId) throw const ErrorApp('sesion_distinta');
      await _enCola(() async {
        final cuentas = await _leer();
        final i = cuentas.indexWhere((c) => c['id'] == usuarioId);
        if (i >= 0) {
          cuentas[i]['uso'] = DateTime.now().toIso8601String();
          final s = _db.auth.currentSession?.refreshToken;
          if (s != null) cuentas[i]['token'] = s;
          await _escribir(cuentas);
        }
      });
    } catch (e) {
      if (e is AuthRetryableFetchException) {
        throw const ErrorApp('Sin conexión. Revisa tu internet e inténtalo de nuevo.', sinConexion: true);
      }
      // La sesión guardada ya no sirve (expiró o se cerró en otro lado).
      await olvidar(usuarioId);
      if (tokenAnterior != null && _db.auth.currentUser?.id != anterior?.user.id) {
        try {
          await _db.auth.setSession(tokenAnterior);
        } catch (_) {}
      }
      throw ErrorApp('La sesión de ${destino['correo']} expiró. Vuelve a entrar con su contraseña.');
    }
  }
}
