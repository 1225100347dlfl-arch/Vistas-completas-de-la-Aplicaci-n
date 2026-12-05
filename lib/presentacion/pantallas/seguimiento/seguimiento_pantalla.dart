import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/entidades/reparto.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../componentes/componentes.dart';
import '../../componentes/mapa.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Seguimiento del pedido activo (pestaña del cliente). Si hay varios
/// pedidos en curso se elige cuál ver.
class SeguimientoPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [SeguimientoPantalla].
  const SeguimientoPantalla({super.key, this.pedidoId});

  /// Si viene, se muestra ese pedido (por ejemplo desde una notificación).
  final String? pedidoId;

  @override
  ConsumerState<SeguimientoPantalla> createState() => _SeguimientoPantallaState();
}

class _SeguimientoPantallaState extends ConsumerState<SeguimientoPantalla> {
  String? _elegido;

  @override
  Widget build(BuildContext context) {
    if (widget.pedidoId != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Seguimiento')),
        body: VistaSeguimiento(pedidoId: widget.pedidoId!),
      );
    }
    final activos = ref.watch(pedidosActivosClienteProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Seguimiento del pedido')),
      body: VistaAsync<List<Pedido>>(
        valor: activos,
        alReintentar: () => ref.invalidate(pedidosActivosClienteProvider),
        datos: (lista) {
          if (lista.isEmpty) {
            return VistaVacia(
              icono: Ic.route,
              titulo: 'No tienes pedidos en curso',
              mensaje: 'Cuando solicites una recolección podrás seguir aquí cada etapa y, mientras el repartidor '
                  'va en camino, su ubicación en el mapa.',
              accion: 'Solicitar recolección',
              alAccion: () => context.go('/pedidos/nuevo'),
            );
          }
          final ordenados = [...lista]..sort((a, b) => (b.estado.enRuta ? 1 : 0) - (a.estado.enRuta ? 1 : 0));
          final actual = ordenados.firstWhere((p) => p.id == _elegido, orElse: () => ordenados.first);
          return Column(children: [
            if (ordenados.length > 1)
              SizedBox(
                height: 56,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  children: [
                    for (final p in ordenados)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          avatar: p.estado.enRuta ? const Icon(Ic.deliveryDining, size: 18) : null,
                          label: Text('${Formato.numeroPedido(p.numero)} · ${p.estado.etiqueta}'),
                          selected: p.id == actual.id,
                          onSelected: (_) => setState(() => _elegido = p.id),
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(child: VistaSeguimiento(key: ValueKey(actual.id), pedidoId: actual.id)),
          ]);
        },
      ),
    );
  }
}

/// Mapa (solo con el pedido en ruta) + línea de tiempo del pedido.
class VistaSeguimiento extends ConsumerStatefulWidget {
  /// Crea una instancia de [VistaSeguimiento].
  const VistaSeguimiento({super.key, required this.pedidoId});
  /// Identificador de pedido.
  final String pedidoId;

  @override
  ConsumerState<VistaSeguimiento> createState() => _VistaSeguimientoState();
}

class _VistaSeguimientoState extends ConsumerState<VistaSeguimiento> {
  Timer? _reloj;

  @override
  void initState() {
    super.initState();
    // Actualiza el texto "hace X min" y, por si falla el tiempo real,
    // vuelve a pedir la posición cada 30 s mientras el pedido está en ruta.
    _reloj = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final s = ref.read(seguimientoProvider(widget.pedidoId)).valueOrNull;
      if (s?.enRuta ?? false) ref.invalidate(seguimientoProvider(widget.pedidoId));
      setState(() {});
    });
  }

  @override
  void dispose() {
    _reloj?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pedido = ref.watch(pedidoProvider(widget.pedidoId));
    final seguimiento = ref.watch(seguimientoProvider(widget.pedidoId));
    final historial = ref.watch(historialProvider(widget.pedidoId)).maybeWhen(data: (h) => h, orElse: () => const <CambioHistorial>[]);

    return VistaAsync<Pedido>(
      valor: pedido,
      alReintentar: () => ref.invalidate(pedidoProvider(widget.pedidoId)),
      datos: (p) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(seguimientoProvider(widget.pedidoId));
          ref.invalidate(pedidoProvider(widget.pedidoId));
          await ref.read(seguimientoProvider(widget.pedidoId).future);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Centrado(
              anchoMaximo: 800,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                seguimiento.when(
                  skipLoadingOnRefresh: true,
                  skipLoadingOnReload: true,
                  loading: () => const SizedBox(height: 120, child: VistaCargando()),
                  error: (e, _) => VistaError(error: e),
                  data: (s) => _BloqueRuta(pedido: p, seguimiento: s),
                ),
                const SizedBox(height: 12),
                LineaProgresoPedido(pedido: p, historial: historial),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => context.push('/pedidos/${p.id}'),
                  icon: const Icon(Ic.receiptLong),
                  label: const Text('Ver detalle del pedido'),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _BloqueRuta extends StatelessWidget {
  const _BloqueRuta({required this.pedido, required this.seguimiento});
  final Pedido pedido;
  final Seguimiento seguimiento;

  @override
  Widget build(BuildContext context) {
    final s = seguimiento;
    if (!pedido.requiereEntrega) {
      return AvisoCaja(
        icono: Ic.store,
        color: context.colores.info,
        fondo: context.colores.infoSuave,
        texto: 'Este pedido se entrega en sucursal; no tiene recorrido a domicilio.',
      );
    }
    if (!s.enRuta) {
      return Tarjeta(
        child: Row(children: [
          IconoBurbuja(Ic.map, color: context.colores.neutro),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              pedido.estado.esFinal
                  ? 'El recorrido terminó. La ubicación del repartidor ya no se comparte.'
                  : 'El mapa con la ubicación del repartidor aparecerá cuando vaya en camino a recoger o entregar tu pedido.'
                      '${pedido.fechaRecoleccion != null && pedido.estado == EstadoPedido.recibido ? '\nRecolección: ${Formato.fechaHora(pedido.fechaRecoleccion)}.' : ''}',
              style: context.textos.bodyMedium,
            ),
          ),
        ]),
      );
    }

    final marcadores = <MarcadorMapa>[
      if (s.posicion != null)
        MarcadorMapa(LatLng(s.posicion!.latitud, s.posicion!.longitud), TipoMarcador.repartidor, etiqueta: 'Repartidor'),
      if (s.tieneDestino) MarcadorMapa(LatLng(s.destinoLatitud!, s.destinoLongitud!), TipoMarcador.destino, etiqueta: 'Tu domicilio'),
    ];
    final ahora = DateTime.now();
    final pos = s.posicion;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Ic.circle, size: 10, color: pos != null && pos.reciente(ahora) ? context.colores.exito : context.colores.atencion),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            s.estado == EstadoPedido.enCamino ? 'Tu pedido va en camino' : 'El repartidor va por tu ropa',
            style: context.textos.titleMedium,
          ),
        ),
      ]),
      const SizedBox(height: 10),
      if (marcadores.isNotEmpty)
        MapaLava(
          // La clave cambia con cada posición nueva para recentrar el mapa.
          key: ValueKey('${pos?.fecha.millisecondsSinceEpoch}'),
          alto: 300,
          marcadores: marcadores,
          linea: marcadores.length == 2,
        )
      else
        Container(
          height: 140,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: context.colores.neutroSuave, borderRadius: BorderRadius.circular(TemaLava.radio)),
          child: const Text('Esperando la primera ubicación del repartidor…'),
        ),
      const SizedBox(height: 8),
      Text(
        pos == null
            ? 'Aún no hay ubicación del repartidor.'
            : 'Ubicación actualizada ${Formato.relativo(pos.fecha, ahora: ahora)}'
                '${pos.reciente(ahora) ? '' : ' (puede no estar al día)'}',
        style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
      ),
      if (s.repartidorNombre != null) ...[
        const SizedBox(height: 10),
        Tarjeta(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            const IconoBurbuja(Ic.deliveryDining),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.repartidorNombre!, style: context.textos.titleSmall),
                Text('Tu repartidor', style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ]),
            ),
            if (s.repartidorTelefono != null)
              IconButton.filledTonal(
                tooltip: 'Llamar al repartidor',
                onPressed: () => launchUrl(Uri.parse('tel:${s.repartidorTelefono}')),
                icon: const Icon(Ic.call),
              ),
          ]),
        ),
      ],
    ]);
  }
}
