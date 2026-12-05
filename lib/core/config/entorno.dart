import 'dart:convert';

/// Variables de entorno de la app.
///
/// Se pasan al compilar, NUNCA se escriben en el código:
///
///   flutter run --dart-define-from-file=env/dev.json
///
/// donde env/dev.json contiene:
///   {"SUPABASE_URL": "https://<ref>.supabase.co",
///    "SUPABASE_ANON_KEY": "<clave publishable o anon>"}
///
/// La clave service_role JAMÁS va en la app: solo vive en las Edge Functions.
class Entorno {
  const Entorno._();

  /// URL del proyecto de Supabase (se pasa con --dart-define-from-file).
  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  /// Clave pública (anon) de Supabase. Nunca la clave service_role.
  static const String supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

  /// Esquema de deep link para confirmar correo y recuperar contraseña.
  static const String esquemaDeepLink = 'io.lavaya.app';
  /// Redirect login.
  static const String redirectLogin = '$esquemaDeepLink://login-callback';
  /// Redirect recuperar.
  static const String redirectRecuperar = '$esquemaDeepLink://reset-password';

  /// Bucket privado de archivos de pedidos.
  static const String bucketArchivos = 'archivos-pedidos';

  /// Bucket privado de fotos de evidencia y comprobantes de transferencia.
  static const String bucketEvidencias = 'evidencias';

  /// Vigencia de las URLs firmadas para descargar archivos.
  static const Duration vigenciaUrlFirmada = Duration(minutes: 10);

  /// Indica si está configurado.
  static bool get configurado => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

  /// Protección extra: si alguien pega por error la clave service_role, la app
  /// se niega a arrancar. Las claves JWT llevan el rol en el payload.
  static bool get pareceClaveDeServicio {
    final k = supabaseAnonKey;
    if (k.startsWith('sb_secret_')) return true;
    final partes = k.split('.');
    if (partes.length != 3) return false;
    try {
      final texto = utf8.decode(base64Url.decode(base64Url.normalize(partes[1])));
      return texto.contains('"service_role"');
    } catch (_) {
      return false;
    }
  }
}
