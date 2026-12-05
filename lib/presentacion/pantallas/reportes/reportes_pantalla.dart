import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/agenda_satisfaccion.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/repositorios/repositorios.dart';
import '../../../servicios/exportar_reporte.dart';
import '../../componentes/componentes.dart';
import '../../componentes/estrellas.dart';
import '../../componentes/graficas.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Reportes (administración). Distingue claramente:
///  - Ventas aprobadas: pedidos con cotización aceptada (no cancelados).
///  - Cobrado: pagos confirmados (tabla pagos; hoy no hay integración de pagos).
///  - Cotizaciones pendientes: NO son ventas.
class ReportesPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [ReportesPantalla].
  const ReportesPantalla({super.key});

  @override
  ConsumerState<ReportesPantalla> createState() => _ReportesPantallaState();
}

class _ReportesPantallaState extends ConsumerState<ReportesPantalla> {
  late DateTimeRange _rango = () {
    final hoy = DateTime.now();
    return DateTimeRange(start: DateTime(hoy.year, hoy.month, 1), end: DateTime(hoy.year, hoy.month, hoy.day));
  }();
  EstadoPedido? _estado;
  Perfil? _cliente;
  Servicio? _servicio;
  ReporteDatos? _reporte;
  Satisfaccion? _satisfaccion;
  Object? _error;
  bool _cargando = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _generar());
  }

  String get _descripcionFiltros => [
        if (_estado != null) 'Estado: ${_estado!.etiqueta}',
        if (_cliente != null) 'Cliente: ${_cliente!.nombreCompleto}',
        if (_servicio != null) 'Servicio: ${_servicio!.nombre}',
      ].join(' · ');

  Future<void> _generar() async {
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final porMetodo = await ref.read(pagosRepoProvider).reportePorMetodo(_rango.start, _rango.end);
      final satisfaccion = await ref.read(reportesRepoProvider).satisfaccion(_rango.start, _rango.end);
      final crudo = await ref.read(reportesRepoProvider).reporte(FiltroReporte(
            desde: _rango.start,
            hasta: _rango.end,
            estado: _estado,
            clienteId: _cliente?.id,
            servicioId: _servicio?.id,
          ));
      if (mounted) {
        setState(() => _satisfaccion = satisfaccion);
        setState(() => _reporte = ReporteDatos(crudo,
            desde: _rango.start, hasta: _rango.end, filtros: _descripcionFiltros, porMetodo: porMetodo));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final clientes = ref.watch(clientesProvider).maybeWhen(data: (l) => l, orElse: () => const <Perfil>[]);
    final servicios = ref.watch(serviciosProvider(false)).maybeWhen(data: (l) => l, orElse: () => const <Servicio>[]);
    final r = _reporte;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes'),
        actions: [
          IconButton(
            tooltip: 'Copiar CSV (para Excel)',
            onPressed: r == null
                ? null
                : () async {
                    await Clipboard.setData(ClipboardData(text: const ExportadorReporte().csv(r)));
                    if (context.mounted) mostrarExito(context, 'CSV copiado: pégalo en Excel o Google Sheets');
                  },
            icon: const Icon(Ic.tableView),
          ),
          IconButton(
            tooltip: 'Exportar PDF',
            onPressed: r == null ? null : () => ejecutarConAviso(context, () => const ExportadorReporte().compartirPdf(r)),
            icon: const Icon(Ic.pictureAsPdf),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Centrado(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Filtros', style: context.textos.titleMedium),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final hoy = DateTime.now();
                    final n = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(hoy.year - 5),
                      lastDate: DateTime(hoy.year, hoy.month, hoy.day),
                      initialDateRange: _rango,
                    );
                    if (n != null) setState(() => _rango = n);
                  },
                  icon: const Icon(Ic.dateRange),
                  label: Text('${Formato.fechaCorta(_rango.start)} – ${Formato.fechaCorta(_rango.end)}'),
                ),
                const SizedBox(height: 10),
                Wrap(spacing: 10, runSpacing: 10, children: [
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<EstadoPedido?>(
                      initialValue: _estado,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Estado'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Todos')),
                        for (final e in EstadoPedido.values.where((e) => e != EstadoPedido.borrador))
                          DropdownMenuItem(value: e, child: Text(e.etiqueta)),
                      ],
                      onChanged: (v) => setState(() => _estado = v),
                    ),
                  ),
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<Perfil?>(
                      initialValue: _cliente,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Cliente'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Todos')),
                        for (final c in clientes)
                          DropdownMenuItem(value: c, child: Text(c.nombreCompleto, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _cliente = v),
                    ),
                  ),
                  SizedBox(
                    width: 240,
                    child: DropdownButtonFormField<Servicio?>(
                      initialValue: _servicio,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Servicio'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Todos')),
                        for (final s in servicios)
                          DropdownMenuItem(value: s, child: Text(s.nombre, overflow: TextOverflow.ellipsis)),
                      ],
                      onChanged: (v) => setState(() => _servicio = v),
                    ),
                  ),
                ]),
                const SizedBox(height: 12),
                BotonAccion(texto: 'Generar reporte', icono: Ic.insights, alPresionar: _generar),
              ]),
            ),
            const SizedBox(height: 16),
            if (_cargando)
              const VistaCargando(mensaje: 'Calculando…')
            else if (_error != null)
              VistaError(error: _error!, alReintentar: _generar)
            else if (r != null)
              _Resultado(r: r),
            if (!_cargando && _error == null && _satisfaccion != null) ...[
              const SizedBox(height: 12),
              _SeccionSatisfaccion(s: _satisfaccion!),
            ],
          ]),
        ),
      ]),
    );
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({required this.r});
  final ReporteDatos r;

  @override
  Widget build(BuildContext context) {
    if (r.totalPedidos == 0) {
      return const VistaVacia(icono: Ic.insights, titulo: 'Sin pedidos en el periodo');
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      CuadriculaDatos(hijos: [
        TarjetaDato(icono: Ic.receiptLong, valor: '${r.totalPedidos}', etiqueta: 'Pedidos'),
        TarjetaDato(
          icono: Ic.verified,
          valor: Formato.dinero(r.ventasAprobadas),
          etiqueta: 'Ventas aprobadas (cotización aceptada)',
          color: context.colores.exito,
        ),
        TarjetaDato(
          icono: Ic.payments,
          valor: Formato.dinero(r.cobrado),
          etiqueta: 'Cobrado (pagos confirmados)',
          color: context.colores.info,
        ),
        TarjetaDato(
          icono: Ic.requestQuote,
          valor: Formato.dinero(r.cotizadoPendiente),
          etiqueta: 'Cotizaciones pendientes (no son ventas)',
          color: context.colores.atencion,
        ),
      ]),
      const SizedBox(height: 16),
      if (r.porMetodo.isNotEmpty) ...[
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Cobro por método de pago', style: context.textos.titleMedium),
            const SizedBox(height: 8),
            BarrasHorizontales(
              color: context.colores.exito,
              datos: [
                for (final m in r.porMetodo)
                  DatoGrafica('${m['metodo']}', Json.dbl(m['cobrado']), texto: Formato.dinero(Json.dbl(m['cobrado']))),
              ],
            ),
            const Divider(height: 24),
            _Tabla(
              encabezados: const ['Método', 'Confirmados', 'Cobrado', 'Por verificar'],
              filas: [
                for (final m in r.porMetodo)
                  ['${m['metodo']}', '${m['confirmados']}', Formato.dinero(Json.dbl(m['cobrado'])), Formato.dinero(Json.dbl(m['por_verificar']))],
              ],
            ),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pedidos por día', style: context.textos.titleMedium),
          const SizedBox(height: 12),
          ColumnasVerticales(datos: [
            for (final d in r.porDia)
              DatoGrafica(_diaMes(Json.fecha(d['fecha'])), Json.dbl(d['pedidos'])),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pedidos por estado', style: context.textos.titleMedium),
          const SizedBox(height: 8),
          BarrasHorizontales(datos: [
            for (final e in r.porEstado)
              DatoGrafica(EstadoPedido.desde(e['estado'] as String?).etiqueta, Json.dbl(e['pedidos'])),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Servicios', style: context.textos.titleMedium),
          const SizedBox(height: 8),
          BarrasHorizontales(
            color: context.esquema.secondary,
            datos: [
              for (final s in r.porServicio)
                DatoGrafica('${s['servicio']}', Json.dbl(s['pedidos']), texto: '${s['pedidos']} ped.'),
            ],
          ),
          const Divider(height: 24),
          _Tabla(
            encabezados: const ['Servicio', 'Cantidad', 'Pedidos', 'Importe aprobado'],
            filas: [
              for (final s in r.porServicio)
                [
                  '${s['servicio']}',
                  '${Formato.cantidad(Json.dbl(s['cantidad']))} ${s['unidad'] ?? ''}',
                  '${s['pedidos']}',
                  Formato.dinero(Json.dblN(s['importe_aprobado']) ?? 0),
                ],
            ],
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Clientes con más pedidos', style: context.textos.titleMedium),
          const SizedBox(height: 8),
          _Tabla(
            encabezados: const ['Cliente', 'Pedidos', 'Importe aprobado'],
            filas: [
              for (final c in r.porCliente)
                [
                  '${c['cliente']}'.trim().isEmpty ? '${c['correo']}' : '${c['cliente']}',
                  '${c['pedidos']}',
                  Formato.dinero(Json.dbl(c['importe_aprobado'])),
                ],
            ],
          ),
        ]),
      ),
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pedidos (${r.pedidos.length})', style: context.textos.titleMedium),
          const SizedBox(height: 8),
          _Tabla(
            encabezados: const ['Número', 'Fecha', 'Cliente', 'Estado', 'Total aprobado'],
            filas: [
              for (final p in r.pedidos.take(100))
                [
                  '#${p['numero']}',
                  Formato.fechaCorta(Json.fecha(p['fecha'])),
                  '${p['cliente']}',
                  EstadoPedido.desde(p['estado'] as String?).etiqueta,
                  p['total_aprobado'] == null ? '—' : Formato.dinero(Json.dbl(p['total_aprobado'])),
                ],
            ],
          ),
          if (r.pedidos.length > 100)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Se muestran 100 pedidos; el PDF y el CSV incluyen todos.',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            ),
        ]),
      ),
    ]);
  }
}

String _diaMes(DateTime? f) => f == null ? '?' : '${f.day}/${f.month}';

class _Tabla extends StatelessWidget {
  const _Tabla({required this.encabezados, required this.filas});
  final List<String> encabezados;
  final List<List<String>> filas;

  @override
  Widget build(BuildContext context) {
    if (filas.isEmpty) return const Text('Sin datos');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingTextStyle: context.textos.labelLarge,
        columnSpacing: 24,
        columns: [for (final e in encabezados) DataColumn(label: Text(e))],
        rows: [
          for (final f in filas) DataRow(cells: [for (final c in f) DataCell(Text(c))]),
        ],
      ),
    );
  }
}

class _SeccionSatisfaccion extends StatelessWidget {
  const _SeccionSatisfaccion({required this.s});
  final Satisfaccion s;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Satisfacción de clientes', style: context.textos.titleMedium),
        const SizedBox(height: 6),
        if (s.total == 0)
          Text('Sin calificaciones en el periodo.', style: TextStyle(color: context.colores.neutro))
        else ...[
          Row(children: [
            Text(s.promedio?.toStringAsFixed(1) ?? '—', style: context.textos.headlineMedium),
            const SizedBox(width: 8),
            EstrellasFijas((s.promedio ?? 0).toDouble(), tamano: 22),
            const Spacer(),
            Text('${s.total} calificación(es)'),
          ]),
          const SizedBox(height: 8),
          BarrasHorizontales(
            color: context.colores.estrella,
            datos: [for (var e = 5; e >= 1; e--) DatoGrafica('$e estrellas', (s.distribucion[e] ?? 0).toDouble())],
          ),
          if (s.sinCalificar > 0)
            Text('${s.sinCalificar} pedido(s) entregados sin calificar.', style: context.textos.bodySmall),
          if (s.comentarios.isNotEmpty) ...[
            const Divider(height: 24),
            Text('Comentarios recientes', style: context.textos.titleSmall),
            for (final c in s.comentarios.take(8))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text('${c.estrellas}★', style: TextStyle(color: context.colores.estrella, fontWeight: FontWeight.w800)),
                title: Text('“${c.comentario}”'),
                subtitle: Text('#${c.numero} · ${c.cliente} · ${Formato.fechaCorta(c.fecha)}'),
              ),
          ],
        ],
      ]),
    );
  }
}
