import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../../dominio/repositorios/repositorios.dart';
import '../../componentes/componentes.dart';
import '../../componentes/tarjeta_pedido.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

enum _Alcance { todos, mios, sinAsignar }

/// Lista de pedidos con filtros por estado y fecha.
class PedidosPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [PedidosPantalla].
  const PedidosPantalla({super.key});

  @override
  ConsumerState<PedidosPantalla> createState() => _PedidosPantallaState();
}

class _PedidosPantallaState extends ConsumerState<PedidosPantalla> {
  EstadoPedido? _estado;
  DateTimeRange? _rango;
  _Alcance _alcance = _Alcance.todos;
  String _busqueda = '';

  FiltroPedidos _filtro(String? uid, NivelRol nivel) => FiltroPedidos(
        estados: _estado == null ? null : [_estado!],
        desde: _rango?.start,
        hasta: _rango?.end,
        soloMios: nivel == NivelRol.cliente,
        asignadosA: nivel.esPersonal && _alcance == _Alcance.mios ? uid : null,
        sinAsignar: nivel.esPersonal && _alcance == _Alcance.sinAsignar,
      );

  List<Pedido> _filtrarLocal(List<Pedido> lista) {
    final b = _busqueda.trim().toLowerCase().replaceAll('#', '');
    if (b.isEmpty) return lista;
    return lista
        .where((p) =>
            '${p.numero}'.contains(b) ||
            (p.clienteNombre ?? '').toLowerCase().contains(b) ||
            p.resumenServicios.toLowerCase().contains(b))
        .toList();
  }

  Future<void> _elegirRango() async {
    final ahora = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(ahora.year - 3),
      lastDate: DateTime(ahora.year + 1),
      initialDateRange: _rango,
      helpText: 'Filtrar por fecha de creación',
      saveText: 'Aplicar',
    );
    if (r != null) setState(() => _rango = r);
  }

  @override
  Widget build(BuildContext context) {
    final sesion = ref.watch(sesionProvider);
    final nivel = sesion.nivel;
    final filtro = _filtro(sesion.usuarioId, nivel);
    final valor = ref.watch(pedidosProvider(filtro));
    final esCliente = nivel == NivelRol.cliente;

    return Scaffold(
      appBar: AppBar(
        title: Text(esCliente ? 'Mis pedidos' : 'Pedidos'),
        actions: [
          IconButton(
            tooltip: 'Filtrar por fecha',
            onPressed: _elegirRango,
            icon: Badge(isLabelVisible: _rango != null, child: const Icon(Ic.dateRange)),
          ),
        ],
      ),
      floatingActionButton: esCliente
          ? FloatingActionButton.extended(
        heroTag: null,
              onPressed: () => context.go('/pedidos/nuevo'),
              icon: const Icon(Ic.add),
              label: const Text('Nuevo pedido'),
            )
          : null,
      body: Centrado(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: CampoBusqueda(
              pista: esCliente ? 'Buscar por número o servicio' : 'Buscar por número, cliente o servicio',
              alCambiar: (v) => setState(() => _busqueda = v),
            ),
          ),
          if (!esCliente)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<_Alcance>(
                segments: const [
                  ButtonSegment(value: _Alcance.todos, label: Text('Todos')),
                  ButtonSegment(value: _Alcance.mios, label: Text('Asignados a mí')),
                  ButtonSegment(value: _Alcance.sinAsignar, label: Text('Sin asignar')),
                ],
                selected: {_alcance},
                onSelectionChanged: (s) => setState(() => _alcance = s.first),
              ),
            ),
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: const Text('Todos'),
                    selected: _estado == null,
                    onSelected: (_) => setState(() => _estado = null),
                  ),
                ),
                for (final e in EstadoPedido.values)
                  if (!(e == EstadoPedido.borrador && !esCliente))
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(e.etiqueta),
                        selected: _estado == e,
                        onSelected: (_) => setState(() => _estado = _estado == e ? null : e),
                      ),
                    ),
              ],
            ),
          ),
          if (_rango != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: InputChip(
                  avatar: const Icon(Ic.dateRange, size: 18),
                  label: Text('${Formato.fechaCorta(_rango!.start)} – ${Formato.fechaCorta(_rango!.end)}'),
                  onDeleted: () => setState(() => _rango = null),
                ),
              ),
            ),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(pedidosProvider(filtro)),
              datos: (todos) {
                // El personal no ve borradores ajenos (la RLS tampoco los envía
                // sin filtro de estado, pero se ocultan por claridad).
                final visibles = esCliente ? todos : todos.where((p) => p.estado != EstadoPedido.borrador).toList();
                final lista = _filtrarLocal(visibles);
                if (lista.isEmpty) {
                  return VistaVacia(
                    icono: Ic.receiptLong,
                    titulo: _estado == null && _rango == null && _busqueda.isEmpty
                        ? (esCliente ? 'Todavía no tienes pedidos' : 'No hay pedidos')
                        : 'Ningún pedido coincide con los filtros',
                    mensaje: esCliente ? 'Crea tu primer pedido y te enviaremos una cotización.' : null,
                    accion: esCliente ? 'Crear pedido' : null,
                    alAccion: esCliente ? () => context.go('/pedidos/nuevo') : null,
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async => ref.invalidate(pedidosProvider(filtro)),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: lista.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => i == 0
                        ? Text('${lista.length} pedido(s)',
                            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro))
                        : TarjetaPedido(pedido: lista[i - 1], mostrarCliente: !esCliente),
                  ),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }
}
