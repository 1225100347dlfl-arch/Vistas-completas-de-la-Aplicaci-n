import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/varios.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Centro de notificaciones. La lista llega por Realtime, así que se
/// sincroniza entre los dispositivos del usuario (leer en uno la marca en todos).
class NotificacionesPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [NotificacionesPantalla].
  const NotificacionesPantalla({super.key});

  @override
  ConsumerState<NotificacionesPantalla> createState() => _NotificacionesPantallaState();
}

class _NotificacionesPantallaState extends ConsumerState<NotificacionesPantalla> {
  bool _soloNoLeidas = false;

  Future<void> _abrir(Notificacion n) async {
    if (!n.leida) {
      // No se espera: la navegación es inmediata y Realtime actualiza la lista.
      ref.read(notificacionesRepoProvider).marcarLeidas([n.id]).catchError((_) {});
    }
    if (n.pedidoId != null) context.push(n.ruta);
  }

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(notificacionesProvider);
    final noLeidas = ref.watch(noLeidasProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notificaciones'),
        actions: [
          if (noLeidas > 0)
            TextButton.icon(
              onPressed: () => ejecutarConAviso(
                context,
                () => ref.read(notificacionesRepoProvider).marcarLeidas(),
                exito: 'Todas marcadas como leídas',
              ),
              icon: const Icon(Ic.doneAll),
              label: const Text('Marcar todas'),
            ),
        ],
      ),
      body: Centrado(
        anchoMaximo: 820,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedButton<bool>(
              segments: [
                const ButtonSegment(value: false, label: Text('Todas')),
                ButtonSegment(value: true, label: Text('No leídas ($noLeidas)')),
              ],
              selected: {_soloNoLeidas},
              onSelectionChanged: (s) => setState(() => _soloNoLeidas = s.first),
            ),
          ),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(notificacionesProvider),
              datos: (todas) {
                final lista = _soloNoLeidas ? todas.where((n) => !n.leida).toList() : todas;
                if (lista.isEmpty) {
                  return VistaVacia(
                    icono: Ic.notificationsNone,
                    titulo: _soloNoLeidas ? 'Estás al día' : 'Sin notificaciones',
                    mensaje: 'Te avisaremos de cotizaciones, cambios de estado y entregas.',
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final n = lista[i];
                    return Tarjeta(
                      onTap: () => _abrir(n),
                      color: n.leida ? null : context.colores.infoSuave,
                      padding: const EdgeInsets.all(14),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        IconoBurbuja(_icono(n.tipo), tamano: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(
                                child: Text(n.titulo,
                                    style: context.textos.titleSmall
                                        ?.copyWith(fontWeight: n.leida ? FontWeight.w600 : FontWeight.w800)),
                              ),
                              if (!n.leida)
                                Semantics(
                                  label: 'No leída',
                                  child: Container(
                                    width: 10,
                                    height: 10,
                                    decoration: BoxDecoration(color: context.esquema.primary, shape: BoxShape.circle),
                                  ),
                                ),
                            ]),
                            const SizedBox(height: 2),
                            Text(n.mensaje),
                            const SizedBox(height: 6),
                            Row(children: [
                              Pildora(n.etiquetaTipo, color: context.colores.neutro, fondo: context.colores.neutroSuave),
                              const SizedBox(width: 8),
                              Text(Formato.relativo(n.fecha),
                                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                              const Spacer(),
                              if (n.pedidoId != null) Text('Ver pedido', style: TextStyle(color: context.esquema.primary)),
                            ]),
                          ]),
                        ),
                      ]),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  IconData _icono(String tipo) => switch (tipo) {
        'pedido_nuevo' => Ic.inbox,
        'cotizacion_nueva' || 'cotizacion_aceptada' || 'cotizacion_rechazada' => Ic.requestQuote,
        'pedido_entregado' => Ic.checkCircle,
        'pedido_listo' => Ic.inventory2,
        'pedido_cancelado' => Ic.cancel,
        'cambio_fecha' => Ic.event,
        'mensaje' => Ic.chatBubble,
        'pedido_asignado' => Ic.assignmentInd,
        'pedido_ruta' => Ic.deliveryDining,
        'solicitud_rol' => Ic.howToReg,
        'recordatorio' => Ic.alarm,
        'pago_pendiente' || 'pago_confirmado' || 'pago_rechazado' => Ic.payments,
        _ => Ic.notifications,
      };
}
