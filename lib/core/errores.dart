import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Error que se le puede mostrar a la persona tal cual.
class ErrorApp implements Exception {
  /// Crea una instancia de [ErrorApp].
  const ErrorApp(this.mensaje, {this.sinConexion = false, this.sinPermiso = false});

  /// Mensaje.
  final String mensaje;
  /// Indica si está sin conexión.
  final bool sinConexion;
  /// Indica si está sin permiso.
  final bool sinPermiso;

  @override
  String toString() => mensaje;
}

/// Convierte cualquier excepción técnica en un mensaje comprensible.
///
/// Los mensajes de las reglas de negocio vienen de PostgreSQL ya en español
/// (por ejemplo "Agrega al menos un servicio antes de enviar el pedido."), así
/// que se muestran tal cual. Lo técnico se traduce.
ErrorApp traducirError(Object error) {
  if (error is ErrorApp) return error;
  if (error is String) return ErrorApp(error);

  if (error is SocketException || error is TimeoutException || error is HttpException) {
    return const ErrorApp('Sin conexión a internet. Revisa tu red e inténtalo de nuevo.', sinConexion: true);
  }

  if (error is AuthException) {
    final m = error.message.toLowerCase();
    if (m.contains('invalid login credentials')) {
      return const ErrorApp('Correo o contraseña incorrectos.');
    }
    if (m.contains('email not confirmed')) {
      return const ErrorApp('Confirma tu correo con el enlace que te enviamos antes de iniciar sesión.');
    }
    if (m.contains('user already registered') || m.contains('already been registered')) {
      return const ErrorApp('Ya existe una cuenta con ese correo.');
    }
    if (m.contains('password should be') || m.contains('weak')) {
      return const ErrorApp('La contraseña es muy débil. Usa al menos 8 caracteres con letras y números.');
    }
    if (m.contains('rate limit') || m.contains('too many') || error.statusCode == '429') {
      return const ErrorApp('Demasiados intentos. Espera unos minutos y vuelve a intentarlo.');
    }
    if (m.contains('same password') || m.contains('different from the old')) {
      return const ErrorApp('La nueva contraseña debe ser distinta a la anterior.');
    }
    if (m.contains('network') || m.contains('socket') || m.contains('failed host lookup')) {
      return const ErrorApp('Sin conexión a internet. Revisa tu red e inténtalo de nuevo.', sinConexion: true);
    }
    return ErrorApp(error.message);
  }

  if (error is PostgrestException) {
    final codigo = error.code ?? '';
    final mensaje = error.message;
    if (codigo == '42501' || mensaje.contains('permission denied') || mensaje.contains('row-level security')) {
      // Si la función envió un mensaje propio en español, se usa ese.
      if (!mensaje.contains('permission denied') && !mensaje.contains('row-level security')) {
        return ErrorApp(mensaje, sinPermiso: true);
      }
      return const ErrorApp('No tienes permiso para hacer esta operación.', sinPermiso: true);
    }
    if (codigo == '23505') return const ErrorApp('Ya existe un registro con esos datos.');
    if (codigo == '23503') return const ErrorApp('El registro está relacionado con otros datos y no se puede completar la operación.');
    if (codigo == '23514') return const ErrorApp('Algún dato no cumple las reglas (revisa cantidades, fechas y formatos).');
    if (codigo == 'PGRST116') return const ErrorApp('No se encontró la información solicitada.');
    if (codigo == 'P0001') return ErrorApp(mensaje);
    if (mensaje.toLowerCase().contains('failed host lookup') || mensaje.toLowerCase().contains('socket')) {
      return const ErrorApp('Sin conexión a internet. Revisa tu red e inténtalo de nuevo.', sinConexion: true);
    }
    return ErrorApp(mensaje.isEmpty ? 'Ocurrió un error en el servidor.' : mensaje);
  }

  if (error is StorageException) {
    final m = error.message.toLowerCase();
    if (m.contains('mime') || m.contains('invalid_mime_type')) {
      return const ErrorApp('Ese tipo de archivo no está permitido.');
    }
    if (m.contains('size') || m.contains('too large') || error.statusCode == '413') {
      return const ErrorApp('El archivo supera el tamaño permitido.');
    }
    if (m.contains('row-level security') || error.statusCode == '403') {
      return const ErrorApp('No tienes permiso para ese archivo.', sinPermiso: true);
    }
    return ErrorApp('No se pudo procesar el archivo: ${error.message}');
  }

  if (error is FunctionException) {
    final d = error.details;
    if (d is Map && d['error'] != null) return ErrorApp(d['error'].toString());
    return ErrorApp('El servidor respondió con un error (${error.status}).');
  }

  final texto = error.toString().toLowerCase();
  if (texto.contains('socketexception') || texto.contains('failed host lookup') || texto.contains('clientexception')) {
    return const ErrorApp('Sin conexión a internet. Revisa tu red e inténtalo de nuevo.', sinConexion: true);
  }
  return const ErrorApp('Ocurrió un error inesperado. Inténtalo de nuevo.');
}
