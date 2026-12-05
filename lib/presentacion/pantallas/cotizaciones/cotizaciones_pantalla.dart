import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Lista de cotizaciones. El cliente ve las suyas (RLS); el personal, todas.
/// Se crean y responden desde el detalle del pedido.
class CotizacionesPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [CotizacionesPantalla].
  const CotizacionesPantalla({super.key});

  @override
  ConsumerState<CotizacionesPantalla> createState() => _CotizacionesPantallaState();
}

class _CotizacionesPantallaState extends ConsumerState<CotizacionesPantalla> {
  EstadoCotizacion? _estado;

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(cotizacionesProvider(_estado));
    return Scaffold(
      appBar: AppBar(title: const Text('Cotizaciones')),
      body: Centrado(
        child: Column(children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                      label: const Text('Todas'), selected: _estado == null, onSelected: (_) => setState(() => _estado = null)),
                ),
                for (final e in EstadoCotizacion.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(e == EstadoCotizacion.enviada ? 'Pendientes' : e.etiqueta),
                      selected: _estado == e,
                      onSelected: (_) => setState(() => _estado = e),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(cotizacionesProvider(_estado)),
              datos: (lista) => lista.isEmpty
                  ? const VistaVacia(
                      icono: Ic.requestQuote,
                      titulo: 'No hay cotizaciones',
                      mensaje: 'Las cotizaciones aparecen aquí cuando se revisa un pedido.',
                    )
                  : RefreshIndicator(
                      onRefresh: () async => ref.invalidate(cotizacionesProvider(_estado)),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final c = lista[i];
                          return Tarjeta(
                            onTap: () => context.push('/pedidos/${c.pedidoId}'),
                            child: Row(children: [
                              IconoBurbuja(Ic.requestQuote,
                                  color: c.estado.vigente ? context.colores.atencion : context.colores.neutro),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(c.folio, style: context.textos.titleSmall),
                                  Text('Pedido #${c.numeroPedido ?? '?'} · ${Formato.fechaCorta(c.fechaCreacion)}',
                                      style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                                  const SizedBox(height: 6),
                                  ChipCotizacion(c.estado),
                                ]),
                              ),
                              Text(Formato.dinero(c.precioEstimado), style: context.textos.titleMedium),
                            ]),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}
