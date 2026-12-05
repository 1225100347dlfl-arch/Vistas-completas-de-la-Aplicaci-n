import '../../core/formato.dart';

/// Dirección del cliente para recolección o entrega (alias, calle, colonia, referencias y coordenadas).
class Direccion {
  /// Crea una instancia de [Direccion].
  const Direccion({
    required this.id,
    required this.alias,
    required this.direccion,
    required this.ciudad,
    required this.estado,
    required this.codigoPostal,
    this.referencias,
    this.predeterminada = false,
    this.activa = true,
    this.colonia,
    this.latitud,
    this.longitud,
  });

  /// Identificador.
  final String id;
  /// Alias.
  final String alias;
  /// Dirección.
  final String direccion;
  /// Ciudad.
  final String ciudad;
  /// Estado.
  final String estado;
  /// Código postal.
  final String codigoPostal;
  /// Referencias.
  final String? referencias;
  /// Indica si está predeterminada.
  final bool predeterminada;
  /// Indica si está activa.
  final bool activa;
  /// Colonia.
  final String? colonia;

  /// Ubicación elegida en el mapa (opcional, ambas o ninguna).
  final double? latitud;
  /// Longitud.
  final double? longitud;

  /// Indica si tiene ubicación.
  bool get tieneUbicacion => latitud != null && longitud != null;

  /// Calle y número, colonia.
  String get lineaCorta => [direccion, if ((colonia ?? '').trim().isNotEmpty) 'Col. ${colonia!.trim()}'].join(', ');

  /// Completa.
  String get completa => [
        direccion,
        if ((colonia ?? '').trim().isNotEmpty) colonia!.trim(),
        ciudad,
        '$estado $codigoPostal',
      ].join(', ');

  /// Crea una instancia de [Direccion] a partir de un mapa (fila de Supabase).
  factory Direccion.desdeMapa(Map<String, dynamic> m) => Direccion(
        id: Json.texto(m['id']),
        alias: Json.texto(m['alias'], 'Casa'),
        direccion: Json.texto(m['direccion']),
        ciudad: Json.texto(m['ciudad']),
        estado: Json.texto(m['estado']),
        codigoPostal: Json.texto(m['codigo_postal']),
        referencias: Json.textoN(m['referencias']),
        predeterminada: m['predeterminada'] == true,
        activa: m['activa'] != false,
        colonia: Json.textoN(m['colonia']),
        latitud: Json.dblN(m['latitud']),
        longitud: Json.dblN(m['longitud']),
      );

  /// Convierte el objeto en un mapa para guardarlo en Supabase.
  Map<String, dynamic> aMapa() => {
        'alias': alias.trim(),
        'direccion': direccion.trim(),
        'ciudad': ciudad.trim(),
        'estado': estado.trim(),
        'codigo_postal': codigoPostal.trim(),
        'referencias': (referencias ?? '').trim().isEmpty ? null : referencias!.trim(),
        'predeterminada': predeterminada,
        'colonia': (colonia ?? '').trim().isEmpty ? null : colonia!.trim(),
        'latitud': latitud == null || longitud == null ? null : double.parse(latitud!.toStringAsFixed(6)),
        'longitud': latitud == null || longitud == null ? null : double.parse(longitud!.toStringAsFixed(6)),
      };
}
