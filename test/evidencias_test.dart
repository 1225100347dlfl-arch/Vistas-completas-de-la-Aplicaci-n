import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lavaya/dominio/entidades/evidencia.dart';
import 'package:lavaya/presentacion/componentes/estrellas.dart';
import 'package:lavaya/servicios/servicio_camara.dart';

/// Reglas de evidencias del reparto (las mismas que valida la base de datos)
/// y utilidades de fotos y calificación.
void main() {
  group('evidencia requerida', () {
    test('al dejar la ropa en sucursal se pide la de recolección', () {
      expect(evidenciaRequerida('en_recoleccion', 'en_revision'), TipoEvidencia.recoleccion);
      expect(evidenciaRequerida('en_recoleccion', 'en_produccion'), TipoEvidencia.recoleccion);
    });
    test('al confirmar la entrega se pide la de entrega', () {
      expect(evidenciaRequerida('en_camino', 'entregado'), TipoEvidencia.entrega);
    });
    test('iniciar la ruta no pide evidencia', () {
      expect(evidenciaRequerida('recibido', 'en_recoleccion'), isNull);
      expect(evidenciaRequerida('listo', 'en_camino'), isNull);
    });
  });

  test('lee la evidencia que devuelve la base', () {
    final e = EvidenciaReparto.desdeMapa({
      'pedido_id': 'p1',
      'tipo': 'entrega',
      'foto_ruta': 'p1/entrega-x.jpg',
      'fecha': '2026-11-30T18:00:00Z',
      'recibio': 'Carla',
      'prendas': 12,
      'latitud': 21.15,
      'longitud': -100.93,
      'codigo_verificado': true,
    });
    expect(e.tipo, TipoEvidencia.entrega);
    expect(e.recibio, 'Carla');
    expect(e.prendas, 12);
    expect(e.tieneUbicacion, isTrue);
    expect(e.codigoVerificado, isTrue);
  });

  test('detecta el formato real de la foto', () {
    expect(ServicioCamara.extensionDe(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])), 'png');
    expect(ServicioCamara.extensionDe(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])), 'jpg');
    expect(
      ServicioCamara.extensionDe(Uint8List.fromList('RIFF\x00\x00\x00\x00WEBPVP8 '.codeUnits)),
      'webp',
    );
  });

  test('el comentario de la calificación une etiquetas y texto (máx. 500)', () {
    expect(componerComentario(const [], '  '), isNull);
    expect(componerComentario(const ['Puntual', 'Buen aroma'], 'Todo bien'), 'Puntual · Buen aroma\nTodo bien');
    expect(componerComentario(const [], 'x' * 600)!.length, 500);
  });
}
