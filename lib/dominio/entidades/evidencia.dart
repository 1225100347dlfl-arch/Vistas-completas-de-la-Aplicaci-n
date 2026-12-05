import '../../core/formato.dart';

/// Momento del reparto en que se toma la evidencia.
enum TipoEvidencia {
  /// Recolección.
  recoleccion('recoleccion', 'Recolección'),
  /// Entrega.
  entrega('entrega', 'Entrega');

  const TipoEvidencia(this.valor, this.etiqueta);
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Texto que se muestra al usuario.
  final String etiqueta;

  /// Convierte el texto guardado en la base de datos en un [TipoEvidencia].
  static TipoEvidencia desde(String? v) =>
      TipoEvidencia.values.firstWhere((e) => e.valor == v, orElse: () => TipoEvidencia.entrega);
}

/// Prueba de que el repartidor recogió o entregó un pedido: foto, quién
/// recibió, número de prendas, nota y ubicación (public.evidencias_reparto).
class EvidenciaReparto {
  /// Crea una instancia de [EvidenciaReparto].
  const EvidenciaReparto({
    required this.pedidoId,
    required this.tipo,
    required this.fotoRuta,
    required this.fecha,
    this.recibio,
    this.prendas,
    this.nota,
    this.latitud,
    this.longitud,
    this.precisionM,
    this.codigoVerificado = false,
  });

  /// Identificador de pedido.
  final String pedidoId;
  /// Tipo.
  final TipoEvidencia tipo;
  /// Foto de ruta.
  final String fotoRuta;
  /// Fecha.
  final DateTime fecha;
  /// Recibio.
  final String? recibio;
  /// Prendas.
  final int? prendas;
  /// Nota.
  final String? nota;
  /// Latitud.
  final double? latitud;
  /// Longitud.
  final double? longitud;
  /// Precisión m.
  final double? precisionM;
  /// Indica si está código verificado.
  final bool codigoVerificado;

  /// Indica si tiene ubicación.
  bool get tieneUbicacion => latitud != null && longitud != null;

  /// Crea una instancia de [EvidenciaReparto] a partir de un mapa (fila de Supabase).
  factory EvidenciaReparto.desdeMapa(Map<String, dynamic> m) => EvidenciaReparto(
        pedidoId: Json.texto(m['pedido_id']),
        tipo: TipoEvidencia.desde(m['tipo'] as String?),
        fotoRuta: Json.texto(m['foto_ruta']),
        fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
        recibio: Json.textoN(m['recibio']),
        prendas: m['prendas'] == null ? null : Json.entero(m['prendas']),
        nota: Json.textoN(m['nota']),
        latitud: Json.dblN(m['latitud']),
        longitud: Json.dblN(m['longitud']),
        precisionM: Json.dblN(m['precision_m']),
        codigoVerificado: m['codigo_verificado'] == true,
      );
}

/// Qué evidencia hace falta para que el repartidor pase de [actual] a
/// [destino]. Devuelve `null` si ese cambio no necesita foto.
///
/// La base de datos aplica la misma regla en `cambiar_estado_pedido`, así que
/// aunque alguien salte la interfaz, el pedido no avanza sin evidencia.
///
/// ```dart
/// evidenciaRequerida('en_recoleccion', 'en_revision'); // TipoEvidencia.recoleccion
/// evidenciaRequerida('en_camino', 'entregado');        // TipoEvidencia.entrega
/// evidenciaRequerida('listo', 'en_camino');            // null
/// ```
TipoEvidencia? evidenciaRequerida(String actual, String destino) {
  if (actual == 'en_recoleccion' && (destino == 'en_revision' || destino == 'en_produccion')) {
    return TipoEvidencia.recoleccion;
  }
  if (actual == 'en_camino' && destino == 'entregado') return TipoEvidencia.entrega;
  return null;
}
