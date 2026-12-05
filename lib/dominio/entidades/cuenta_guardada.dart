import '../reglas/nivel_rol.dart';

/// Cuenta en la que ya se inició sesión en este teléfono y a la que se puede
/// volver con un toque (como en Gmail). Nunca guarda la contraseña: solo el
/// token de refresco de Supabase, cifrado en el Keystore del teléfono.
///
/// Cambiar de cuenta NO cambia permisos: cada cuenta conserva el rol que le
/// dio administración y la base de datos lo sigue validando con RLS.
class CuentaGuardada {
  /// Crea una instancia de [CuentaGuardada].
  const CuentaGuardada({
    required this.usuarioId,
    required this.nombre,
    required this.correo,
    required this.nivel,
    required this.rol,
    this.ultimoUso,
  });

  /// Identificador de usuario.
  final String usuarioId;
  /// Nombre.
  final String nombre;
  /// Correo.
  final String correo;
  /// Nivel.
  final NivelRol nivel;

  /// Nombre del rol tal como lo ve administración (puede ser personalizado).
  final String rol;
  /// Último uso.
  final DateTime? ultimoUso;

  /// Iniciales.
  String get iniciales {
    final partes = nombre.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return correo.isEmpty ? '?' : correo[0].toUpperCase();
    if (partes.length == 1) return partes.first[0].toUpperCase();
    return (partes[0][0] + partes[1][0]).toUpperCase();
  }
}
