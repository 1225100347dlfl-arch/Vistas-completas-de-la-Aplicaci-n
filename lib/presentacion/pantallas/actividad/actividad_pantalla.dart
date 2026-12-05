import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/varios.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

const _tipos = <String?, String>{
  null: 'Todo',
  'pedido_nuevo': 'Nuevos pedidos',
  'cambio_estado': 'Cambios de estado',
  'cotizacion': 'Cotizaciones',
  'entrega': 'Entregas',
  'administrativa': 'Administrativas',
  'cambio_fecha': 'Fechas',
  'mensaje': 'Mensajes',
  'cancelacion': 'Cancelaciones',
  'pago': 'Pagos',
};

({IconData icono, Color color}) _estilo(BuildContext context, String tipo) => switch (tipo) {
      'pedido_nuevo' => (icono: Ic.inbox, color: context.colores.info),
      'cotizacion' => (icono: Ic.requestQuote, color: context.colores.atencion),
      'entrega' => (icono: Ic.checkCircle, color: context.colores.exito),
      'cancelacion' => (icono: Ic.cancel, color: context.colores.peligro),
      'pago' => (icono: Ic.payments, color: context.colores.exito),
      'administrativa' => (icono: Ic.adminPanelSettings, color: context.colores.neutro),
      'cambio_fecha' => (icono: Ic.event, color: context.colores.info),
      'mensaje' => (icono: Ic.chatBubble, color: context.colores.atencion),
      _ => (icono: Ic.syncAlt, color: context.esquema.primary),
    };

class _FilaActividad extends StatelessWidget {
  const _FilaActividad(this.a);
  final Actividad a;

  @override
  Widget build(BuildContext context) {
    final e = _estilo(context, a.tipo);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      leading: IconoBurbuja(e.icono, color: e.color, tamano: 40),
      title: Text(a.descripcion),
      subtitle: Text([Formato.relativo(a.fecha), if (a.actorNombre != null && a.actorNombre!.isNotEmpty) a.actorNombre!]
          .join(' · ')),
      trailing: a.pedidoId == null ? null : const Icon(Ic.chevronRight),
      onTap: a.pedidoId == null ? null : () => context.push('/pedidos/${a.pedidoId}'),
    );
  }
}

/// Vista compacta para el dashboard.
class ResumenActividad extends ConsumerWidget {
  /// Crea una instancia de [ResumenActividad].
  const ResumenActividad({super.key, this.maximo = 5});
  /// Máximo.
  final int maximo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(actividadProvider(null));
    return Tarjeta(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: valor.when(
        skipLoadingOnRefresh: true,
        skipLoadingOnReload: true,
        loading: () => const Padding(padding: EdgeInsets.all(16), child: VistaCargando()),
        error: (e, _) => VistaError(error: e),
        data: (lista) => lista.isEmpty
            ? const Padding(padding: EdgeInsets.all(16), child: Text('Todavía no hay movimientos.'))
            : Column(children: [for (final a in lista.take(maximo)) _FilaActividad(a)]),
      ),
    );
  }
}

/// Centro de actividad: movimientos recientes en tiempo real.
class ActividadPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [ActividadPantalla].
  const ActividadPantalla({super.key});

  @override
  ConsumerState<ActividadPantalla> createState() => _ActividadPantallaState();
}

class _ActividadPantallaState extends ConsumerState<ActividadPantalla> {
  String? _tipo;

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(actividadProvider(_tipo));
    return Scaffold(
      appBar: AppBar(title: const Text('Centro de actividad')),
      body: Centrado(
        child: Column(children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final e in _tipos.entries)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: _tipo == e.key,
                      onSelected: (_) => setState(() => _tipo = e.key),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(actividadProvider(_tipo)),
              datos: (lista) => lista.isEmpty
                  ? const VistaVacia(
                      icono: Ic.bolt,
                      titulo: 'Sin movimientos',
                      mensaje: 'Aquí verás pedidos nuevos, cambios de estado, cotizaciones y entregas.',
                    )
                  : RefreshIndicator(
                      onRefresh: () async => ref.invalidate(actividadProvider(_tipo)),
                      child: ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const Divider(),
                        itemBuilder: (_, i) => _FilaActividad(lista[i]),
                      ),
                    ),
            ),
          ),
        ]),
      ),
    );
  }
}
