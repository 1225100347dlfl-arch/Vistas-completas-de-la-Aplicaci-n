import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../core/errores.dart';

/// Foto lista para subir: bytes comprimidos y su extensión.
class FotoTomada {
  /// Crea una instancia de [FotoTomada].
  const FotoTomada(this.bytes, this.extension);
  /// Bytes.
  final Uint8List bytes;
  /// Extension.
  final String extension;
}

/// Toma fotos con la cámara o las elige de la galería. Las reduce a un
/// tamaño razonable para que suban rápido aun con datos móviles.
class ServicioCamara {
  /// Crea una instancia de [ServicioCamara].
  const ServicioCamara();

  static const _maxLado = 1600.0;
  static const _calidad = 72;
  static const _maxBytes = 8 * 1024 * 1024; // límite del bucket

  /// Toma una foto con la cámara (o la elige de la galería) ya reducida y comprimida.
  Future<FotoTomada?> tomar({bool desdeCamara = true}) async {
    final XFile? archivo;
    try {
      archivo = await ImagePicker().pickImage(
        source: desdeCamara ? ImageSource.camera : ImageSource.gallery,
        maxWidth: _maxLado,
        maxHeight: _maxLado,
        imageQuality: _calidad,
        preferredCameraDevice: CameraDevice.rear,
      );
    } catch (_) {
      throw ErrorApp(desdeCamara
          ? 'No se pudo abrir la cámara. Revisa que LavaYa tenga permiso de usarla.'
          : 'No se pudo abrir la galería. Revisa los permisos de la app.');
    }
    if (archivo == null) return null; // la persona canceló
    final bytes = await archivo.readAsBytes();
    if (bytes.length > _maxBytes) throw const ErrorApp('La foto es muy pesada. Toma otra con menos resolución.');
    return FotoTomada(bytes, extensionDe(bytes));
  }

  /// Formato real de la imagen según sus primeros bytes ("números mágicos"),
  /// sin confiar en el nombre del archivo. Sirve para que el nombre en Storage
  /// coincida con lo que el bucket acepta (jpg, png o webp).
  ///
  /// ```dart
  /// final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]);
  /// ServicioCamara.extensionDe(png); // 'png'
  /// ServicioCamara.extensionDe(Uint8List(0)); // 'jpg' (valor por omisión)
  /// ```
  static String extensionDe(Uint8List b) {
    if (b.length > 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return 'png';
    if (b.length > 12 && b[0] == 0x52 && b[1] == 0x49 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
      return 'webp';
    }
    return 'jpg';
  }
}
