import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/dominio/entidades/reparto.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/reglas/ruta_repartidor.dart';

ServicioRuta _s(String id, double? lat, double? lng,
        {EstadoPedido e = EstadoPedido.recibido, FaseServicio f = FaseServicio.recoleccion, DateTime? rec}) =>
    ServicioRuta(
      pedidoId: id,
      numero: 1001,
      estado: e,
      fase: f,
      latitud: lat,
      longitud: lng,
      fechaRecoleccion: rec,
      clienteNombre: 'Ana López',
    );

void main() {
  test('distanciaKm: Dolores Hidalgo a Guanajuato capital ≈ 39 km en línea recta', () {
    final d = distanciaKm(21.1561, -100.9318, 21.0190, -101.2574);
    expect(d, greaterThan(35));
    expect(d, lessThan(40));
    expect(distanciaKm(21, -100, 21, -100), 0);
  });

  group('ordenarRuta', () {
    // Tres puntos en línea: A (oeste), B (centro), C (este).
    final a = _s('A', 21.15, -100.95, rec: DateTime(2026, 1, 1, 12));
    final b = _s('B', 21.15, -100.93, rec: DateTime(2026, 1, 1, 9));
    final c = _s('C', 21.15, -100.91, rec: DateTime(2026, 1, 1, 10));

    test('sin origen empieza por la hora más próxima y luego la más cercana', () {
      final r = ordenarRuta([a, c, b]);
      expect(r.paradas.map((p) => p.servicio.pedidoId), ['B', 'A', 'C']);
      expect(r.paradas.first.kmDesdeAnterior, isNull);
      expect(r.desdeMiUbicacion, isFalse);
    });

    test('con mi ubicación al oeste recorre de oeste a este', () {
      final r = ordenarRuta([c, b, a], latOrigen: 21.15, lngOrigen: -100.97);
      expect(r.paradas.map((p) => p.servicio.pedidoId), ['A', 'B', 'C']);
      expect(r.kmTotales, greaterThan(5));
      expect(r.desdeMiUbicacion, isTrue);
    });

    test('lo que ya va en ruta siempre es primero', () {
      final enCamino = _s('X', 21.15, -100.91, e: EstadoPedido.enCamino, f: FaseServicio.entrega);
      final r = ordenarRuta([a, enCamino], latOrigen: 21.15, lngOrigen: -100.95);
      expect(r.paradas.first.servicio.pedidoId, 'X');
    });

    test('separa los que no tienen ubicación e ignora sucursal y terminados', () {
      final sinMapa = _s('S', null, null);
      final sucursal = _s('P', 21.1, -100.9, e: EstadoPedido.enProduccion, f: FaseServicio.enSucursal);
      final hecho = _s('H', 21.1, -100.9, e: EstadoPedido.entregado, f: FaseServicio.terminado);
      final r = ordenarRuta([a, sinMapa, sucursal, hecho]);
      expect(r.paradas.map((p) => p.servicio.pedidoId), ['A']);
      expect(r.sinUbicacion.single.pedidoId, 'S');
    });
  });

  test('urlRutaCompleta usa la última parada como destino y las demás como intermedias', () {
    final r = ordenarRuta([
      _s('A', 21.0, -100.0, rec: DateTime(2026, 1, 1, 8)),
      _s('B', 21.0, -100.01),
      _s('C', 21.0, -100.02),
    ]);
    final url = urlRutaCompleta(r)!;
    expect(url, contains('destination=21.0,-100.02'));
    expect(Uri.parse(url).queryParameters['waypoints'], '21.0,-100.0|21.0,-100.01');
    expect(urlRutaCompleta(ordenarRuta([])), isNull);
  });

  group('WhatsApp', () {
    test('agrega 52 a números de 10 dígitos y codifica el texto', () {
      final url = urlWhatsApp('418 123 4567', 'Hola Ana')!;
      expect(url, 'https://wa.me/524181234567?text=Hola%20Ana');
    });

    test('número inválido devuelve null', () {
      expect(urlWhatsApp('123', 'x'), isNull);
      expect(urlWhatsApp(null, 'x'), isNull);
    });

    test('los mensajes usan el primer nombre y el número de pedido', () {
      final t = MensajeRapido.afuera.texto('Ana López', 1001);
      expect(t, startsWith('Hola Ana,'));
      expect(t, contains('#1001'));
    });
  });
}
