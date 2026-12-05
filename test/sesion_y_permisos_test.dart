import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/core/router/app_router.dart';
import 'package:lavaya/dominio/reglas/nivel_rol.dart';
import 'package:lavaya/presentacion/pantallas/shell/app_shell.dart';
import 'package:lavaya/presentacion/proveedores/sesion.dart';

import 'fakes.dart';

void main() {
  group('Sesión', () {
    late FakeAuth auth;
    late FakePerfiles perfiles;
    late SesionControlador sesion;

    setUp(() {
      auth = FakeAuth()
        ..cuentas['cliente@prueba.mx'] = ('lavaya2026', perfilDe('c1', rolCliente))
        ..cuentas['admin@prueba.mx'] = ('lavaya2026', perfilDe('a1', rolAdmin))
        ..cuentas['baja@prueba.mx'] = ('lavaya2026', perfilDe('b1', rolCliente, activo: false));
      perfiles = FakePerfiles(auth);
      sesion = SesionControlador(auth: auth, perfiles: perfiles, leerBienvenidaVista: () async => true, guardarBienvenidaVista: () async {});
    });

    tearDown(() => sesion.dispose());

    test('sin sesión guardada va a inicio de sesión', () async {
      await sesion.iniciar(minimo: Duration.zero);
      expect(sesion.estado, EstadoSesion.sinSesion);
    });

    test('iniciar sesión carga el perfil y el rol', () async {
      await sesion.iniciar(minimo: Duration.zero);
      await auth.iniciarSesion(correo: 'admin@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
      expect(sesion.estado, EstadoSesion.autenticado);
      expect(sesion.nivel, NivelRol.administrador);
      expect(sesion.puede(Permiso.gestionarUsuarios), isTrue);
    });

    test('credenciales incorrectas no abren sesión', () async {
      await sesion.iniciar(minimo: Duration.zero);
      await expectLater(auth.iniciarSesion(correo: 'admin@prueba.mx', contrasena: 'mala'), throwsA(anything));
      expect(sesion.estado, EstadoSesion.sinSesion);
    });

    test('una cuenta desactivada queda bloqueada', () async {
      await sesion.iniciar(minimo: Duration.zero);
      await auth.iniciarSesion(correo: 'baja@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
      expect(sesion.estado, EstadoSesion.inactivo);
    });

    test('el registro público siempre crea un Cliente', () async {
      auth.confirmarCorreo = false;
      await sesion.iniciar(minimo: Duration.zero);
      await auth.registrar(nombre: 'Hugo', apellidos: 'X', correo: 'hugo@prueba.mx', telefono: '4181234567', contrasena: 'lavaya2026');
      await pumpEventQueue();
      expect(sesion.nivel, NivelRol.cliente);
      expect(sesion.puede(Permiso.gestionarUsuarios), isFalse);
    });

    test('error de red al cargar el perfil muestra estado de error con reintento', () async {
      await auth.iniciarSesion(correo: 'cliente@prueba.mx', contrasena: 'lavaya2026');
      perfiles.errorAlCargar = Exception('SocketException: Failed host lookup');
      await sesion.iniciar(minimo: Duration.zero);
      expect(sesion.estado, EstadoSesion.error);
      expect(sesion.error, contains('Sin conexión'));
      perfiles.errorAlCargar = null;
      await sesion.reintentar();
      expect(sesion.estado, EstadoSesion.autenticado);
    });

    test('la bienvenida aparece solo la primera vez', () async {
      var vista = false;
      final s = SesionControlador(
        auth: auth,
        perfiles: perfiles,
        leerBienvenidaVista: () async => vista,
        guardarBienvenidaVista: () async => vista = true,
      );
      addTearDown(s.dispose);
      await s.iniciar(minimo: Duration.zero);
      expect(s.bienvenidaPendiente, isTrue);
      expect(redirigir(s.estado, null, '/login', bienvenidaPendiente: s.bienvenidaPendiente), '/bienvenida');
      await s.marcarBienvenidaVista();
      expect(vista, isTrue);
      expect(redirigir(s.estado, null, '/bienvenida', bienvenidaPendiente: s.bienvenidaPendiente), '/login');
    });

    test('cerrar sesión', () async {
      await auth.iniciarSesion(correo: 'cliente@prueba.mx', contrasena: 'lavaya2026');
      await sesion.iniciar(minimo: Duration.zero);
      await sesion.cerrarSesion();
      expect(sesion.estado, EstadoSesion.sinSesion);
      expect(sesion.perfil, isNull);
    });
  });

  group('Cambiar de usuario', () {
    late FakeAuth auth;
    late FakeCuentas cuentas;
    late SesionControlador sesion;

    setUp(() async {
      auth = FakeAuth()
        ..cuentas['cliente@prueba.mx'] = ('lavaya2026', perfilDe('c1', rolCliente))
        ..cuentas['admin@prueba.mx'] = ('lavaya2026', perfilDe('a1', rolAdmin));
      cuentas = FakeCuentas(auth);
      sesion = SesionControlador(
        auth: auth,
        perfiles: FakePerfiles(auth),
        cuentas: cuentas,
        leerBienvenidaVista: () async => true,
        guardarBienvenidaVista: () async {},
      );
      await sesion.iniciar(minimo: Duration.zero);
      await auth.iniciarSesion(correo: 'cliente@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
    });

    tearDown(() => sesion.dispose());

    test('agregar otra cuenta conserva la anterior y se vuelve con un toque', () async {
      expect(sesion.nivel, NivelRol.cliente);
      await sesion.agregarCuenta(correo: 'admin@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
      expect(sesion.nivel, NivelRol.administrador);
      expect((await sesion.cuentasGuardadas()).map((c) => c.usuarioId), containsAll(['c1', 'a1']));

      await sesion.cambiarDeCuenta('c1');
      expect(sesion.estado, EstadoSesion.autenticado);
      expect(sesion.perfil?.id, 'c1');
      expect(sesion.puede(Permiso.gestionarUsuarios), isFalse, reason: 'los permisos son los de la cuenta, no se heredan');

      await sesion.cambiarDeCuenta('a1');
      expect(sesion.nivel, NivelRol.administrador);
    });

    test('una contraseña incorrecta al agregar no cambia la cuenta actual', () async {
      await expectLater(sesion.agregarCuenta(correo: 'admin@prueba.mx', contrasena: 'mala'), throwsA(isA<ErrorApp>()));
      expect(sesion.perfil?.id, 'c1');
    });

    test('si la sesión guardada expiró se queda en la cuenta actual y la quita', () async {
      await sesion.agregarCuenta(correo: 'admin@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
      cuentas.expiradas.add('c1');
      await expectLater(sesion.cambiarDeCuenta('c1'), throwsA(isA<ErrorApp>()));
      expect(sesion.perfil?.id, 'a1');
      expect((await sesion.cuentasGuardadas()).map((c) => c.usuarioId), isNot(contains('c1')));
    });

    test('cerrar sesión quita solo la cuenta actual del teléfono', () async {
      await sesion.agregarCuenta(correo: 'admin@prueba.mx', contrasena: 'lavaya2026');
      await pumpEventQueue();
      await sesion.cerrarSesion();
      expect(sesion.estado, EstadoSesion.sinSesion);
      expect((await sesion.cuentasGuardadas()).map((c) => c.usuarioId), ['c1']);
    });
  });

  group('Navegación y permisos por rol', () {
    test('redirecciones según el estado de la sesión', () {
      expect(redirigir(EstadoSesion.iniciando, null, '/pedidos'), '/splash');
      expect(redirigir(EstadoSesion.sinSesion, null, '/pedidos'), '/login');
      expect(redirigir(EstadoSesion.sinSesion, null, '/registro'), isNull);
      expect(redirigir(EstadoSesion.autenticado, NivelRol.cliente, '/login'), '/inicio');
      expect(redirigir(EstadoSesion.recuperacion, NivelRol.cliente, '/inicio'), '/nueva-contrasena');
      expect(redirigir(EstadoSesion.inactivo, NivelRol.cliente, '/inicio'), '/cuenta-inactiva');
    });

    test('un cliente no puede abrir pantallas de administración', () {
      for (final r in ['/usuarios', '/usuarios/nuevo', '/roles', '/servicios', '/reportes', '/configuracion']) {
        expect(redirigir(EstadoSesion.autenticado, NivelRol.cliente, r), '/inicio', reason: r);
        expect(redirigir(EstadoSesion.autenticado, NivelRol.empleado, r), '/inicio', reason: r);
        expect(redirigir(EstadoSesion.autenticado, NivelRol.administrador, r), isNull, reason: r);
      }
    });

    test('la agenda es solo para el personal', () {
      expect(rutaPermitida(NivelRol.cliente, '/agenda'), isFalse);
      expect(rutaPermitida(NivelRol.empleado, '/agenda'), isTrue);
      expect(rutaPermitida(NivelRol.administrador, '/agenda'), isTrue);
    });

    test('solo el cliente crea pedidos', () {
      expect(rutaPermitida(NivelRol.cliente, '/pedidos/nuevo'), isTrue);
      expect(rutaPermitida(NivelRol.empleado, '/pedidos/nuevo'), isFalse);
      expect(rutaPermitida(NivelRol.empleado, '/pedidos/abc'), isTrue);
    });

    test('cada rol tiene su propia navegación', () {
      final cliente = destinosPara(NivelRol.cliente, amplia: false).map((d) => d.etiqueta).toList();
      expect(cliente, ['Inicio', 'Nuevo', 'Mis pedidos', 'Seguimiento', 'Perfil']);
      final repartidor = destinosPara(NivelRol.repartidor, amplia: false).map((d) => d.ruta).toList();
      expect(repartidor, ['/inicio', '/notificaciones', '/perfil']);
      final admin = destinosPara(NivelRol.administrador, amplia: true).map((d) => d.ruta).toSet();
      expect(admin, containsAll(['/inicio', '/pedidos', '/servicios', '/usuarios', '/roles', '/cotizaciones', '/notificaciones', '/reportes']));
      final empleado = destinosPara(NivelRol.empleado, amplia: true).map((d) => d.ruta);
      expect(empleado, isNot(contains('/usuarios')));
      expect(empleado, isNot(contains('/reportes')));
    });

    test('el repartidor solo abre sus servicios, sin la lista general de pedidos', () {
      expect(rutaPermitida(NivelRol.repartidor, '/reparto/abc'), isTrue);
      expect(rutaPermitida(NivelRol.repartidor, '/pedidos'), isFalse);
      expect(rutaPermitida(NivelRol.repartidor, '/cotizaciones'), isFalse);
      expect(rutaPermitida(NivelRol.repartidor, '/agenda'), isFalse);
      expect(rutaPermitida(NivelRol.repartidor, '/repartidores'), isFalse);
      expect(rutaPermitida(NivelRol.cliente, '/reparto/abc'), isFalse);
      // Un aviso que abre /pedidos/<id> lleva al repartidor a su servicio.
      const id = '0b1c2d3e-4f50-6172-8394-a5b6c7d8e9f0';
      expect(redirigir(EstadoSesion.autenticado, NivelRol.repartidor, '/pedidos/$id'), '/reparto/$id');
      expect(redirigir(EstadoSesion.autenticado, NivelRol.repartidor, '/pedidos'), '/inicio');
    });

    test('seguimiento, repartidores y calificaciones por rol', () {
      expect(rutaPermitida(NivelRol.cliente, '/seguimiento'), isTrue);
      expect(rutaPermitida(NivelRol.empleado, '/seguimiento'), isFalse);
      expect(rutaPermitida(NivelRol.empleado, '/seguimiento/abc'), isTrue);
      expect(rutaPermitida(NivelRol.cliente, '/repartidores'), isFalse);
      expect(rutaPermitida(NivelRol.empleado, '/repartidores'), isTrue);
      expect(rutaPermitida(NivelRol.cliente, '/calificaciones'), isFalse);
      expect(rutaPermitida(NivelRol.administrador, '/calificaciones'), isTrue);
      expect(rutaPermitida(NivelRol.cliente, '/catalogo'), isTrue);
    });

    test('la pestaña seleccionada coincide con la ruta más específica', () {
      final d = destinosPara(NivelRol.cliente, amplia: false);
      expect(d[indiceSeleccionado(d, '/pedidos/nuevo')].ruta, '/pedidos/nuevo');
      expect(d[indiceSeleccionado(d, '/pedidos/123')].ruta, '/pedidos');
      final a = destinosPara(NivelRol.administrador, amplia: false);
      expect(a[indiceSeleccionado(a, '/usuarios')].ruta, '/mas');
    });
  });
}
