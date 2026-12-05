import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/tema/tema.dart';
import '../../dominio/entidades/pago.dart';
import '../../dominio/entidades/pedido.dart';
import 'componentes.dart';
import 'seguimiento_pedido.dart';
import '../../core/tema/iconos.dart';

/// Tarjeta resumida de un pedido para las listas (folio, estado, servicio y precio).
class TarjetaPedido extends StatelessWidget {
  /// Crea una instancia de [TarjetaPedido].
  const TarjetaPedido({super.key, required this.pedido, this.mostrarCliente = false});

  /// Pedido.
  final Pedido pedido;
  /// Indica si se debe mostrar cliente.
  final bool mostrarCliente;

  @override
  Widget build(BuildContext context) {
    final p = pedido;
    final entrega = p.fechaEntrega;
    return Semantics(
      button: true,
      label: 'Pedido ${p.numero}, ${p.estado.etiqueta}',
      child: Tarjeta(
        onTap: () => context.push('/pedidos/${p.id}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text(Formato.numeroPedido(p.numero), style: context.textos.titleMedium),
            const SizedBox(width: 8),
            ChipPrioridad(p.prioridad),
            const Spacer(),
            ChipEstado(p.estado),
          ]),
          const SizedBox(height: 8),
          Text(p.resumenServicios, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.textos.bodyLarge),
          if (mostrarCliente && p.clienteNombre != null) ...[
            const SizedBox(height: 2),
            Row(children: [
              Icon(Ic.personOutline, size: 16, color: context.colores.neutro),
              const SizedBox(width: 4),
              Expanded(
                child: Text(p.clienteNombre!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ),
            ]),
          ],
          const SizedBox(height: 12),
          MiniProgreso(p.estado, aDomicilio: p.requiereEntrega),
          const SizedBox(height: 10),
          Row(children: [
            Icon(Ic.calendarToday, size: 15, color: context.colores.neutro),
            const SizedBox(width: 5),
            Text(Formato.fechaCorta(p.fechaEnvio ?? p.fechaCreacion),
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            const SizedBox(width: 14),
            if (p.requiereEntrega && p.fechaRecoleccion != null && p.fechaEntregaConfirmada == null) ...[
              Icon(Ic.twoWheeler, size: 16, color: context.colores.neutro),
              const SizedBox(width: 5),
              Flexible(
                child: Text('Recolección ${Formato.fechaHora(p.fechaRecoleccion)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ),
            ] else if (entrega != null) ...[
              Icon(Ic.localShipping, size: 16, color: context.colores.neutro),
              const SizedBox(width: 5),
              Text(
                '${p.fechaEntregaConfirmada != null ? 'Entrega' : 'Deseada'} ${Formato.fechaCorta(entrega)}',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
              ),
            ],
            const Spacer(),
            if (p.estadoCobro == EstadoCobro.pagado) ...[
              Icon(Ic.verified, size: 16, color: context.colores.exito, semanticLabel: 'Pagado'),
              const SizedBox(width: 4),
            ],
            Text(
              p.tieneTotalAprobado ? Formato.dinero(p.total) : 'Por cotizar',
              style: context.textos.titleSmall?.copyWith(
                color: p.tieneTotalAprobado ? null : context.colores.neutro,
                fontWeight: FontWeight.w800,
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
