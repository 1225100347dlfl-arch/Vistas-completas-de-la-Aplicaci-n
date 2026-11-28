import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:lavaya/core/errores.dart';
import 'package:lavaya/dominio/entidades/servicio.dart';
import 'package:lavaya/dominio/entidades/varios.dart';
import 'package:lavaya/dominio/entidades/pedido.dart';
import 'package:lavaya/servicios/comprobante_pedido.dart';
import 'package:lavaya/servicios/exportar_reporte.dart';
import 'package:lavaya/servicios/servicio_archivos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'fakes.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es_MX'));

  group('Manejo de errores', () {
    test('sin conexión', () {
      final e = traducirError(const SocketException('Failed host lookup'));
      expect(e.sinConexion, isTrue);
      expect(e.mensaje, contains('Sin conexión'));
    });

    test('reglas de negocio de PostgreSQL llegan en español', () {
      final e = traducirError(const PostgrestException(message: 'Agrega al menos un servicio antes de enviar el pedido.', code: 'P0001'));
      expect(e.mensaje, 'Agrega al menos un servicio antes de enviar el pedido.');
    });

    test('violaciones de RLS y privilegios se muestran como falta de permiso', () {
      final e = traducirError(const PostgrestException(message: 'permission denied for table pedidos', code: '42501'));
      expect(e.sinPermiso, isTrue);
      expect(e.mensaje, 'No tienes permiso para hacer esta operación.');
      final propio = traducirError(const PostgrestException(message: 'Solo administración puede ver reportes.', code: '42501'));
      expect(propio.mensaje, 'Solo administración puede ver reportes.');
    });

    test('autenticación', () {
      expect(traducirError(const AuthException('Invalid login credentials')).mensaje, 'Correo o contraseña incorrectos.');
      expect(traducirError(const AuthException('User already registered')).mensaje, 'Ya existe una cuenta con ese correo.');
      expect(traducirError(const AuthException('Email not confirmed')).mensaje, contains('Confirma tu correo'));
    });

    test('archivos', () {
      expect(traducirError(const StorageException('mime type not supported', statusCode: '415')).mensaje, contains('no está permitido'));
      expect(traducirError(const StorageException('new row violates row-level security policy', statusCode: '403')).sinPermiso, isTrue);
    });

    test('errores desconocidos no muestran detalles técnicos', () {
      expect(traducirError(StateError('x')).mensaje, 'Ocurrió un error inesperado. Inténtalo de nuevo.');
    });
  });

  group('Validación de archivos', () {
    const v = ValidadorArchivos(ConfiguracionSistema(tamanoMaxMb: 1, tiposPermitidos: ConfiguracionSistema.tiposPorDefecto));

    test('extensión y tipo MIME permitidos', () {
      expect(v.validar('foto.JPG', 1000), 'image/jpeg');
      expect(v.validar('orden.pdf', 1000), 'application/pdf');
      expect(() => v.validar('virus.exe', 10), throwsA(isA<ErrorApp>()));
      expect(() => v.validar('sin_extension', 10), throwsA(isA<ErrorApp>()));
    });

    test('límite configurable de tamaño', () {
      expect(() => v.validar('grande.png', 2 * 1024 * 1024), throwsA(isA<ErrorApp>()));
      expect(() => v.validar('vacio.png', 0), throwsA(isA<ErrorApp>()));
    });

    test('el contenido debe coincidir con la extensión', () {
      expect(v.contenidoCoincide('image/png', Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0])), isTrue);
      expect(v.contenidoCoincide('application/pdf', Uint8List.fromList([0x89, 0x50, 0x4E, 0x47])), isFalse);
      expect(v.contenidoCoincide('image/jpeg', Uint8List.fromList([0xFF, 0xD8, 0xFF])), isTrue);
    });
  });

  group('Archivos (repositorio)', () {
    test('carga, descarga con URL firmada y eliminación', () async {
      final repo = FakeArchivos();
      final a = await repo.subir(pedidoId: 'p1', nombre: 'a.pdf', bytes: Uint8List(10), mime: 'application/pdf');
      expect((await repo.dePedido('p1')).length, 1);
      expect(await repo.urlDescarga(a.rutaStorage), contains('token='));
      await repo.eliminar(a);
      expect(await repo.dePedido('p1'), isEmpty);
    });
  });

  group('Servicios', () {
    test('crear y editar servicios', () async {
      final repo = FakeServicios();
      await repo.guardar(const Servicio(id: 'n', nombre: 'Lavado de tenis', descripcion: '', unidad: 'par'));
      expect((await repo.listar()).any((s) => s.nombre == 'Lavado de tenis'), isTrue);
      await repo.guardar(const Servicio(id: 'n', nombre: 'Lavado de tenis', descripcion: 'De tela', unidad: 'par'), id: 'n');
      expect((await repo.listar()).firstWhere((s) => s.id == 'n').descripcion, 'De tela');
      await expectLater(repo.guardar(const Servicio(id: 'x', nombre: 'ab', descripcion: '', unidad: 'kg')), throwsA(isA<ErrorApp>()));
    });

    test('los servicios desactivados no aparecen para pedidos nuevos', () async {
      final activos = await FakeServicios().listar(soloActivos: true);
      expect(activos.any((s) => !s.activo), isFalse);
    });

    test('el mapa enviado a Supabase no incluye columnas protegidas', () {
      final m = servicioLavado.aMapa();
      expect(m.keys, isNot(contains('id')));
      expect(m.keys, isNot(contains('fecha_creacion')));
      expect(m['estado_activo'], isTrue);
    });
  });

  group('Cotizaciones', () {
    test('crear, aceptar una vez y no dos', () async {
      final repo = FakeCotizaciones();
      await repo.crear('p1', {'d1': 150, 'd2': 180}, 'Incluye desmanchado');
      final c = (await repo.dePedido('p1')).single;
      expect(c.precioEstimado, 330);
      await repo.responder(c.id, aceptar: true);
      await expectLater(repo.responder(c.id, aceptar: true), throwsA(isA<ErrorApp>()));
    });

    test('versiones y rechazo', () async {
      final repo = FakeCotizaciones();
      await repo.crear('p1', {'d1': 100}, null);
      await repo.responder('q1', aceptar: false, comentario: 'Muy caro');
      await repo.crear('p1', {'d1': 90}, null);
      expect((await repo.dePedido('p1')).map((c) => c.version), [1, 2]);
      await expectLater(repo.crear('p1', {'d1': -1}, null), throwsA(isA<ErrorApp>()));
    });
  });

  group('Comprobante PDF', () {
    test('genera un PDF válido con servicios, pagos y saldo', () async {
      final p = Pedido.desdeMapa({
        'id': 'p', 'numero_pedido': 1024, 'cliente_id': 'c', 'estado': 'listo', 'fecha_creacion': '2030-01-01T00:00:00Z',
        'total': 330, 'metodo_pago': 'efectivo',
        'cliente': {'nombre': 'Carla', 'apellidos': 'Uno'},
        'detalles': [
          {'id': 'd', 'servicio_id': 's', 'cantidad': 6, 'precio_unitario_aprobado': 55, 'subtotal': 330,
           'material': 'Algodón', 'servicio': {'nombre': 'Lavado', 'unidad': 'kg'}},
        ],
        'pagos': [
          {'id': 'x', 'pedido_id': 'p', 'monto': 100, 'estado': 'confirmado', 'metodo': 'efectivo', 'fecha_creacion': '2030-01-02T00:00:00Z'},
          {'id': 'y', 'pedido_id': 'p', 'monto': 230, 'estado': 'pendiente', 'metodo': 'transferencia', 'fecha_creacion': '2030-01-03T00:00:00Z'},
        ],
      });
      expect(p.saldo, 230, reason: 'el pago por verificar no reduce el saldo');
      final bytes = await const ComprobantePedido().generar(p, ahora: DateTime(2030, 1, 4));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
      expect(bytes.length, greaterThan(1000));
    });
  });

  group('Reportes', () {
    test('CSV con ventas aprobadas separadas de cotizaciones', () {
      final r = ReporteDatos({
        'resumen': {'pedidos': 2, 'ventas_aprobadas': 330, 'cobrado': 0, 'cotizado_pendiente': 120},
        'pedidos': [
          {'numero': 1002, 'fecha': '2030-01-02T10:00:00Z', 'cliente': 'Carla "C" Uno', 'estado': 'entregado', 'total_aprobado': 330},
          {'numero': 1001, 'fecha': '2030-01-01T10:00:00Z', 'cliente': 'Hugo', 'estado': 'cotizado', 'total_aprobado': null},
        ],
      }, desde: DateTime(2030), hasta: DateTime(2030, 1, 31));
      expect(r.ventasAprobadas, 330);
      expect(r.cotizadoPendiente, 120);
      final csv = const ExportadorReporte().csv(r).split('\n');
      expect(csv.first, 'Numero,Fecha,Cliente,Estado,Total aprobado');
      expect(csv[1], contains('"Carla ""C"" Uno"'));
      expect(csv[1], contains('"330.00"'));
      expect(csv[2], endsWith('""'), reason: 'una cotización pendiente no tiene total aprobado');
    });
  });
}
