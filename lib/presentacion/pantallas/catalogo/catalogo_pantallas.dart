import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/entidades/reparto.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../componentes/estrellas.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

// =====================================================================
// Catálogo de tipos de servicio (consulta para cualquier usuario)
// =====================================================================
/// Catálogo de servicios con precios estimados para el cliente.
class CatalogoPantalla extends ConsumerWidget {
  /// Crea una instancia de [CatalogoPantalla].
  const CatalogoPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicios = ref.watch(serviciosProvider(true));
    final nivel = ref.watch(perfilActualProvider)?.nivel ?? NivelRol.cliente;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Servicios y precios'),
        actions: [
          if (nivel.puede(Permiso.gestionarServicios))
            TextButton.icon(
              onPressed: () => context.go('/servicios'),
              icon: const Icon(Ic.edit),
              label: const Text('Administrar'),
            ),
        ],
      ),
      body: VistaAsync<List<Servicio>>(
        valor: servicios,
        alReintentar: () => ref.invalidate(serviciosProvider(true)),
        datos: (lista) => lista.isEmpty
            ? const VistaVacia(icono: Ic.localLaundryService, titulo: 'Aún no hay servicios disponibles')
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Centrado(
                    anchoMaximo: 800,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      AvisoCaja(
                        icono: Ic.infoOutline,
                        color: context.colores.info,
                        fondo: context.colores.infoSuave,
                        texto: 'Los precios son estimados. El precio final se confirma al revisar (y pesar) tu ropa '
                            'y te lo enviamos para que lo aceptes.',
                      ),
                      const SizedBox(height: 12),
                      for (final s in lista)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _TarjetaServicio(servicio: s, puedeSolicitar: nivel.puede(Permiso.crearPedido)),
                        ),
                    ]),
                  ),
                ],
              ),
      ),
    );
  }
}

class _TarjetaServicio extends StatelessWidget {
  const _TarjetaServicio({required this.servicio, required this.puedeSolicitar});
  final Servicio servicio;
  final bool puedeSolicitar;

  @override
  Widget build(BuildContext context) {
    final s = servicio;
    return Tarjeta(
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const IconoBurbuja(Ic.localLaundryService),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.nombre, style: context.textos.titleMedium),
            if (s.descripcion.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(s.descripcion, style: context.textos.bodyMedium),
            ],
            const SizedBox(height: 10),
            Row(children: [
              Text(
                s.precioReferencia == null ? 'Precio a cotizar' : '${Formato.dinero(s.precioReferencia)} / ${s.unidad}',
                style: context.textos.titleSmall?.copyWith(color: context.esquema.primary, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (puedeSolicitar)
                FilledButton.tonal(
                  onPressed: () => context.go('/pedidos/nuevo'),
                  child: const Text('Solicitar'),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// =====================================================================
// Repartidores (personal): estado operativo, alta y disponibilidad
// =====================================================================
/// Lista de repartidores con su estado operativo (administración).
class RepartidoresPantalla extends ConsumerWidget {
  /// Crea una instancia de [RepartidoresPantalla].
  const RepartidoresPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(repartidoresProvider);
    final nivel = ref.watch(perfilActualProvider)?.nivel ?? NivelRol.cliente;
    final esAdmin = nivel.puede(Permiso.gestionarRepartidores);
    return Scaffold(
      appBar: AppBar(title: const Text('Repartidores')),
      floatingActionButton: esAdmin
          ? FloatingActionButton.extended(
        heroTag: null,
              onPressed: () => context.push('/usuarios/nuevo?nivel=repartidor'),
              icon: const Icon(Ic.personAddAlt1),
              label: const Text('Nuevo repartidor'),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(repartidoresProvider);
          await ref.read(repartidoresProvider.future);
        },
        child: VistaAsync<List<ResumenRepartidor>>(
          valor: lista,
          alReintentar: () => ref.invalidate(repartidoresProvider),
          datos: (items) => items.isEmpty
              ? ListView(children: [
                  VistaVacia(
                    icono: Ic.deliveryDining,
                    titulo: 'Sin repartidores',
                    mensaje: esAdmin
                        ? 'Da de alta una cuenta con el rol "Repartidor" para asignarle recolecciones y entregas.'
                        : 'Administración aún no registra repartidores.',
                  ),
                ])
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    Centrado(
                      anchoMaximo: 900,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        for (final r in items)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _TarjetaRepartidor(repartidor: r, esAdmin: esAdmin),
                          ),
                      ]),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

({Color color, Color fondo, IconData icono}) _estiloOperativo(BuildContext context, EstadoOperativo e) {
  final c = context.colores;
  return switch (e) {
    EstadoOperativo.disponible => (color: c.exito, fondo: c.exitoSuave, icono: Ic.checkCircle),
    EstadoOperativo.enRuta => (color: c.atencion, fondo: c.atencionSuave, icono: Ic.deliveryDining),
    EstadoOperativo.noDisponible => (color: c.neutro, fondo: c.neutroSuave, icono: Ic.doNotDisturbOn),
    EstadoOperativo.inactivo => (color: c.peligro, fondo: c.peligroSuave, icono: Ic.block),
  };
}

class _TarjetaRepartidor extends ConsumerWidget {
  const _TarjetaRepartidor({required this.repartidor, required this.esAdmin});
  final ResumenRepartidor repartidor;
  final bool esAdmin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = repartidor;
    final e = _estiloOperativo(context, r.estadoOperativo);
    final iniciales = r.nombre.trim().isEmpty
        ? '?'
        : r.nombre.trim().split(RegExp(r'\s+')).take(2).map((p) => p[0].toUpperCase()).join();
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(iniciales),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.nombre.isEmpty ? (r.correo ?? 'Sin nombre') : r.nombre, style: context.textos.titleMedium),
              Text(r.telefono ?? 'Sin teléfono', style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            ]),
          ),
          Pildora(r.estadoOperativo.etiqueta, color: e.color, fondo: e.fondo, icono: e.icono),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 16, runSpacing: 6, children: [
          _Dato(Ic.assignment, '${r.serviciosActivos} activos'),
          _Dato(Ic.route, '${r.enRuta} en ruta'),
          _Dato(Ic.checkCircleOutline, '${r.entregados30d} entregas (30 días)'),
          if (r.ultimaUbicacion != null) _Dato(Ic.myLocation, 'Ubicación ${Formato.relativo(r.ultimaUbicacion!)}'),
        ]),
        if (esAdmin) ...[
          const Divider(height: 22),
          Row(children: [
            if (r.cuentaActiva)
              Expanded(
                child: SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: r.disponible,
                  title: const Text('Disponible para asignar'),
                  onChanged: (v) => ejecutarConAviso(context, () async {
                    await ref.read(repartoRepoProvider).cambiarDisponibilidad(v, usuarioId: r.id);
                    ref.invalidate(repartidoresProvider);
                  }),
                ),
              )
            else
              const Spacer(),
            TextButton.icon(
              onPressed: () => context.push('/usuarios/${r.id}'),
              icon: const Icon(Ic.manageAccounts),
              label: const Text('Cuenta'),
            ),
            if (r.telefono != null)
              IconButton(
                tooltip: 'Llamar',
                onPressed: () => launchUrl(Uri.parse('tel:${r.telefono}')),
                icon: const Icon(Ic.call),
              ),
          ]),
        ],
      ]),
    );
  }

}

class _Dato extends StatelessWidget {
  const _Dato(this.icono, this.texto);
  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icono, size: 16, color: context.colores.neutro),
        const SizedBox(width: 4),
        Text(texto, style: context.textos.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
      ]);
}

// =====================================================================
// Calificaciones (personal)
// =====================================================================
/// Calificaciones de los clientes con promedio y comentarios (personal).
class CalificacionesPantalla extends ConsumerWidget {
  /// Crea una instancia de [CalificacionesPantalla].
  const CalificacionesPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(calificacionesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Calificaciones')),
      body: VistaAsync<List<CalificacionListada>>(
        valor: lista,
        alReintentar: () => ref.invalidate(calificacionesProvider),
        datos: (items) {
          if (items.isEmpty) {
            return const VistaVacia(
              icono: Ic.starOutline,
              titulo: 'Sin calificaciones',
              mensaje: 'Los clientes califican cada pedido una sola vez, después de recibirlo.',
            );
          }
          final promedio = items.map((c) => c.calificacion.estrellas).reduce((a, b) => a + b) / items.length;
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Centrado(
                anchoMaximo: 800,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Tarjeta(
                    child: Row(children: [
                      IconoBurbuja(Ic.star, color: context.colores.estrella, tamano: 52),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${promedio.toStringAsFixed(1)} de 5', style: context.textos.headlineSmall),
                          const SizedBox(height: 4),
                          EstrellasFijas(promedio, tamano: 22),
                          const SizedBox(height: 4),
                          Text('Promedio de las últimas ${items.length} calificaciones',
                              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                        ]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  for (final c in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Tarjeta(
                        onTap: () => context.push('/pedidos/${c.pedidoId}'),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Estrellas(c.calificacion.estrellas),
                            const Spacer(),
                            Text(Formato.fechaCorta(c.calificacion.fecha),
                                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                          ]),
                          const SizedBox(height: 6),
                          Text('Pedido ${Formato.numeroPedido(c.numero)}${c.clienteNombre == null ? '' : ' · ${c.clienteNombre}'}',
                              style: context.textos.titleSmall),
                          if (c.calificacion.comentario != null) ...[
                            const SizedBox(height: 4),
                            Text('“${c.calificacion.comentario}”', style: context.textos.bodyMedium),
                          ],
                        ]),
                      ),
                    ),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Fila de estrellas de solo lectura para mostrar una calificación.
class Estrellas extends StatelessWidget {
  /// Crea una instancia de [Estrellas].
  const Estrellas(this.valor, {super.key, this.tamano = 20});
  /// Valor que se guarda en la base de datos.
  final int valor;
  /// Tamaño.
  final double tamano;

  @override
  Widget build(BuildContext context) => EstrellasFijas(valor.toDouble(), tamano: tamano);
}
