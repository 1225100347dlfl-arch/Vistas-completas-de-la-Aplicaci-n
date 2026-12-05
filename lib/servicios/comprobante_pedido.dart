import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/formato.dart';
import '../dominio/entidades/pago.dart';
import '../dominio/entidades/pedido.dart';

/// Comprobante del pedido en PDF: servicios con precios aprobados, total,
/// pagos confirmados y saldo. No es una factura fiscal (CFDI) y lo indica.
class ComprobantePedido {
  /// Crea una instancia de [ComprobantePedido].
  const ComprobantePedido();

  /// Genera el comprobante del pedido en PDF.
  Future<Uint8List> generar(Pedido p, {DateTime? ahora}) async {
    final doc = pw.Document(title: 'Comprobante pedido ${p.numero}', author: 'LavaYa');
    final azul = PdfColor.fromHex('#2362B0');
    final gris = PdfColor.fromHex('#5B6B84');
    final confirmados = p.pagos.where((x) => x.estado == EstadoPago.confirmado).toList();

    pw.Widget fila(String a, String b, {bool fuerte = false}) => pw.Padding(
          padding: const pw.EdgeInsets.symmetric(vertical: 2),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(a, style: pw.TextStyle(color: gris))),
            pw.Text(b, style: pw.TextStyle(fontWeight: fuerte ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ]),
        );

    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.letter,
      margin: const pw.EdgeInsets.all(36),
      build: (context) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Row(children: [
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('LavaYa', style: pw.TextStyle(fontSize: 24, fontWeight: pw.FontWeight.bold, color: azul)),
              pw.Text('Comprobante de pedido', style: pw.TextStyle(color: gris)),
            ]),
          ),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('Pedido #${p.numero}', style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
            pw.Text('Emitido: ${Formato.fechaHora(ahora ?? DateTime.now())}', style: pw.TextStyle(color: gris, fontSize: 9)),
          ]),
        ]),
        pw.Divider(color: azul, thickness: 2),
        pw.SizedBox(height: 6),
        if (p.clienteNombre != null) fila('Cliente', p.clienteNombre!),
        fila('Fecha del pedido', Formato.fecha(p.fechaEnvio ?? p.fechaCreacion)),
        fila('Estado', p.estado.etiqueta),
        fila('Entrega', p.fechaEntregaConfirmada == null ? 'Por confirmar' : Formato.fecha(p.fechaEntregaConfirmada)),
        if (p.requiereEntrega && p.direccionEntrega != null) fila('Dirección', p.direccionEntrega!),
        fila('Método de pago', MetodoPago.nombreDe(p.metodoPago)),
        pw.SizedBox(height: 14),
        pw.TableHelper.fromTextArray(
          headers: ['Servicio', 'Detalle', 'Cantidad', 'Precio', 'Importe'],
          data: [
            for (final d in p.detalles)
              [
                d.servicioNombre,
                [d.descripcionCorta, if (d.especificaciones != null) d.especificaciones!].where((s) => s.isNotEmpty).join(' · '),
                '${Formato.cantidad(d.cantidad)} ${d.unidad}',
                d.precioUnitarioAprobado == null ? '—' : Formato.dinero(d.precioUnitarioAprobado),
                d.precioUnitarioAprobado == null ? '—' : Formato.dinero(d.subtotal),
              ],
          ],
          headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
          headerDecoration: pw.BoxDecoration(color: azul),
          cellStyle: const pw.TextStyle(fontSize: 9),
          columnWidths: {
            0: const pw.FlexColumnWidth(2),
            1: const pw.FlexColumnWidth(3),
            2: const pw.FlexColumnWidth(1.3),
            3: const pw.FlexColumnWidth(1.3),
            4: const pw.FlexColumnWidth(1.3),
          },
        ),
        pw.SizedBox(height: 10),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.SizedBox(
            width: 240,
            child: pw.Column(children: [
              fila('Total aprobado', p.tieneTotalAprobado ? Formato.dinero(p.total) : 'Pendiente de cotización', fuerte: true),
              fila('Pagado (confirmado)', Formato.dinero(p.totalPagado)),
              fila('Saldo', Formato.dinero(p.tieneTotalAprobado ? p.saldo : 0), fuerte: true),
            ]),
          ),
        ),
        if (confirmados.isNotEmpty) ...[
          pw.SizedBox(height: 14),
          pw.Text('Pagos confirmados', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          for (final x in confirmados)
            fila('${Formato.fechaCorta(x.fechaConfirmacion ?? x.fechaCreacion)} · ${MetodoPago.nombreDe(x.metodo)}'
                '${x.referencia == null ? '' : ' · ${x.referencia}'}', Formato.dinero(x.monto)),
        ],
        pw.Spacer(),
        pw.Text(
          'Este documento es un comprobante del pedido y no sustituye una factura fiscal (CFDI). '
          'Los pagos mostrados son únicamente los confirmados por LavaYa.',
          style: pw.TextStyle(fontSize: 8, color: gris),
        ),
      ]),
    ));
    return doc.save();
  }

  /// Abre el menú del sistema para compartir el comprobante.
  Future<void> compartir(Pedido p) async {
    await Printing.sharePdf(bytes: await generar(p), filename: 'lavaya-pedido-${p.numero}.pdf');
  }
}
