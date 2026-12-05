/// Herramientas del repartidor: ordenar las paradas del día para recorrer
/// menos kilómetros, armar la ruta completa para Google Maps y mensajes
/// rápidos por WhatsApp para el cliente.
/// Lógica pura (sin Flutter) para poder probarla sola.
library;

import 'dart:math' as math;

import '../entidades/reparto.dart';

/// Distancia en línea recta entre dos puntos (fórmula de haversine), en km.
double distanciaKm(double lat1, double lng1, double lat2, double lng2) {
  const radioTierra = 6371.0;
  double rad(double g) => g * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return radioTierra * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Parada de la ruta del día del repartidor.
class ParadaRuta {
  /// Crea una instancia de [ParadaRuta].
  const ParadaRuta({required this.servicio, required this.kmDesdeAnterior});
  /// Servicio.
  final ServicioRuta servicio;

  /// Distancia en línea recta desde la parada anterior (o desde el origen).
  /// Null en la primera parada si no se conoce el origen.
  final double? kmDesdeAnterior;
}

/// Ruta ordenada del repartidor para el día, con sus paradas.
class RutaDelDia {
  /// Crea una instancia de [RutaDelDia].
  const RutaDelDia({required this.paradas, required this.sinUbicacion, required this.desdeMiUbicacion});
  /// Paradas.
  final List<ParadaRuta> paradas;

  /// Servicios pendientes cuyo cliente no marcó el punto en el mapa.
  final List<ServicioRuta> sinUbicacion;
  /// Indica si está desde mi ubicación.
  final bool desdeMiUbicacion;

  /// Kilómetros aproximados de toda la ruta.
  double get kmTotales => paradas.fold(0, (a, p) => a + (p.kmDesdeAnterior ?? 0));
  /// Indica si está vacía.
  bool get vacia => paradas.isEmpty && sinUbicacion.isEmpty;
}

/// Servicios que todavía requieren ir a un domicilio.
bool _pendiente(ServicioRuta s) =>
    s.estado.enRuta || s.fase == FaseServicio.recoleccion || s.fase == FaseServicio.entrega;

/// Ordena las paradas pendientes por "la más cercana primero" (vecino más
/// cercano). Lo que ya va en ruta siempre va primero. Si se da el origen
/// (la ubicación actual), las distancias parten de ahí.
RutaDelDia ordenarRuta(List<ServicioRuta> servicios, {double? latOrigen, double? lngOrigen}) {
  final pendientes = servicios.where(_pendiente).toList();
  final conUbicacion = pendientes.where((s) => s.tieneUbicacion).toList();
  final sinUbicacion = pendientes.where((s) => !s.tieneUbicacion).toList();
  final hayOrigen = latOrigen != null && lngOrigen != null;

  final paradas = <ParadaRuta>[];
  double? lat = latOrigen;
  double? lng = lngOrigen;

  void agregar(ServicioRuta s) {
    final km = lat == null ? null : distanciaKm(lat!, lng!, s.latitud!, s.longitud!);
    paradas.add(ParadaRuta(servicio: s, kmDesdeAnterior: km == null ? null : double.parse(km.toStringAsFixed(2))));
    lat = s.latitud;
    lng = s.longitud;
  }

  // Lo que ya está en ruta va primero (el cliente lo está esperando).
  final enRuta = conUbicacion.where((s) => s.estado.enRuta).toList();
  final resto = conUbicacion.where((s) => !s.estado.enRuta).toList();
  enRuta.forEach(agregar);

  // Si no hay origen ni nada en ruta, se empieza por la más próxima en hora.
  if (lat == null && resto.isNotEmpty) {
    resto.sort((a, b) => (a.fechaClave ?? DateTime(2100)).compareTo(b.fechaClave ?? DateTime(2100)));
    agregar(resto.removeAt(0));
  }
  while (resto.isNotEmpty) {
    var mejor = 0;
    var menor = double.infinity;
    for (var i = 0; i < resto.length; i++) {
      final d = distanciaKm(lat!, lng!, resto[i].latitud!, resto[i].longitud!);
      if (d < menor) {
        menor = d;
        mejor = i;
      }
    }
    agregar(resto.removeAt(mejor));
  }
  return RutaDelDia(paradas: paradas, sinUbicacion: sinUbicacion, desdeMiUbicacion: hayOrigen);
}

/// URL de Google Maps con toda la ruta: la última parada como destino y las
/// demás como puntos intermedios (Google acepta hasta 9).
String? urlRutaCompleta(RutaDelDia ruta) {
  final puntos = [for (final p in ruta.paradas) '${p.servicio.latitud},${p.servicio.longitud}'];
  if (puntos.isEmpty) return null;
  final destino = puntos.last;
  final intermedios = puntos.sublist(0, puntos.length - 1).take(9).toList();
  final b = StringBuffer('https://www.google.com/maps/dir/?api=1&travelmode=driving&destination=$destino');
  if (intermedios.isNotEmpty) b.write('&waypoints=${Uri.encodeComponent(intermedios.join('|'))}');
  return b.toString();
}

/// Mensajes rápidos para el cliente.
enum MensajeRapido {
  /// Voy en camino.
  enCamino('Voy en camino'),
  /// Llego en 10 minutos.
  llegoPronto('Llego en 10 minutos'),
  /// Ya estoy afuera.
  afuera('Ya estoy afuera'),
  /// No encuentro el domicilio.
  noEncuentro('No encuentro el domicilio');

  const MensajeRapido(this.titulo);
  /// Título.
  final String titulo;

  /// Mensaje listo para enviar al [cliente] sobre el pedido [numeroPedido].
  String texto(String cliente, int numeroPedido) {
    final nombre = cliente.trim().split(' ').first;
    final saludo = nombre.isEmpty ? 'Hola' : 'Hola $nombre';
    return switch (this) {
      MensajeRapido.enCamino => '$saludo, soy tu repartidor de LavaYa. Ya voy en camino por tu pedido #$numeroPedido.',
      MensajeRapido.llegoPronto => '$saludo, soy tu repartidor de LavaYa. Llego en unos 10 minutos (pedido #$numeroPedido).',
      MensajeRapido.afuera => '$saludo, ya estoy afuera de tu domicilio con tu pedido #$numeroPedido de LavaYa.',
      MensajeRapido.noEncuentro =>
        '$saludo, soy tu repartidor de LavaYa. No encuentro tu domicilio, ¿me puedes dar una referencia? (pedido #$numeroPedido)',
    };
  }
}

/// Enlace de WhatsApp con el mensaje escrito. A números de 10 dígitos se les
/// agrega la clave de México (52). Null si el teléfono no es válido.
String? urlWhatsApp(String? telefono, String mensaje) {
  final digitos = (telefono ?? '').replaceAll(RegExp(r'\D'), '');
  if (digitos.length < 10) return null;
  final numero = digitos.length == 10 ? '52$digitos' : digitos;
  return 'https://wa.me/$numero?text=${Uri.encodeComponent(mensaje)}';
}
