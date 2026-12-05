import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/tema/tema.dart';
import '../../core/tema/iconos.dart';

/// Centro de Dolores Hidalgo, Gto. (vista inicial cuando no hay coordenadas).
const centroPorDefecto = LatLng(21.1561, -100.9318);

/// Tipo de marcador en el mapa: repartidor, destino o punto elegido.
enum TipoMarcador {
  /// Posición actual del repartidor.
  repartidor,
  /// Dirección de recolección o entrega.
  destino,
  /// Punto que la persona eligió en el mapa.
  seleccion,
}

/// Marcador que se dibuja sobre el mapa de OpenStreetMap.
class MarcadorMapa {
  /// Crea una instancia de [MarcadorMapa].
  const MarcadorMapa(this.punto, this.tipo, {this.etiqueta});
  /// Punto.
  final LatLng punto;
  /// Tipo.
  final TipoMarcador tipo;
  /// Texto que se muestra al usuario.
  final String? etiqueta;
}

/// Mapa con mosaicos de OpenStreetMap (no requiere llave de API).
/// Si hay dos o más marcadores, la vista se ajusta para mostrarlos todos.
class MapaLava extends StatelessWidget {
  /// Crea una instancia de [MapaLava].
  const MapaLava({
    super.key,
    this.marcadores = const [],
    this.alto = 260,
    this.interactivo = true,
    this.alTocar,
    this.controlador,
    this.zoom = 15,
    this.linea = false,
  });

  /// Marcadores.
  final List<MarcadorMapa> marcadores;
  /// Alto.
  final double alto;
  /// Indica si está interactivo.
  final bool interactivo;
  /// Se llama al tocar.
  final void Function(LatLng punto)? alTocar;
  /// Controlador.
  final MapController? controlador;
  /// Zoom.
  final double zoom;

  /// Dibuja una línea recta entre los dos primeros marcadores.
  final bool linea;

  @override
  Widget build(BuildContext context) {
    final puntos = marcadores.map((m) => m.punto).toList();
    final ajustar = puntos.length >= 2;
    return ClipRRect(
      borderRadius: BorderRadius.circular(TemaLava.radio),
      child: SizedBox(
        height: alto,
        child: FlutterMap(
          mapController: controlador,
          options: MapOptions(
            initialCenter: puntos.isEmpty ? centroPorDefecto : puntos.first,
            initialZoom: puntos.isEmpty ? 13 : zoom,
            initialCameraFit: ajustar
                ? CameraFit.coordinates(coordinates: puntos, padding: const EdgeInsets.all(56), maxZoom: 17)
                : null,
            interactionOptions: InteractionOptions(
              flags: interactivo ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none,
            ),
            onTap: alTocar == null ? null : (_, punto) => alTocar!(punto),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'io.lavaya.app',
              maxZoom: 19,
            ),
            if (linea && puntos.length >= 2)
              PolylineLayer(polylines: [
                Polyline(
                  points: puntos.take(2).toList(),
                  strokeWidth: 4,
                  color: context.esquema.primary.withValues(alpha: 0.55),
                  pattern: StrokePattern.dashed(segments: const [10, 8]),
                ),
              ]),
            MarkerLayer(markers: [
              for (final m in marcadores)
                Marker(
                  point: m.punto,
                  width: 52,
                  height: 52,
                  alignment: m.tipo == TipoMarcador.repartidor ? Alignment.center : Alignment.topCenter,
                  child: _Pin(m),
                ),
            ]),
            RichAttributionWidget(
              alignment: AttributionAlignment.bottomLeft,
              attributions: [
                TextSourceAttribution(
                  '© OpenStreetMap',
                  onTap: () => launchUrl(Uri.parse('https://www.openstreetmap.org/copyright')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Pin extends StatelessWidget {
  const _Pin(this.m);
  final MarcadorMapa m;

  @override
  Widget build(BuildContext context) {
    final (icono, color) = switch (m.tipo) {
      TipoMarcador.repartidor => (Ic.deliveryDining, context.esquema.primary),
      TipoMarcador.destino => (Ic.home, context.colores.exito),
      TipoMarcador.seleccion => (Ic.locationOn, context.colores.peligro),
    };
    final pin = m.tipo == TipoMarcador.repartidor
        ? Container(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 3),
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 12, spreadRadius: 2)],
            ),
            padding: const EdgeInsets.all(8),
            child: Icon(icono, color: Colors.white, size: 22),
          )
        : Icon(icono == Ic.home ? Ic.locationOn : icono, color: color, size: 46);
    return Semantics(label: m.etiqueta ?? m.tipo.name, child: pin);
  }
}
