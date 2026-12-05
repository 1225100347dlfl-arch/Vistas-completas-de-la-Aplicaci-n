import 'dart:async';

import 'package:geolocator/geolocator.dart';

import '../core/errores.dart';

/// Posición leída del GPS del teléfono.
class PosicionGps {
  /// Crea una instancia de [PosicionGps].
  const PosicionGps(this.latitud, this.longitud, {this.precision});
  /// Latitud.
  final double latitud;
  /// Longitud.
  final double longitud;
  /// Precisión.
  final double? precision;
}

/// Acceso al GPS. Se define como interfaz para poder probar la app sin
/// teléfono (las pruebas usan una versión en memoria).
abstract class FuenteUbicacion {
  /// Pide permiso si hace falta y devuelve la posición actual.
  Future<PosicionGps> actual();

  /// Posiciones mientras el repartidor se mueve (cada [metros] metros).
  Stream<PosicionGps> flujo({int metros = 25});
}

/// Fuente de ubicación real con el GPS del teléfono (paquete geolocator).
class FuenteUbicacionGps implements FuenteUbicacion {
  /// Crea una instancia de [FuenteUbicacionGps].
  const FuenteUbicacionGps();

  Future<void> _asegurarPermiso() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const ErrorApp('Activa la ubicación (GPS) del teléfono para continuar.');
    }
    var permiso = await Geolocator.checkPermission();
    if (permiso == LocationPermission.denied) {
      permiso = await Geolocator.requestPermission();
    }
    if (permiso == LocationPermission.denied) {
      throw const ErrorApp('Necesitamos permiso de ubicación para continuar.', sinPermiso: true);
    }
    if (permiso == LocationPermission.deniedForever) {
      throw const ErrorApp(
          'El permiso de ubicación está bloqueado. Actívalo en Ajustes > Aplicaciones > LavaYa > Permisos.',
          sinPermiso: true);
    }
  }

  @override
  Future<PosicionGps> actual() async {
    await _asegurarPermiso();
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
      );
      return PosicionGps(p.latitude, p.longitude, precision: p.accuracy);
    } on TimeoutException {
      throw const ErrorApp('No se pudo obtener la ubicación. Sal a un lugar abierto e inténtalo de nuevo.');
    }
  }

  @override
  Stream<PosicionGps> flujo({int metros = 25}) async* {
    await _asegurarPermiso();
    yield* Geolocator.getPositionStream(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: metros),
    ).map((p) => PosicionGps(p.latitude, p.longitude, precision: p.accuracy));
  }
}
