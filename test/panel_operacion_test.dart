import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/dominio/entidades/reparto.dart';
import 'package:lavaya/dominio/entidades/varios.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/reglas/panel_operacion.dart';

ServicioRuta _s(String id, EstadoPedido e, FaseServicio f, {DateTime? rec, DateTime? ent}) =>
    ServicioRuta(pedidoId: id, numero: 1, estado: e, fase: f, fechaRecoleccion: rec, fechaEntrega: ent);

void main() {
  group('accionesPendientesAdmin', () {
    test('solo incluye lo que tiene pendientes y en orden de urgencia', () {
      final r = const ResumenDashboard({'pedidos_nuevos': 2, 'cotizaciones_pendientes': 1, 'sin_repartidor': 0});
      final a = accionesPendientesAdmin(r, solicitudes: 1, pagosPorVerificar: 3);
      expect(a.map((x) => x.clave).toList(), ['pedidos_nuevos', 'pagos', 'solicitudes', 'cotizaciones_pendientes']);
      expect(a.first.texto, 'pedidos nuevos por revisar');
      expect(a[2].ruta, '/usuarios');
    });

    test('usa singular cuando es uno', () {
      final a = accionesPendientesAdmin(const ResumenDashboard({'sin_repartidor': 1}));
      expect(a.single.texto, 'pedido a domicilio sin repartidor');
    });

    test('sin pendientes devuelve lista vacía', () {
      expect(accionesPendientesAdmin(const ResumenDashboard({})), isEmpty);
    });
  });

  group('siguienteParada', () {
    test('lo que va en ruta tiene prioridad', () {
      final l = [
        _s('a', EstadoPedido.recibido, FaseServicio.recoleccion, rec: DateTime(2026, 1, 1)),
        _s('b', EstadoPedido.enCamino, FaseServicio.entrega, ent: DateTime(2026, 2, 1)),
      ];
      expect(siguienteParada(l)?.pedidoId, 'b');
    });

    test('si nada va en ruta, la fecha más próxima; ignora sucursal y terminados', () {
      final l = [
        _s('a', EstadoPedido.enProduccion, FaseServicio.enSucursal),
        _s('b', EstadoPedido.listo, FaseServicio.entrega, ent: DateTime(2026, 3, 5)),
        _s('c', EstadoPedido.recibido, FaseServicio.recoleccion, rec: DateTime(2026, 3, 2)),
        _s('d', EstadoPedido.entregado, FaseServicio.terminado),
      ];
      expect(siguienteParada(l)?.pedidoId, 'c');
    });

    test('sin servicios pendientes es null', () {
      expect(siguienteParada([_s('d', EstadoPedido.entregado, FaseServicio.terminado)]), isNull);
    });
  });

  group('progresoDelDia', () {
    test('cuenta entregados contra el total del día', () {
      final p = progresoDelDia(const ResumenDashboard(
          {'entregados_hoy': 3, 'por_recoger': 1, 'por_entregar': 1, 'en_ruta': 1}));
      expect(p.hechos, 3);
      expect(p.total, 6);
      expect(p.fraccion, 0.5);
      expect(p.completo, isFalse);
    });

    test('sin servicios no divide entre cero', () {
      final p = progresoDelDia(const ResumenDashboard({}));
      expect(p.fraccion, 0);
      expect(p.completo, isFalse);
    });

    test('completo cuando ya no queda nada', () {
      expect(progresoDelDia(const ResumenDashboard({'entregados_hoy': 4})).completo, isTrue);
    });
  });
}
