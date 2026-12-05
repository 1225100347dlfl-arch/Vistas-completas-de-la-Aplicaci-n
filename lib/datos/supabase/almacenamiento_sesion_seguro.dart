import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Guarda la sesión de Supabase (tokens de acceso y de refresco) cifrada con
/// flutter_secure_storage (Android Keystore / iOS Keychain) en lugar de
/// SharedPreferences en texto plano.
class AlmacenamientoSesionSeguro extends LocalStorage {
  /// Crea una instancia de [AlmacenamientoSesionSeguro].
  AlmacenamientoSesionSeguro([FlutterSecureStorage? almacen])
      : _almacen = almacen ??
            const FlutterSecureStorage(
              // v11: cifrado AES-GCM con llave del Android Keystore por defecto.
              aOptions: AndroidOptions(),
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
            );

  static const String _clave = 'lavaya.sesion.supabase';
  final FlutterSecureStorage _almacen;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() => _almacen.containsKey(key: _clave);

  @override
  Future<String?> accessToken() => _almacen.read(key: _clave);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _almacen.write(key: _clave, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _almacen.delete(key: _clave);
}
