/// Validaciones de formularios. Devuelven el mensaje de error o null.
/// Son las mismas reglas que impone la base de datos, para que la persona
/// sepa qué corregir antes de enviar.
class Validadores {
  const Validadores._();

  static final RegExp _correo = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]{2,}$');

  /// Valida requerido. Devuelve el mensaje de error, o `null` si es correcto.
  static String? requerido(String? v, [String campo = 'Este campo']) =>
      (v == null || v.trim().isEmpty) ? '$campo es obligatorio' : null;

  /// Valida nombre. Devuelve el mensaje de error, o `null` si es correcto.
  static String? nombre(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Escribe tu nombre';
    if (t.length < 2) return 'El nombre es muy corto';
    if (t.length > 80) return 'Máximo 80 caracteres';
    return null;
  }

  /// Valida apellidos. Devuelve el mensaje de error, o `null` si es correcto.
  static String? apellidos(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Escribe tus apellidos';
    if (t.length > 120) return 'Máximo 120 caracteres';
    return null;
  }

  /// Valida correo. Devuelve el mensaje de error, o `null` si es correcto.
  static String? correo(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Escribe tu correo';
    if (!_correo.hasMatch(t)) return 'Correo no válido';
    return null;
  }

  /// Teléfono de 10 dígitos (México). [obligatorio] = false permite vacío.
  static String? telefono(String? v, {bool obligatorio = true}) {
    final t = (v ?? '').replaceAll(RegExp(r'\D'), '');
    if (t.isEmpty) return obligatorio ? 'Escribe tu teléfono' : null;
    if (t.length != 10) return 'El teléfono debe tener 10 dígitos';
    return null;
  }

  /// Mínimo 8 caracteres con al menos una letra y un número.
  static String? contrasena(String? v) {
    final t = v ?? '';
    if (t.isEmpty) return 'Escribe una contraseña';
    if (t.length < 8) return 'Mínimo 8 caracteres';
    if (!RegExp(r'[A-Za-z]').hasMatch(t) || !RegExp(r'\d').hasMatch(t)) {
      return 'Usa letras y números';
    }
    return null;
  }

  /// Valida confirmar. Devuelve el mensaje de error, o `null` si es correcto.
  static String? confirmar(String? v, String original) {
    if (v == null || v.isEmpty) return 'Confirma tu contraseña';
    if (v != original) return 'Las contraseñas no coinciden';
    return null;
  }

  /// Valida código postal. Devuelve el mensaje de error, o `null` si es correcto.
  static String? codigoPostal(String? v) {
    final t = v?.trim() ?? '';
    if (!RegExp(r'^\d{5}$').hasMatch(t)) return 'Código postal de 5 dígitos';
    return null;
  }

  /// Cantidad > 0 y <= 10 000 (misma regla que la base de datos).
  static String? cantidad(String? v) {
    final n = double.tryParse((v ?? '').replaceAll(',', '.'));
    if (n == null) return 'Escribe una cantidad';
    if (n <= 0) return 'Debe ser mayor que cero';
    if (n > 10000) return 'Cantidad demasiado grande';
    return null;
  }

  /// Precio >= 0 (cotizaciones y servicios).
  static String? precio(String? v, {bool obligatorio = true}) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return obligatorio ? 'Escribe el precio' : null;
    final n = double.tryParse(t.replaceAll(',', '.'));
    if (n == null) return 'Número no válido';
    if (n < 0) return 'No puede ser negativo';
    if (n > 9999999) return 'Precio demasiado grande';
    return null;
  }

  /// Valida número de opcional. Devuelve el mensaje de error, o `null` si es correcto.
  static String? numeroOpcional(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    final n = double.tryParse(t.replaceAll(',', '.'));
    if (n == null) return 'Número no válido';
    if (n < 0) return 'No puede ser negativo';
    return null;
  }

  /// Valida motivo. Devuelve el mensaje de error, o `null` si es correcto.
  static String? motivo(String? v) {
    final t = v?.trim() ?? '';
    if (t.length < 3) return 'Escribe el motivo (mínimo 3 caracteres)';
    return null;
  }

  /// Convierte un texto a número aceptando coma o punto decimal, o `null` si no es válido.
  static double? aNumero(String? v) => double.tryParse((v ?? '').trim().replaceAll(',', '.'));
}
