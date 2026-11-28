
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/presentacion/proveedores/base.dart';
import 'package:lavaya/presentacion/proveedores/sesion.dart';
import 'package:lavaya/presentacion/proveedores/ubicacion.dart';
import 'package:lavaya/servicios/servicio_ubicacion.dart';

import 'fakes.dart';

/// Compartir ubicación: solo con pedidos en ruta, se detiene al terminar.
void main() {
  late FakeReparto reparto;
  late FakeUbicacion gps;
  late ProviderContainer c;

  setUp(() {
    reparto = FakeReparto();
    gps = FakeUbicacion();
    final auth = FakeAuth();
    c = ProviderContainer(overrides: [
      repartoRepoProvider.overrideWithValue(reparto),
      fuenteUbicacionProvider.overrideWithValue(gps),
      sesionProvider.overrideWith((ref) => SesionControlador(
            auth: auth,
            perfiles: FakePerfiles(auth),
            leerBienvenidaVista: () async => true,
            guardarBienvenidaVista: () async {},
          )),
    ]);
  });

  tearDown(() => c.dispose());

  test('sin pedidos en ruta no se comparte nada', () async {
    final n = c.read(compartirUbicacionProvider.notifier);
    n.sincronizar({});
    gps.controlador.add(const PosicionGps(21.15, -100.93));
    await Future<void>.delayed(Duration.zero);
    expect(c.read(compartirUbicacionProvider).activo, isFalse);
    expect(reparto.ubicaciones, isEmpty);
  });

  test('con un pedido en ruta envía la posición y al terminar se detiene', () async {
    final n = c.read(compartirUbicacionProvider.notifier);
    n.sincronizar({'p1'});
    await Future<void>.delayed(Duration.zero);
    gps.controlador.add(const PosicionGps(21.15, -100.93));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(reparto.ubicaciones, [('p1', 21.15, -100.93)]);
    expect(c.read(compartirUbicacionProvider).ultimoEnvio, isNotNull);

    // Posiciones muy seguidas se agrupan (intervalo mínimo).
    gps.controlador.add(const PosicionGps(21.16, -100.94));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(reparto.ubicaciones.length, 1);

    // Se entregó: ya no hay pedidos en ruta.
    n.sincronizar({});
    gps.controlador.add(const PosicionGps(21.17, -100.95));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(reparto.ubicaciones.length, 1);
    expect(c.read(compartirUbicacionProvider).activo, isFalse);
  });

  test('un error de GPS se muestra sin detener la app', () async {
    gps.error = const ErrorApp('Activa la ubicación (GPS) del teléfono para continuar.');
    c.read(compartirUbicacionProvider.notifier).sincronizar({'p1'});
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(c.read(compartirUbicacionProvider).error, contains('GPS'));
  });

  test('si el servidor rechaza la posición (pedido ya no está en ruta) se informa', () async {
    reparto.errorUbicacion = const ErrorApp('Solo se comparte la ubicación mientras el pedido está en ruta.');
    c.read(compartirUbicacionProvider.notifier).sincronizar({'p1'});
    await c.read(compartirUbicacionProvider.notifier).enviarAhora();
    expect(c.read(compartirUbicacionProvider).error, contains('en ruta'));
  });
}
