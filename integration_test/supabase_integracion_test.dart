import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/datos/repositorios/auth_y_perfiles_supabase.dart';
import 'package:lavaya/datos/repositorios/otros_supabase.dart';
import 'package:lavaya/datos/repositorios/pedidos_supabase.dart';
import 'package:lavaya/dominio/reglas/borrador_pedido.dart';
import 'package:lavaya/dominio/reglas/estados_pedido.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Pruebas de integración contra un proyecto REAL de Supabase de pruebas
/// (nunca producción). Necesitan:
///
///   --dart-define=SUPABASE_URL=...  --dart-define=SUPABASE_ANON_KEY=...
///   --dart-define=CLIENTE1_CORREO=... --dart-define=CLIENTE1_PASS=...
///   --dart-define=CLIENTE2_CORREO=... --dart-define=CLIENTE2_PASS=...
///   --dart-define=EMPLEADO_CORREO=... --dart-define=EMPLEADO_PASS=...
///
/// (cuentas ya creadas y confirmadas; el empleado con rol Empleado).
/// Ejecutar en un emulador o teléfono:
///   flutter test integration_test --dart-define-from-file=env/pruebas.json
const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_ANON_KEY');
const _c1 = String.fromEnvironment('CLIENTE1_CORREO');
const _c1p = String.fromEnvironment('CLIENTE1_PASS');
const _c2 = String.fromEnvironment('CLIENTE2_CORREO');
const _c2p = String.fromEnvironment('CLIENTE2_PASS');
const _e = String.fromEnvironment('EMPLEADO_CORREO');
const _ep = String.fromEnvironment('EMPLEADO_PASS');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final sinConfig = _url.isEmpty || _key.isEmpty || _c1.isEmpty || _c2.isEmpty || _e.isEmpty;

  late SupabaseClient db;

  Future<void> entrar(String correo, String pass) async {
    await db.auth.signOut();
    await db.auth.signInWithPassword(email: correo, password: pass);
  }

  setUpAll(() async {
    if (sinConfig) return;
    db = SupabaseClient(_url, _key, authOptions: const AuthClientOptions(autoRefreshToken: false));
  });

  testWidgets('flujo completo: pedido → cotización → aceptación, con RLS y Realtime', (t) async {
    final pedidos = PedidosRepositorioSupabase(db);
    final cotizaciones = CotizacionesRepositorioSupabase(db);
    final archivos = ArchivosRepositorioSupabase(db);
    final servicios = ServiciosRepositorioSupabase(db);

    // Cliente 1 crea un borrador con un detalle y un archivo.
    await entrar(_c1, _c1p);
    final catalogo = await servicios.listar(soloActivos: true);
    expect(catalogo, isNotEmpty, reason: 'ejecuta la migración de datos iniciales');
    final id = await pedidos.crearBorrador(comentarios: 'Prueba de integración');
    await expectLater(pedidos.enviar(id), throwsA(isA<ErrorApp>()), reason: 'no se envía sin detalles');
    await pedidos.sincronizarDetalles(id, [LineaBorrador(servicio: catalogo.first, cantidad: 3, material: 'Algodón')]);

    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 0]);
    final archivo = await archivos.subir(pedidoId: id, nombre: 'prueba.png', bytes: png, mime: 'image/png');
    final url = await archivos.urlDescarga(archivo.rutaStorage);
    expect(url, contains('token='), reason: 'URL firmada con vencimiento');

    // Realtime: el cliente escucha sus pedidos.
    final cambios = <void>[];
    final sub = TiempoRealSupabase(db).cambios('pedidos', columna: 'id', valor: id).listen(cambios.add);
    await Future<void>.delayed(const Duration(seconds: 2));
    await pedidos.enviar(id);
    expect((await pedidos.obtener(id)).estado, EstadoPedido.recibido);
    await Future<void>.delayed(const Duration(seconds: 3));
    expect(cambios, isNotEmpty, reason: 'Realtime avisó del cambio de estado');
    await sub.cancel();

    // Cliente 2 no ve el pedido ni su archivo.
    await entrar(_c2, _c2p);
    expect((await db.from('pedidos').select('id').eq('id', id)), isEmpty);
    await expectLater(archivos.urlDescarga(archivo.rutaStorage), throwsA(isA<ErrorApp>()));
    await expectLater(pedidos.cancelar(id, 'no es mío'), throwsA(isA<ErrorApp>()));

    // Empleado: revisa y cotiza.
    await entrar(_e, _ep);
    await pedidos.cambiarEstado(id, EstadoPedido.enRevision);
    final p = await pedidos.obtener(id);
    await cotizaciones.crear(id, {for (final d in p.detalles) d.id: 20}, 'Prueba');
    await expectLater(db.from('cotizaciones').update({'precio_estimado': 1}).eq('pedido_id', id), throwsA(anything),
        reason: 'nadie edita cotizaciones directamente');

    // Cliente 1 acepta; no puede aceptar dos veces.
    await entrar(_c1, _c1p);
    final cot = (await cotizaciones.dePedido(id)).first;
    await cotizaciones.responder(cot.id, aceptar: true);
    await expectLater(cotizaciones.responder(cot.id, aceptar: true), throwsA(isA<ErrorApp>()));
    final confirmado = await pedidos.obtener(id);
    expect(confirmado.estado, EstadoPedido.confirmado);
    expect(confirmado.total, 60);
    expect((await pedidos.historial(id)).length, greaterThanOrEqualTo(4));

    // Notificaciones: el cliente recibió la cotización.
    final n = await db.from('notificaciones').select('tipo').eq('pedido_id', id);
    expect(n.map((e) => e['tipo']), contains('cotizacion_nueva'));

    // El cliente no puede cambiar su propio rol.
    await expectLater(
      db.from('perfiles').update({'rol_id': 1}).eq('id', db.auth.currentUser!.id),
      throwsA(anything),
    );
    await db.auth.signOut();
  }, skip: sinConfig);

  testWidgets('registro público siempre crea un Cliente', (t) async {
    final correo = 'prueba${DateTime.now().millisecondsSinceEpoch}@example.com';
    final auth = AuthRepositorioSupabase(db);
    try {
      await auth.registrar(nombre: 'Prueba', apellidos: 'Integración', correo: correo, telefono: '4181234567', contrasena: 'lavaya2026');
    } on ErrorApp catch (e) {
      // Con confirmación de correo activa y límite de envíos, Supabase puede rechazar el alta.
      markTestSkipped('No se pudo registrar: ${e.mensaje}');
      return;
    }
    if (db.auth.currentUser == null) {
      markTestSkipped('El proyecto exige confirmar el correo; se verifica el rol con las pruebas SQL.');
      return;
    }
    final perfil = await PerfilesRepositorioSupabase(db).miPerfil();
    expect(perfil!.rol.nombre, 'Cliente');
  }, skip: sinConfig);
}
