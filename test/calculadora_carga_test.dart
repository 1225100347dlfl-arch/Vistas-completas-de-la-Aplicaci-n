import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/dominio/reglas/calculadora_carga.dart';

void main() {
  group('calcularCarga', () {
    test('sin prendas es vacío y pesa 0', () {
      final r = calcularCarga({});
      expect(r.vacio, isTrue);
      expect(r.kilos, 0);
      expect(r.cargasDomesticas, 0);
    });

    test('suma pesos y redondea hacia arriba al medio kilo', () {
      // 5 playeras (0.75) + 2 pantalones (1.2) = 1.95 kg → 2.0
      final r = calcularCarga({'playera': 5, 'pantalon': 2});
      expect(r.kilosExactos, 1.95);
      expect(r.kilos, 2.0);
      expect(r.prendas, 7);
    });

    test('un valor exacto al medio kilo no sube', () {
      final r = calcularCarga({'sabanas': 5}); // 6.0 kg
      expect(r.kilos, 6.0);
    });

    test('los edredones van aparte, por pieza', () {
      final r = calcularCarga({'edredon': 2, 'toalla': 3});
      expect(r.piezasVoluminosas, 2);
      expect(r.kilos, 1.5);
      expect(r.prendas, 5);
    });

    test('ignora cantidades negativas y claves desconocidas', () {
      final r = calcularCarga({'playera': -3, 'zapato': 4});
      expect(r.vacio, isTrue);
    });

    test('cargas domésticas con un decimal (7 kg por carga)', () {
      final r = calcularCarga({'sabanas': 10}); // 12 kg
      expect(r.cargasDomesticas, 1.8);
    });
  });

  group('precioEstimadoCarga', () {
    test('kilos por precio por kilo más piezas grandes', () {
      final r = calcularCarga({'pantalon': 5, 'edredon': 1}); // 3 kg + 1 pieza
      expect(precioEstimadoCarga(r, precioKg: 28, precioPieza: 120), 204);
    });

    test('sin precio necesario devuelve null', () {
      final r = calcularCarga({'edredon': 1});
      expect(precioEstimadoCarga(r, precioKg: 28), isNull);
      expect(precioEstimadoCarga(calcularCarga({'camisa': 1})), isNull);
    });

    test('vacío cuesta 0', () {
      expect(precioEstimadoCarga(calcularCarga({}), precioKg: 28), 0);
    });
  });

  group('consejoDelDia', () {
    test('es el mismo todo el día y cambia al siguiente', () {
      final a = consejoDelDia(DateTime(2026, 11, 28, 8));
      expect(consejoDelDia(DateTime(2026, 11, 28, 23)), a);
      expect(consejoDelDia(DateTime(2026, 11, 29)), isNot(a));
    });

    test('el desfase recorre la lista sin salirse', () {
      final hoy = DateTime(2026, 11, 28);
      for (var d = -30; d < 30; d++) {
        expect(consejosLavado, contains(consejoDelDia(hoy, desfase: d)));
      }
    });
  });
}
