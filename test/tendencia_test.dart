import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/reglas/tendencia.dart';

void main() {
  group('porDiaDesdeReporte', () {
    test('lee fechas y conteos, ignora basura', () {
      final m = porDiaDesdeReporte([
        {'fecha': '2026-11-27', 'pedidos': 3},
        {'fecha': '2026-11-28', 'pedidos': '2'},
        {'fecha': 'no-es-fecha', 'pedidos': 9},
        'basura',
      ]);
      expect(m[DateTime(2026, 11, 27)], 3);
      expect(m[DateTime(2026, 11, 28)], 2);
      expect(m.length, 2);
    });

    test('si no es lista devuelve vacío', () {
      expect(porDiaDesdeReporte(null), isEmpty);
    });
  });

  group('tendenciaSemanal', () {
    final hoy = DateTime(2026, 11, 28, 15, 30);

    test('serie de 7 días terminando hoy y total de la semana anterior', () {
      final t = tendenciaSemanal({
        DateTime(2026, 11, 28): 4, // hoy
        DateTime(2026, 11, 22): 1, // hace 6 días (primer valor)
        DateTime(2026, 11, 21): 5, // hace 7 días (semana anterior)
        DateTime(2026, 11, 15): 3, // hace 13 días (semana anterior)
        DateTime(2026, 11, 14): 99, // fuera del rango
      }, hoy);
      expect(t.serie, [1, 0, 0, 0, 0, 0, 4]);
      expect(t.total, 5);
      expect(t.anterior, 8);
      expect(t.cambio!.round(), -38);
      expect(t.maximo, 4);
    });

    test('sin semana anterior no hay porcentaje', () {
      final t = tendenciaSemanal({DateTime(2026, 11, 28): 2}, hoy);
      expect(t.cambio, isNull);
    });
  });

  group('flujo por etapa', () {
    test('cuenta solo etapas activas e incluye ceros', () {
      final c = contarPorEtapa([
        EstadoPedido.recibido,
        EstadoPedido.recibido,
        EstadoPedido.listo,
        EstadoPedido.entregado,
      ]);
      expect(c.length, etapasFlujo.length);
      expect(c[EstadoPedido.recibido], 2);
      expect(c[EstadoPedido.listo], 1);
      expect(c[EstadoPedido.enCamino], 0);
      expect(c.containsKey(EstadoPedido.entregado), isFalse);
    });

    test('cuello de botella es la etapa con más de un pedido y más carga', () {
      final c = contarPorEtapa([
        EstadoPedido.enProduccion,
        EstadoPedido.enProduccion,
        EstadoPedido.enProduccion,
        EstadoPedido.recibido,
        EstadoPedido.recibido,
      ]);
      expect(cuelloDeBotella(c), EstadoPedido.enProduccion);
    });

    test('con un pedido por etapa no hay cuello de botella', () {
      expect(cuelloDeBotella(contarPorEtapa([EstadoPedido.recibido, EstadoPedido.listo])), isNull);
    });
  });
}
