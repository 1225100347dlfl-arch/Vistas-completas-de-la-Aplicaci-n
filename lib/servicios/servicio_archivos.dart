import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/errores.dart';
import '../dominio/entidades/varios.dart';

/// Archivo elegido en el dispositivo, ya validado (nombre, tipo y tamaño).
class ArchivoSeleccionado {
  /// Crea una instancia de [ArchivoSeleccionado].
  const ArchivoSeleccionado({required this.nombre, required this.bytes, required this.mime});
  /// Nombre.
  final String nombre;
  /// Bytes.
  final Uint8List bytes;
  /// Mime.
  final String mime;
  /// Tamaño.
  int get tamano => bytes.length;
}

/// Validación de archivos antes de subirlos. La base de datos y el bucket
/// vuelven a validar extensión, tipo MIME y tamaño.
class ValidadorArchivos {
  /// Crea una instancia de [ValidadorArchivos].
  const ValidadorArchivos(this.config);
  /// Config.
  final ConfiguracionSistema config;

  /// Extensión del archivo en minúsculas, o `null` si no tiene.
  String? extension(String nombre) {
    final i = nombre.lastIndexOf('.');
    if (i < 0 || i == nombre.length - 1) return null;
    return nombre.substring(i + 1).toLowerCase();
  }

  /// Devuelve el tipo MIME permitido para el archivo o lanza [ErrorApp].
  String validar(String nombre, int tamanoBytes) {
    final ext = extension(nombre);
    final tipos = config.tiposPermitidos.isEmpty ? ConfiguracionSistema.tiposPorDefecto : config.tiposPermitidos;
    if (ext == null || !tipos.containsKey(ext)) {
      throw ErrorApp('"$nombre": tipo no permitido. Usa ${tipos.keys.map((e) => '.$e').join(', ')}.');
    }
    if (tamanoBytes <= 0) throw ErrorApp('"$nombre" está vacío.');
    final max = (config.tamanoMaxMb * 1024 * 1024).round();
    if (tamanoBytes > max) {
      throw ErrorApp('"$nombre" supera el límite de ${config.tamanoMaxMb.toStringAsFixed(0)} MB.');
    }
    return tipos[ext]!;
  }

  /// Revisa la "firma" del archivo para que la extensión no mienta.
  bool contenidoCoincide(String mime, Uint8List b) {
    bool empieza(List<int> firma) => b.length >= firma.length && List.generate(firma.length, (i) => b[i]).join(',') == firma.join(',');
    return switch (mime) {
      'image/jpeg' => empieza([0xFF, 0xD8, 0xFF]),
      'image/png' => empieza([0x89, 0x50, 0x4E, 0x47]),
      'application/pdf' => empieza([0x25, 0x50, 0x44, 0x46]),
      'image/webp' => b.length > 12 && String.fromCharCodes(b.sublist(8, 12)) == 'WEBP',
      _ => true,
    };
  }
}

/// Abre el selector de archivos y valida extensión, tipo y tamaño antes de subir.
class ServicioArchivos {
  /// Crea una instancia de [ServicioArchivos].
  const ServicioArchivos();

  /// Abre el selector y devuelve los archivos válidos según la [config].
  Future<List<ArchivoSeleccionado>> elegir(ConfiguracionSistema config) async {
    final validador = ValidadorArchivos(config);
    final tipos = config.tiposPermitidos.isEmpty ? ConfiguracionSistema.tiposPorDefecto : config.tiposPermitidos;
    final archivos = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: tipos.keys.toList(),
    );
    final salida = <ArchivoSeleccionado>[];
    for (final f in archivos) {
      final bytes = await f.readAsBytes();
      final mime = validador.validar(f.name, bytes.length);
      if (!validador.contenidoCoincide(mime, bytes)) {
        throw ErrorApp('El contenido de "${f.name}" no corresponde a su extensión.');
      }
      salida.add(ArchivoSeleccionado(nombre: f.name, bytes: bytes, mime: mime));
    }
    return salida;
  }

  /// Abre una URL firmada (vence en minutos) en el visor del sistema.
  Future<void> abrirUrl(String url) async {
    final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    if (!ok) throw const ErrorApp('No hay una aplicación para abrir este archivo.');
  }
}
