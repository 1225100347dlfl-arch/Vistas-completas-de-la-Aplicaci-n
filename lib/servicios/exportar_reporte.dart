import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/formato.dart';
import '../dominio/reglas/estados_pedido.dart';

/// Datos del reporte ya interpretados (vienen de public.reporte_pedidos).
class ReporteDatos {
  /// Crea una instancia de [ReporteDatos].
  ReporteDatos(this.crudo, {required this.desde, required this.hasta, this.filtros = '', this.porMetodo = const []});

  /// Crudo.
  final Map<String, dynamic> crudo;
  /// Fecha inicial del periodo.
  final DateTime desde;
  /// Fecha final del periodo.
  final DateTime hasta;
  /// Filtros.
  final String filtros;

  /// Cobrado y por verificar por método de pago (public.reporte_pagos).
  final List<Map<String, dynamic>> porMetodo;

  /// Totales generales del reporte.
  Map<String, dynamic> get resumen => Json.mapa(crudo['resumen']) ?? const {};
  /// Pedidos agrupados por estado.
  List<Map<String, dynamic>> get porEstado => Json.lista(crudo['por_estado']);
  /// Ventas agrupadas por servicio.
  List<Map<String, dynamic>> get porServicio => Json.lista(crudo['por_servicio']);
  /// Ventas agrupadas por cliente.
  List<Map<String, dynamic>> get porCliente => Json.lista(crudo['por_cliente']);
  /// Pedidos agrupados por día.
  List<Map<String, dynamic>> get porDia => Json.lista(crudo['por_dia']);
  /// Lista de pedidos del periodo.
  List<Map<String, dynamic>> get pedidos => Json.lista(crudo['pedidos']);

  /// Número de pedidos del periodo.
  int get totalPedidos => Json.entero(resumen['pedidos']);
  /// Suma de los totales aprobados.
  double get ventasAprobadas => Json.dbl(resumen['ventas_aprobadas']);
  /// Suma de los pagos confirmados.
  double get cobrado => Json.dbl(resumen['cobrado']);
  /// Monto cotizado que el cliente aún no acepta.
  double get cotizadoPendiente => Json.dbl(resumen['cotizado_pendiente']);
}

/// Genera el PDF de un reporte y el texto CSV para copiar a Excel.
class ExportadorReporte {
  /// Crea una instancia de [ExportadorReporte].
  const ExportadorReporte();

  /// CSV de los pedidos del reporte (se puede pegar en Excel o Sheets).
  String csv(ReporteDatos r) {
    String c(Object? v) {
      final s = (v ?? '').toString().replaceAll('"', '""');
      return '"$s"';
    }

    final b = StringBuffer('Numero,Fecha,Cliente,Estado,Total aprobado\n');
    for (final p in r.pedidos) {
      b.writeln([
        c(p['numero']),
        c(Formato.fechaCorta(Json.fecha(p['fecha']))),
        c(p['cliente']),
        c(EstadoPedido.desde(p['estado'] as String?).etiqueta),
        c(p['total_aprobado'] == null ? '' : Json.dbl(p['total_aprobado']).toStringAsFixed(2)),
      ].join(','));
    }
    return b.toString();
  }

  /// Genera el reporte en PDF.
  Future<Uint8List> pdf(ReporteDatos r) async {
    final doc = pw.Document(title: 'Reporte LavaYa', author: 'LavaYa');
    final azul = PdfColor.fromHex('#2362B0');

    pw.Widget tabla(List<String> encabezados, List<List<String>> filas) => pw.TableHelper.fromTextArray(
          headers: encabezados,
          data: filas,
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: azul),
          cellStyle: const pw.TextStyle(fontSize: 9),
          cellAlignment: pw.Alignment.centerLeft,
        );

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(32),
      build: (context) => [
        pw.Text('LavaYa · Reporte de pedidos',
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold, color: azul)),
        pw.SizedBox(height: 4),
        pw.Text('Periodo: ${Formato.fechaCorta(r.desde)} al ${Formato.fechaCorta(r.hasta)}'
            '${r.filtros.isEmpty ? '' : '  ·  ${r.filtros}'}'),
        pw.SizedBox(height: 14),
        tabla(['Indicador', 'Valor'], [
          ['Pedidos', '${r.totalPedidos}'],
          ['Entregados', '${Json.entero(r.resumen['entregados'])}'],
          ['Cancelados', '${Json.entero(r.resumen['cancelados'])}'],
          ['Ventas aprobadas (cotización aceptada)', Formato.dinero(r.ventasAprobadas)],
          ['Cobrado (pagos confirmados)', Formato.dinero(r.cobrado)],
          ['Cotizaciones pendientes (no son ventas)', Formato.dinero(r.cotizadoPendiente)],
        ]),
        pw.SizedBox(height: 16),
        if (r.porMetodo.isNotEmpty) ...[
          pw.Text('Cobro por método de pago', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          tabla(['Método', 'Pagos confirmados', 'Cobrado', 'Por verificar'], [
            for (final m in r.porMetodo)
              ['${m['metodo']}', '${m['confirmados']}', Formato.dinero(Json.dbl(m['cobrado'])), Formato.dinero(Json.dbl(m['por_verificar']))],
          ]),
          pw.SizedBox(height: 16),
        ],
        pw.Text('Por estado', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        tabla(['Estado', 'Pedidos'], [
          for (final e in r.porEstado) [EstadoPedido.desde(e['estado'] as String?).etiqueta, '${e['pedidos']}'],
        ]),
        pw.SizedBox(height: 16),
        pw.Text('Por servicio', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        tabla(['Servicio', 'Cantidad', 'Pedidos', 'Importe aprobado'], [
          for (final s in r.porServicio)
            [
              '${s['servicio']}',
              '${Formato.cantidad(Json.dbl(s['cantidad']))} ${s['unidad'] ?? ''}',
              '${s['pedidos']}',
              Formato.dinero(Json.dblN(s['importe_aprobado']) ?? 0),
            ],
        ]),
        pw.SizedBox(height: 16),
        pw.Text('Clientes con más pedidos', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        tabla(['Cliente', 'Pedidos', 'Importe aprobado'], [
          for (final c in r.porCliente)
            ['${c['cliente']}'.trim().isEmpty ? '${c['correo']}' : '${c['cliente']}', '${c['pedidos']}',
             Formato.dinero(Json.dbl(c['importe_aprobado']))],
        ]),
        pw.SizedBox(height: 16),
        pw.Text('Pedidos', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 6),
        tabla(['Número', 'Fecha', 'Cliente', 'Estado', 'Total aprobado'], [
          for (final p in r.pedidos)
            [
              '#${p['numero']}',
              Formato.fechaCorta(Json.fecha(p['fecha'])),
              '${p['cliente']}',
              EstadoPedido.desde(p['estado'] as String?).etiqueta,
              p['total_aprobado'] == null ? '—' : Formato.dinero(Json.dbl(p['total_aprobado'])),
            ],
        ]),
      ],
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: pw.Text('Página ${context.pageNumber} de ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      ),
    ));
    return doc.save();
  }

  /// Genera el PDF y abre el menú para compartirlo.
  Future<void> compartirPdf(ReporteDatos r) async {
    final bytes = await pdf(r);
    await Printing.sharePdf(
      bytes: bytes,
      filename: 'reporte-lavaya-${Formato.fechaIso(r.desde)}-${Formato.fechaIso(r.hasta)}.pdf',
    );
  }
}
