import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/dominio/entidades/direccion.dart';
import 'package:lavaya/dominio/reglas/borrador_pedido.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/presentacion/pantallas/pedidos/asistente_controlador.dart';
import 'package:lavaya/servicios/servicio_archivos.dart';

import 'fakes.dart';

void main() {
  late FakePedidos pedidos;
  late FakeArchivos archivos;
  late AsistentePedidoControlador c;

  setUp(() {
    pedidos = FakePedidos();
    archivos = FakeArchivos();
    c = AsistentePedidoControlador(pedidos: pedidos, archivos: archivos, reloj: () => DateTime(2030, 1, 5));
  });

  tearDown(() => c.dispose());

  test('agregar y quitar detalles del pedido', () {
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 6, material: 'Algodón'));
    c.agregarLinea(const LineaBorrador(servicio: servicioPlanchado, cantidad: 10));
    expect(c.lineas.length, 2);
    c.reemplazarLinea(1, const LineaBorrador(servicio: servicioPlanchado, cantidad: 12));
    expect(c.lineas[1].cantidad, 12);
    c.quitarLinea(0);
    expect(c.lineas.single.servicio.id, servicioPlanchado.id);
    expect(c.cambiosSinGuardar, isTrue);
  });

  test('no avanza del paso de servicios sin detalles', () {
    expect(c.siguiente(), isTrue); // paso 1 → 2 (sin entrega, sin errores)
    expect(c.paso, 1);
    expect(c.siguiente(), isFalse, reason: 'sin servicios no se puede continuar');
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 3));
    expect(c.siguiente(), isTrue);
  });

  test('a domicilio exige dirección y fecha/hora de recolección', () {
    c.cambiarRequiereEntrega(true);
    expect(c.pasoValido(0), isFalse);
    c.cambiarDireccion(const Direccion(
        id: 'dir1', alias: 'Casa', direccion: 'Hidalgo 45', ciudad: 'Dolores', estado: 'Gto', codigoPostal: '37800'));
    expect(c.pasoValido(0), isFalse, reason: 'falta la recolección');
    c.cambiarRecoleccion(DateTime(2030, 1, 5, 0, 10));
    expect(c.pasoValido(0), isFalse, reason: 'menos de 30 minutos');
    c.cambiarRecoleccion(DateTime(2030, 1, 6, 9));
    expect(c.pasoValido(0), isTrue);
  });

  test('la recolección y las notas llegan al borrador; se muestra el precio estimado', () async {
    c.cambiarRequiereEntrega(true);
    c.cambiarDireccion(const Direccion(
        id: 'dir1', alias: 'Casa', direccion: 'Hidalgo 45', ciudad: 'Dolores', estado: 'Gto', codigoPostal: '37800'));
    c.cambiarRecoleccion(DateTime(2030, 1, 6, 9));
    c.cambiarNotasRepartidor('Tocar el timbre');
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 4));
    expect(c.precioEstimadoActual, 112);
    final id = await c.guardarBorrador();
    expect(pedidos.recolecciones[id], DateTime(2030, 1, 6, 9));
    expect((await pedidos.obtener(id)).notasRepartidor, 'Tocar el timbre');
  });

  test('irAPaso no deja saltar pasos con errores', () {
    c.irAPaso(3);
    expect(c.paso, 1, reason: 'se detiene en el paso de servicios porque está vacío');
  });

  test('guardar borrador crea el pedido y sincroniza los detalles', () async {
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 6));
    final id = await c.guardarBorrador();
    expect(pedidos.pedidos[id]!.estado, EstadoPedido.borrador);
    expect(c.lineas.single.idServidor, isNotNull);
    expect(c.cambiosSinGuardar, isFalse);

    // Quitar y volver a guardar deja la base igual que el asistente.
    c.agregarLinea(const LineaBorrador(servicio: servicioPlanchado, cantidad: 4));
    c.quitarLinea(0);
    await c.guardarBorrador();
    expect(pedidos.detalles[id]!.map((l) => l.servicio.id), [servicioPlanchado.id]);
  });

  test('adjuntar archivos crea el borrador primero y permite quitarlos antes de enviar', () async {
    await c.adjuntar([ArchivoSeleccionado(nombre: 'mancha.jpg', bytes: Uint8List.fromList([0xFF, 0xD8, 0xFF, 1]), mime: 'image/jpeg')]);
    expect(c.pedidoId, isNotNull);
    expect(c.archivos.single.nombreOriginal, 'mancha.jpg');
    await c.quitarArchivo(c.archivos.single);
    expect(c.archivos, isEmpty);
  });

  test('enviar valida, guarda y envía; no se puede enviar sin servicios', () async {
    await expectLater(c.enviar(), throwsA(isA<ErrorApp>()));
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 6));
    final id = await c.enviar();
    expect(pedidos.enviados, [id]);
    expect(pedidos.pedidos[id]!.estado, EstadoPedido.recibido);
  });

  test('no permite servicios inactivos', () async {
    c.agregarLinea(const LineaBorrador(servicio: servicioInactivo, cantidad: 1));
    expect(c.pasoValido(1), isFalse);
    await expectLater(c.enviar(), throwsA(isA<ErrorApp>()));
    c.quitarInactivos();
    expect(c.lineas, isEmpty);
  });

  test('evita operaciones duplicadas mientras hay una en curso', () async {
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 1));
    final primera = c.guardarBorrador();
    await expectLater(c.guardarBorrador(), throwsA(isA<ErrorApp>()));
    await primera;
  });

  test('la estimación se pide al servidor con datos reales', () async {
    c.agregarLinea(const LineaBorrador(servicio: servicioLavado, cantidad: 6));
    await c.actualizarEstimacion();
    expect(pedidos.llamadasEstimar, greaterThan(0));
    expect(c.estimacion!.estimada, isTrue);
  });

  test('repetir pedido: carga un borrador existente', () async {
    final id = await pedidos.crearBorrador(comentarios: 'Igual que la vez pasada');
    await pedidos.sincronizarDetalles(id, const [LineaBorrador(servicio: servicioLavado, cantidad: 6)]);
    // El fake no devuelve detalles en obtener(); se comprueba que carga datos generales.
    await c.cargarBorrador(id, [servicioLavado, servicioPlanchado], const []);
    expect(c.errorCarga, isNull);
    expect(c.pedidoId, id);
    expect(c.comentarios, 'Igual que la vez pasada');
  });

  test('no se puede editar como borrador un pedido ya enviado', () async {
    final id = await pedidos.crearBorrador();
    await pedidos.sincronizarDetalles(id, const [LineaBorrador(servicio: servicioLavado, cantidad: 1)]);
    await pedidos.enviar(id);
    await c.cargarBorrador(id, const [], const []);
    expect(c.errorCarga, isA<ErrorApp>());
  });
}
