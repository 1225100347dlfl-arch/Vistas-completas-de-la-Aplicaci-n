import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/tema/tema.dart';
import 'package:lavaya/dominio/entidades/varios.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:lavaya/dominio/repositorios/repositorios.dart';
import 'package:lavaya/dominio/reglas/nivel_rol.dart';
import 'package:lavaya/presentacion/componentes/componentes.dart';
import 'package:lavaya/presentacion/pantallas/auth/auth_pantallas.dart';
import 'package:lavaya/presentacion/proveedores/base.dart';
import 'package:lavaya/presentacion/proveedores/datos.dart';
import 'package:lavaya/presentacion/proveedores/sesion.dart';

import 'fakes.dart';

Widget _app(Widget hijo, {List<Override> overrides = const []}) => ProviderScope(
      overrides: overrides,
      child: MaterialApp(theme: TemaLava.claro(), home: hijo),
    );

void main() {
  late FakeAuth auth;

  setUp(() {
    auth = FakeAuth()..cuentas['cliente@prueba.mx'] = ('lavaya2026', perfilDe('c1', rolCliente));
  });

  List<Override> base() => [
        authRepoProvider.overrideWithValue(auth),
        perfilesRepoProvider.overrideWithValue(FakePerfiles(auth)),
      ];

  group('Inicio de sesión', () {
    testWidgets('valida campos vacíos sin llamar al servidor', (t) async {
      await t.pumpWidget(_app(const LoginPantalla(), overrides: base()));
      await t.tap(find.byKey(const Key('login_entrar')));
      await t.pumpAndSettle();
      expect(find.text('Escribe tu correo'), findsOneWidget);
      expect(find.text('Escribe tu contraseña'), findsOneWidget);
      expect(auth.usuarioId, isNull);
    });

    testWidgets('muestra un error comprensible con credenciales incorrectas', (t) async {
      await t.pumpWidget(_app(const LoginPantalla(), overrides: base()));
      await t.enterText(find.byKey(const Key('login_correo')), 'cliente@prueba.mx');
      await t.enterText(find.descendant(of: find.byKey(const Key('login_contrasena')), matching: find.byType(TextFormField)), 'mala');
      await t.tap(find.byKey(const Key('login_entrar')));
      await t.pumpAndSettle();
      expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    });

    testWidgets('inicia sesión con datos correctos', (t) async {
      await t.pumpWidget(_app(const LoginPantalla(), overrides: base()));
      await t.enterText(find.byKey(const Key('login_correo')), 'cliente@prueba.mx');
      await t.enterText(find.descendant(of: find.byKey(const Key('login_contrasena')), matching: find.byType(TextFormField)), 'lavaya2026');
      await t.tap(find.byKey(const Key('login_entrar')));
      await t.pumpAndSettle();
      expect(auth.usuarioId, 'c1');
    });

    testWidgets('mostrar u ocultar contraseña', (t) async {
      await t.pumpWidget(_app(const LoginPantalla(), overrides: base()));
      expect(find.byTooltip('Mostrar contraseña'), findsOneWidget);
      await t.tap(find.byTooltip('Mostrar contraseña'));
      await t.pump();
      expect(find.byTooltip('Ocultar contraseña'), findsOneWidget);
    });
  });

  group('Registro', () {
    Future<void> llenar(WidgetTester t, {String confirmacion = 'lavaya2026'}) async {
      Finder campo(String k) => find.descendant(of: find.byKey(Key(k)), matching: find.byType(TextFormField));
      await t.enterText(find.byKey(const Key('registro_nombre')), 'Hugo');
      await t.enterText(find.byKey(const Key('registro_apellidos')), 'Hernández');
      await t.enterText(find.byKey(const Key('registro_correo')), 'hugo@prueba.mx');
      await t.enterText(find.byKey(const Key('registro_telefono')), '4181234567');
      await t.enterText(campo('registro_contrasena'), 'lavaya2026');
      await t.enterText(campo('registro_confirmacion'), confirmacion);
    }

    testWidgets('exige aceptar términos y que las contraseñas coincidan', (t) async {
      t.view.physicalSize = const Size(1200, 2600);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(_app(const RegistroPantalla(), overrides: base()));
      await llenar(t, confirmacion: 'otra2026');
      await t.tap(find.byKey(const Key('registro_crear')));
      await t.pumpAndSettle();
      expect(find.text('Las contraseñas no coinciden'), findsOneWidget);
      expect(find.text('Debes aceptar los términos para continuar'), findsOneWidget);
      expect(auth.registros, 0);
    });

    testWidgets('registra con Supabase Auth y avisa de la confirmación por correo', (t) async {
      t.view.physicalSize = const Size(1200, 2600);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(_app(const RegistroPantalla(), overrides: base()));
      await llenar(t);
      await t.tap(find.byKey(const Key('registro_terminos')));
      await t.tap(find.byKey(const Key('registro_crear')));
      await t.pumpAndSettle();
      expect(auth.registros, 1);
      expect(auth.ultimoRolSolicitado, NivelRol.cliente);
      expect(find.text('Revisa tu correo'), findsOneWidget);
    });

    testWidgets('elegir repartidor se envía como solicitud y avisa que requiere aprobación', (t) async {
      t.view.physicalSize = const Size(1200, 3000);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(_app(const RegistroPantalla(), overrides: base()));
      await llenar(t);
      await t.tap(find.byKey(const Key('registro_tipo_repartidor')));
      await t.pump();
      expect(find.textContaining('Un administrador revisará tu solicitud'), findsOneWidget);
      await t.tap(find.byKey(const Key('registro_terminos')));
      await t.tap(find.byKey(const Key('registro_crear')));
      await t.pumpAndSettle();
      expect(auth.ultimoRolSolicitado, NivelRol.repartidor);
      expect(find.textContaining('en revisión'), findsOneWidget);
    });
  });

  testWidgets('recuperar contraseña envía el enlace', (t) async {
    await t.pumpWidget(_app(const RecuperarPantalla(), overrides: base()));
    await t.enterText(find.byKey(const Key('recuperar_correo')), 'cliente@prueba.mx');
    await t.tap(find.byKey(const Key('recuperar_enviar')));
    await t.pumpAndSettle();
    expect(auth.ultimoCorreoRecuperacion, 'cliente@prueba.mx');
    expect(find.textContaining('recibirás un correo'), findsOneWidget);
  });

  group('Componentes', () {
    testWidgets('BotonAccion evita envíos duplicados', (t) async {
      var llamadas = 0;
      final terminar = Completer<void>();
      await t.pumpWidget(_app(Scaffold(
        body: BotonAccion(
          texto: 'Enviar',
          alPresionar: () async {
            llamadas++;
            await terminar.future;
          },
        ),
      )));
      await t.tap(find.text('Enviar'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.tap(find.byType(BotonAccion));
      await t.pump();
      expect(llamadas, 1);
      terminar.complete();
      await t.pumpAndSettle();
      expect(find.text('Enviar'), findsOneWidget);
    });

    testWidgets('VistaError explica la falta de conexión y permite reintentar', (t) async {
      var reintentos = 0;
      await t.pumpWidget(_app(Scaffold(
        body: VistaError(error: Exception('SocketException: Failed host lookup'), alReintentar: () => reintentos++),
      )));
      expect(find.text('Sin conexión'), findsOneWidget);
      await t.tap(find.text('Reintentar'));
      expect(reintentos, 1);
    });

    testWidgets('ChipEstado en modo claro y oscuro', (t) async {
      for (final tema in [TemaLava.claro(), TemaLava.oscuro()]) {
        await t.pumpWidget(MaterialApp(theme: tema, home: const Scaffold(body: ChipEstado(EstadoPedido.enProduccion))));
        expect(find.text('En producción'), findsOneWidget);
      }
    });
  });

  group('Notificaciones en tiempo real', () {
    testWidgets('el contador de no leídas se actualiza con los cambios', (t) async {
      final notifs = FakeNotificaciones()
        ..actuales = [
          Notificacion(id: 'n1', titulo: 'Nueva cotización', mensaje: 'x', tipo: 'cotizacion_nueva', leida: false, fecha: DateTime(2030)),
          Notificacion(id: 'n2', titulo: 'Pedido listo', mensaje: 'y', tipo: 'pedido_listo', leida: true, fecha: DateTime(2030)),
        ];
      await auth.iniciarSesion(correo: 'cliente@prueba.mx', contrasena: 'lavaya2026');
      final contenedor = ProviderContainer(overrides: [...base(), notificacionesRepoProvider.overrideWithValue(notifs)]);
      addTearDown(contenedor.dispose);
      await contenedor.read(sesionProvider).iniciar(minimo: Duration.zero);
      final sub = contenedor.listen(noLeidasProvider, (_, __) {});
      addTearDown(sub.close);
      await t.pump();
      expect(contenedor.read(noLeidasProvider), 1);

      // Otro dispositivo marca todo como leído → llega por Realtime.
      await notifs.marcarLeidas();
      await t.pump();
      expect(contenedor.read(noLeidasProvider), 0);

      // Llega una notificación nueva.
      notifs.emitir([
        ...notifs.actuales,
        Notificacion(id: 'n3', titulo: 'Pedido entregado', mensaje: 'z', tipo: 'pedido_entregado', leida: false, fecha: DateTime(2030)),
      ]);
      await t.pump();
      expect(contenedor.read(noLeidasProvider), 1);
    });

    testWidgets('las listas se recargan cuando Realtime avisa de un cambio', (t) async {
      final pedidos = FakePedidos();
      final tiempoReal = FakeTiempoReal();
      final contenedor = ProviderContainer(overrides: [
        pedidosRepoProvider.overrideWithValue(pedidos),
        tiempoRealProvider.overrideWithValue(tiempoReal),
      ]);
      addTearDown(contenedor.dispose);
      const filtro = FiltroPedidosPrueba.todos;
      final sub = contenedor.listen(pedidosProvider(filtro), (_, __) {});
      addTearDown(sub.close);
      await t.pump();
      expect(contenedor.read(pedidosProvider(filtro)).maybeWhen(data: (l) => l.length, orElse: () => -1), 0);

      await pedidos.crearBorrador();
      tiempoReal.simularCambio('pedidos');
      await t.pump(const Duration(milliseconds: 400));
      await t.pump();
      expect(contenedor.read(pedidosProvider(filtro)).maybeWhen(data: (l) => l.length, orElse: () => -1), 1);
    });
  });
}

class FiltroPedidosPrueba {
  static const todos = FiltroPedidos();
}
