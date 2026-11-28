import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/dominio/entidades/pago.dart';
import 'package:lavaya/dominio/reglas/borrador_pedido.dart';
import 'package:lavaya/presentacion/pantallas/pedidos/asistente_controlador.dart';

import 'fakes.dart';

void main() {
  group('Métodos de pago', () {
    test('el pago en línea aparece inactivo y no se puede activar sin integración', () async {
      final repo = FakePagos();
      expect((await repo.metodos()).map((m) => m.clave), isNot(contains('pago_en_linea')));
      expect((await repo.metodos(soloActivos: false)).length, 4);
      await expectLater(
          repo.actualizarMetodo('pago_en_linea', nombre: 'x', descripcion: '', activo: true), throwsA(isA<ErrorApp>()));
    });

    test('transferencia: el cliente informa, queda por verificar y el personal confirma', () async {
      final cliente = FakePagos(total: 100);
      await expectLater(cliente.informar('p1', referencia: 'AB', monto: 50), throwsA(isA<ErrorApp>()));
      await expectLater(cliente.informar('p1', referencia: 'SPEI-1', monto: 150), throwsA(isA<ErrorApp>()));
      await cliente.informar('p1', referencia: 'SPEI-1', monto: 100);
      expect(EstadoCobro.calcular(total: 100, pagos: cliente.pagos), EstadoCobro.porVerificar);
      await expectLater(cliente.confirmar(cliente.pagos.single.id), throwsA(isA<ErrorApp>()),
          reason: 'el cliente no puede confirmar su propio pago');

      cliente.esPersonal = true; // el empleado asignado revisa
      await cliente.confirmar(cliente.pagos.single.id);
      expect(EstadoCobro.calcular(total: 100, pagos: cliente.pagos), EstadoCobro.pagado);
      await expectLater(cliente.confirmar(cliente.pagos.single.id), throwsA(isA<ErrorApp>()), reason: 'no se confirma dos veces');
    });

    test('efectivo: solo el personal registra pagos y nunca más que el saldo', () async {
      final repo = FakePagos(total: 100, metodoPedido: 'efectivo');
      await expectLater(repo.informar('p1', referencia: 'xxxx', monto: 10), throwsA(isA<ErrorApp>()));
      await expectLater(repo.registrar('p1', metodo: 'efectivo', monto: 100), throwsA(isA<ErrorApp>()));
      repo.esPersonal = true;
      await expectLater(repo.registrar('p1', metodo: 'pago_en_linea', monto: 10), throwsA(isA<ErrorApp>()));
      await repo.registrar('p1', metodo: 'efectivo', monto: 70);
      await expectLater(repo.registrar('p1', metodo: 'tarjeta_entrega', monto: 40), throwsA(isA<ErrorApp>()));
      await repo.registrar('p1', metodo: 'tarjeta_entrega', monto: 30);
      expect(EstadoCobro.calcular(total: 100, pagos: repo.pagos), EstadoCobro.pagado);
    });

    test('no se cambia el método con un pago en curso', () async {
      final repo = FakePagos();
      await repo.cambiarMetodo('p1', 'efectivo');
      expect(repo.metodoPedido, 'efectivo');
      await expectLater(repo.cambiarMetodo('p1', 'pago_en_linea'), throwsA(isA<ErrorApp>()));
      repo.metodoPedido = 'transferencia';
      await repo.informar('p1', referencia: 'SPEI-9', monto: 10);
      await expectLater(repo.cambiarMetodo('p1', 'efectivo'), throwsA(isA<ErrorApp>()));
    });

    test('el asistente guarda el método elegido con el borrador', () async {
      final pedidos = FakePedidos();
      final c = AsistentePedidoControlador(pedidos: pedidos, archivos: FakeArchivos());
      addTearDown(c.dispose);
      c.cambiarMetodoPago('transferencia');
      c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 2));
      final id = await c.guardarBorrador();
      expect(pedidos.pedidos[id]!.metodoPago, 'transferencia');
      c.cambiarMetodoPago('tarjeta_entrega');
      await c.guardarBorrador();
      expect(pedidos.metodosGuardados[id], 'tarjeta_entrega');
    });
  });
}
