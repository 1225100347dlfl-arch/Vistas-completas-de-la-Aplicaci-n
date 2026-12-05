import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pago.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/entidades/evidencia.dart';
import '../../../dominio/entidades/reparto.dart';
import '../../../dominio/entidades/varios.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../../dominio/reglas/panel_operacion.dart';
import '../../../dominio/reglas/ruta_repartidor.dart';
import '../../../servicios/servicio_ubicacion.dart' show PosicionGps;
import '../../componentes/componentes.dart';
import '../../componentes/evidencias.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../componentes/mapa.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/ubicacion.dart';
import '../../../core/tema/iconos.dart';
import 'evidencia_pantalla.dart';

/// Mantiene la ubicación compartida en sincronía con los servicios en ruta.
/// Vive en el AppShell del repartidor, así sigue activo al cambiar de pantalla.
class SincronizadorRuta extends ConsumerStatefulWidget {
  /// Crea una instancia de [SincronizadorRuta].
  const SincronizadorRuta({super.key, required this.child});
  /// Child.
  final Widget child;

  @override
  ConsumerState<SincronizadorRuta> createState() => _SincronizadorRutaState();
}

class _SincronizadorRutaState extends ConsumerState<SincronizadorRuta> {
  @override
  void initState() {
    super.initState();
    ref.listenManual<AsyncValue<List<ServicioRuta>>>(misServiciosProvider(false), (_, valor) {
      final lista = valor.valueOrNull;
      if (lista == null) return;
      final enRuta = {for (final s in lista) if (s.estado.enRuta) s.pedidoId};
      scheduleMicrotask(() {
        if (mounted) ref.read(compartirUbicacionProvider.notifier).sincronizar(enRuta);
      });
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

// =====================================================================
// Panel del repartidor
// =====================================================================
/// Panel del repartidor: por recoger, por entregar, en ruta y entregados hoy.
class DashboardRepartidor extends ConsumerStatefulWidget {
  /// Crea una instancia de [DashboardRepartidor].
  const DashboardRepartidor({super.key, required this.perfil});
  /// Perfil.
  final Perfil perfil;

  @override
  ConsumerState<DashboardRepartidor> createState() => _DashboardRepartidorState();
}

class _DashboardRepartidorState extends ConsumerState<DashboardRepartidor> {
  bool _verTerminados = false;

  @override
  Widget build(BuildContext context) {
    final servicios = ref.watch(misServiciosProvider(_verTerminados));
    final resumen = ref.watch(resumenDashboardProvider).maybeWhen(data: (r) => r, orElse: () => const ResumenDashboard({}));
    final disponible = (resumen.datos['disponibilidad'] ?? (widget.perfil.disponible ? 'disponible' : '')) == 'disponible';

    final progreso = progresoDelDia(resumen);
    final siguiente = servicios.maybeWhen(data: siguienteParada, orElse: () => null);

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(misServiciosProvider);
            ref.invalidate(resumenDashboardProvider);
            await ref.read(misServiciosProvider(_verTerminados).future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Centrado(
                anchoMaximo: 900,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  AparecerEscalonado(
                    indice: 0,
                    child: _EncabezadoRepartidor(perfil: widget.perfil, disponible: disponible, progreso: progreso),
                  ),
                  const SizedBox(height: 12),
                  const _EstadoUbicacion(),
                  if (siguiente != null) ...[
                    AparecerEscalonado(indice: 1, child: _SiguienteParada(servicio: siguiente)),
                    const SizedBox(height: 12),
                  ],
                  if (servicios.valueOrNull case final lista? when ordenarRuta(lista).paradas.length >= 2) ...[
                    AparecerEscalonado(indice: 2, child: _RutaDelDia(servicios: lista)),
                    const SizedBox(height: 12),
                  ],
                  AparecerEscalonado(
                    indice: 2,
                    child: CuadriculaDatos(hijos: [
                      TarjetaDato(
                        icono: Ic.twoWheeler,
                        valor: '${resumen.entero('por_recoger')}',
                        etiqueta: 'Por recoger',
                        color: context.colores.atencion,
                      ),
                      TarjetaDato(
                        icono: Ic.inventory2,
                        valor: '${resumen.entero('por_entregar')}',
                        etiqueta: 'Listos para entregar',
                        color: context.colores.exito,
                      ),
                      TarjetaDato(
                        icono: Ic.deliveryDining,
                        valor: '${resumen.entero('en_ruta')}',
                        etiqueta: 'En ruta ahora',
                      ),
                      TarjetaDato(
                        icono: Ic.checkCircle,
                        valor: '${resumen.entero('entregados_hoy')}',
                        etiqueta: 'Entregados hoy',
                        color: context.colores.info,
                      ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilterChip(
                      label: const Text('Incluir terminados (30 días)'),
                      selected: _verTerminados,
                      onSelected: (v) => setState(() => _verTerminados = v),
                    ),
                  ),
                  if (servicios.isLoading && !servicios.hasValue)
                    const EsqueletoLista(elementos: 3, alto: 120)
                  else
                    VistaAsync<List<ServicioRuta>>(
                      valor: servicios,
                      alReintentar: () => ref.invalidate(misServiciosProvider),
                      datos: (lista) => _Secciones(lista: lista),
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

class _EncabezadoRepartidor extends ConsumerWidget {
  const _EncabezadoRepartidor({required this.perfil, required this.disponible, required this.progreso});
  final Perfil perfil;
  final bool disponible;
  final ProgresoDia progreso;

  Future<void> _cambiar(BuildContext context, WidgetRef ref, bool v) => ejecutarConAviso(context, () async {
        await ref.read(repartoRepoProvider).cambiarDisponibilidad(v);
        ref.invalidate(resumenDashboardProvider);
      }, exito: v ? 'Estás disponible para nuevos servicios.' : 'Ya no recibirás nuevos servicios.');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = progreso;
    return ClipRRect(
      borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
      child: Container(
        decoration: const BoxDecoration(gradient: PaletaLava.degradado),
        child: Stack(children: [
          Positioned(
            right: -36,
            top: -46,
            child: Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Hola, ${perfil.nombre.isEmpty ? perfil.nombreCompleto : perfil.nombre}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 4),
                    Text(
                      p.total == 0
                          ? 'Sin servicios por ahora.'
                          : p.completo
                              ? '¡Terminaste tus servicios de hoy!'
                              : 'Llevas ${p.hechos} de ${p.total} servicios hoy.',
                      style: const TextStyle(color: Color(0xE6FFFFFF)),
                    ),
                  ]),
                ),
                // Anillo de avance del día.
                Semantics(
                  label: 'Avance del día: ${p.hechos} de ${p.total}',
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: p.fraccion),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, __) => Stack(alignment: Alignment.center, children: [
                        SizedBox(
                          width: 64,
                          height: 64,
                          child: CircularProgressIndicator(
                            value: v,
                            strokeWidth: 6,
                            strokeCap: StrokeCap.round,
                            color: Colors.white,
                            backgroundColor: Colors.white.withValues(alpha: 0.2),
                          ),
                        ),
                        Text('${(v * 100).round()}%',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900)),
                      ]),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 16),
              // Interruptor grande de disponibilidad.
              Semantics(
                toggled: disponible,
                label: 'Disponibilidad',
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(30),
                  ),
                  child: Row(children: [
                    for (final (valor, texto, icono) in const [
                      (true, 'Disponible', Ic.checkCircle),
                      (false, 'No disponible', Ic.block),
                    ])
                      Expanded(
                        child: GestureDetector(
                          onTap: valor == disponible ? null : () => _cambiar(context, ref, valor),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            decoration: BoxDecoration(
                              color: valor == disponible ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(26),
                            ),
                            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(icono,
                                  size: 18,
                                  color: valor == disponible
                                      ? (valor ? context.colores.exito : context.colores.neutro)
                                      : Colors.white),
                              const SizedBox(width: 6),
                              Text(texto,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: valor == disponible
                                        ? (valor ? context.colores.exito : context.colores.neutro)
                                        : Colors.white,
                                  )),
                            ]),
                          ),
                        ),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              const Text('Administración solo te asigna servicios si estás disponible.',
                  style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 12.5)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Tarjeta destacada con lo que toca atender ahora, con botones directos.
class _SiguienteParada extends StatelessWidget {
  const _SiguienteParada({required this.servicio});
  final ServicioRuta servicio;

  Future<void> _navegar() async {
    final s = servicio;
    final destino = s.tieneUbicacion ? '${s.latitud},${s.longitud}' : Uri.encodeComponent(s.direccion ?? '');
    await launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$destino'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final s = servicio;
    final c = context.colores;
    final enRuta = s.estado.enRuta;
    final esEntrega = s.fase == FaseServicio.entrega || s.estado == EstadoPedido.enCamino;
    final color = enRuta ? c.atencion : context.esquema.primary;
    final fecha = s.fechaClave;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
      ),
      child: Tarjeta(
        onTap: () => context.push('/reparto/${s.pedidoId}'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Pildora(enRuta ? 'En ruta ahora' : 'Siguiente parada', color: color, fondo: color.withValues(alpha: 0.12),
                icono: enRuta ? Ic.deliveryDining : Ic.flag),
            const Spacer(),
            Text(Formato.numeroPedido(s.numero), style: context.textos.titleMedium),
          ]),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            IconoBurbuja(esEntrega ? Ic.inventory2 : Ic.twoWheeler, color: color, tamano: 48),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(esEntrega ? 'Entregar a ${s.clienteNombre}' : 'Recoger con ${s.clienteNombre}',
                    style: context.textos.titleMedium),
                const SizedBox(height: 2),
                Text(s.direccion ?? 'Sin dirección', style: context.textos.bodyMedium),
                if (fecha != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      esEntrega ? 'Entrega ${Formato.fecha(fecha)}' : 'Recolección ${Formato.fechaHora(fecha)}',
                      style: context.textos.bodySmall?.copyWith(color: c.neutro, fontWeight: FontWeight.w700),
                    ),
                  ),
                if (s.porCobrar)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Cobrar ${Formato.dinero(s.saldo)} (${MetodoPago.nombreDe(s.metodoPago)})',
                        style: context.textos.bodySmall?.copyWith(color: c.atencion, fontWeight: FontWeight.w800)),
                  ),
              ]),
            ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: (s.tieneUbicacion || (s.direccion ?? '').isNotEmpty) ? _navegar : null,
                icon: const Icon(Ic.navigation),
                label: const Text('Cómo llegar'),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filledTonal(
              tooltip: 'Llamar al cliente',
              onPressed: s.clienteTelefono == null ? null : () => launchUrl(Uri.parse('tel:${s.clienteTelefono}')),
              icon: const Icon(Ic.call),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              tooltip: 'Mensaje rápido por WhatsApp',
              onPressed: s.clienteTelefono == null ? null : () => mostrarMensajesRapidos(context, s),
              icon: const Icon(Ic.chatBubble),
            ),
          ]),
        ]),
      ),
    );
  }
}

/// Hoja con mensajes listos para enviar al cliente por WhatsApp.
Future<void> mostrarMensajesRapidos(BuildContext context, ServicioRuta s) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Enviar mensaje a ${s.clienteNombre}', style: ctx.textos.titleMedium),
          const SizedBox(height: 4),
          Text('Se abre WhatsApp con el mensaje escrito; tú decides si lo envías.',
              style: ctx.textos.bodySmall?.copyWith(color: ctx.colores.neutro)),
          const SizedBox(height: 12),
          for (final m in MensajeRapido.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tarjeta(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                onTap: () async {
                  final url = urlWhatsApp(s.clienteTelefono, m.texto(s.clienteNombre, s.numero));
                  Navigator.pop(ctx);
                  if (url == null) {
                    mostrarError(context, 'El teléfono del cliente no es válido.');
                    return;
                  }
                  final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
                  if (!ok && context.mounted) mostrarError(context, 'No se pudo abrir WhatsApp.');
                },
                child: Row(children: [
                  const IconoDegradado(Ic.chatBubble, color: Color(0xFF1E9E55), tamano: 38),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.titulo, style: ctx.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(m.texto(s.clienteNombre, s.numero),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: ctx.textos.bodySmall?.copyWith(color: ctx.colores.neutro)),
                    ]),
                  ),
                  const Icon(Ic.send, size: 20),
                ]),
              ),
            ),
        ]),
      ),
    ),
  );
}

/// Ruta del día: paradas ordenadas para recorrer menos kilómetros, con mapa,
/// distancia entre paradas y un botón que abre toda la ruta en Google Maps.
class _RutaDelDia extends ConsumerStatefulWidget {
  const _RutaDelDia({required this.servicios});
  final List<ServicioRuta> servicios;

  @override
  ConsumerState<_RutaDelDia> createState() => _RutaDelDiaState();
}

class _RutaDelDiaState extends ConsumerState<_RutaDelDia> {
  PosicionGps? _origen;
  bool _buscando = false;

  Future<void> _desdeMiUbicacion() async {
    setState(() => _buscando = true);
    try {
      final p = await ref.read(fuenteUbicacionProvider).actual();
      if (mounted) setState(() => _origen = p);
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _buscando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ruta = ordenarRuta(widget.servicios, latOrigen: _origen?.latitud, lngOrigen: _origen?.longitud);
    final url = urlRutaCompleta(ruta);
    final c = context.colores;
    return SeccionTarjeta(
      icono: Ic.route,
      color: const Color(0xFF7B5CD6),
      titulo: 'Tu ruta de hoy',
      subtitulo: '${ruta.paradas.length} paradas · ≈ ${Formato.cantidad(ruta.kmTotales)} km en línea recta'
          '${ruta.desdeMiUbicacion ? ' desde donde estás' : ''}. Ordenadas para recorrer menos.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: MapaLava(
            alto: 180,
            interactivo: false,
            linea: true,
            marcadores: [
              if (_origen != null)
                MarcadorMapa(LatLng(_origen!.latitud, _origen!.longitud), TipoMarcador.repartidor, etiqueta: 'Tú'),
              for (final (i, p) in ruta.paradas.indexed)
                MarcadorMapa(LatLng(p.servicio.latitud!, p.servicio.longitud!), TipoMarcador.destino,
                    etiqueta: '${i + 1}'),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final (i, p) in ruta.paradas.indexed)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.push('/reparto/${p.servicio.pedidoId}'),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Container(
                  width: 30,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: i == 0 ? PaletaLava.degradado : null,
                    color: i == 0 ? null : c.neutroSuave,
                  ),
                  child: Text('${i + 1}',
                      style: TextStyle(fontWeight: FontWeight.w900, color: i == 0 ? Colors.white : c.neutro)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      '${p.servicio.fase == FaseServicio.entrega || p.servicio.estado == EstadoPedido.enCamino ? 'Entregar' : 'Recoger'} · '
                      '${p.servicio.clienteNombre}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    Text(p.servicio.direccion ?? '',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: context.textos.bodySmall),
                  ]),
                ),
                if (p.kmDesdeAnterior != null)
                  Text('${Formato.cantidad(p.kmDesdeAnterior!)} km',
                      style: context.textos.labelMedium?.copyWith(color: c.neutro, fontWeight: FontWeight.w700)),
              ]),
            ),
          ),
        if (ruta.sinUbicacion.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${ruta.sinUbicacion.length} servicio(s) sin punto en el mapa: búscalos por su dirección escrita.',
            style: context.textos.bodySmall?.copyWith(color: c.atencion, fontWeight: FontWeight.w700),
          ),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: url == null
                  ? null
                  : () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
              icon: const Icon(Ic.navigation),
              label: const Text('Abrir ruta completa'),
            ),
          ),
          const SizedBox(width: 10),
          IconButton.filledTonal(
            tooltip: 'Ordenar desde mi ubicación',
            onPressed: _buscando ? null : _desdeMiUbicacion,
            icon: _buscando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Ic.myLocation),
          ),
        ]),
      ]),
    );
  }
}

/// Muestra si se está compartiendo la ubicación y cualquier problema de GPS.
class _EstadoUbicacion extends ConsumerWidget {
  const _EstadoUbicacion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = ref.watch(compartirUbicacionProvider);
    if (!e.activo) return const SizedBox.shrink();
    final c = context.colores;
    final hayError = e.error != null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tarjeta(
        color: hayError ? c.peligroSuave : c.exitoSuave,
        child: Row(children: [
          Icon(hayError ? Ic.locationOff : Ic.myLocation, color: hayError ? c.peligro : c.exito),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                hayError ? 'No se pudo compartir tu ubicación' : 'Compartiendo tu ubicación',
                style: context.textos.titleSmall?.copyWith(color: hayError ? c.peligro : c.exito),
              ),
              Text(
                hayError
                    ? e.error!
                    : 'Solo la ven los clientes de tus ${e.pedidos.length} pedido(s) en ruta.'
                        '${e.ultimoEnvio == null ? '' : ' Último envío ${Formato.relativo(e.ultimoEnvio!)}.'}',
                style: context.textos.bodySmall,
              ),
            ]),
          ),
          TextButton(
            onPressed: () => ref.read(compartirUbicacionProvider.notifier).enviarAhora(),
            child: const Text('Enviar ahora'),
          ),
        ]),
      ),
    );
  }
}

class _Secciones extends StatelessWidget {
  const _Secciones({required this.lista});
  final List<ServicioRuta> lista;

  @override
  Widget build(BuildContext context) {
    if (lista.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: VistaVacia(
          icono: Ic.deliveryDining,
          titulo: 'Sin servicios asignados',
          mensaje: 'Cuando administración te asigne una recolección o entrega aparecerá aquí y te llegará un aviso.',
        ),
      );
    }
    int porFecha(ServicioRuta a, ServicioRuta b) =>
        (a.fechaClave ?? DateTime(2100)).compareTo(b.fechaClave ?? DateTime(2100));
    final enRuta = lista.where((s) => s.estado.enRuta).toList()..sort(porFecha);
    final recoger = lista.where((s) => s.fase == FaseServicio.recoleccion && !s.estado.enRuta).toList()..sort(porFecha);
    final entregar = lista.where((s) => s.fase == FaseServicio.entrega && !s.estado.enRuta).toList()..sort(porFecha);
    final sucursal = lista.where((s) => s.fase == FaseServicio.enSucursal).toList();
    final terminados = lista.where((s) => s.fase == FaseServicio.terminado).toList();

    List<Widget> seccion(String titulo, IconData icono, List<ServicioRuta> items) => items.isEmpty
        ? const []
        : [
            TituloSeccion('$titulo (${items.length})', icono: icono),
            for (final s in items)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: TarjetaServicioRuta(servicio: s)),
          ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ...seccion('En ruta ahora', Ic.deliveryDining, enRuta),
      ...seccion('Próximas recolecciones', Ic.twoWheeler, recoger),
      ...seccion('Listos para entregar', Ic.inventory2, entregar),
      ...seccion('En sucursal', Ic.store, sucursal),
      ...seccion('Terminados', Ic.history, terminados),
    ]);
  }
}

/// Tarjeta de un servicio en la ruta del repartidor.
class TarjetaServicioRuta extends StatelessWidget {
  /// Crea una instancia de [TarjetaServicioRuta].
  const TarjetaServicioRuta({super.key, required this.servicio});
  /// Servicio.
  final ServicioRuta servicio;

  @override
  Widget build(BuildContext context) {
    final s = servicio;
    final fecha = s.fechaClave;
    return Tarjeta(
      onTap: () => context.push('/reparto/${s.pedidoId}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(Formato.numeroPedido(s.numero), style: context.textos.titleMedium),
          const SizedBox(width: 8),
          Pildora(s.fase.etiqueta, color: context.colores.neutro, fondo: context.colores.neutroSuave),
          const Spacer(),
          ChipEstado(s.estado),
        ]),
        const SizedBox(height: 10),
        if (fecha != null)
          _Linea(Ic.schedule,
              s.fase == FaseServicio.entrega ? 'Entrega ${Formato.fecha(fecha)}' : Formato.fechaHora(fecha), fuerte: true),
        _Linea(Ic.place, s.direccion ?? 'Sin dirección'),
        _Linea(Ic.personOutline, s.clienteNombre),
        if (s.porCobrar && s.fase != FaseServicio.terminado)
          _Linea(Ic.payments, 'Por cobrar: ${Formato.dinero(s.saldo)} (${MetodoPago.nombreDe(s.metodoPago)})'),
      ]),
    );
  }
}

class _Linea extends StatelessWidget {
  const _Linea(this.icono, this.texto, {this.fuerte = false});
  final IconData icono;
  final String texto;
  final bool fuerte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icono, size: 17, color: context.colores.neutro),
          const SizedBox(width: 8),
          Expanded(
            child: Text(texto,
                style: context.textos.bodyMedium?.copyWith(fontWeight: fuerte ? FontWeight.w700 : FontWeight.w500)),
          ),
        ]),
      );
}

// =====================================================================
// Detalle de un servicio (repartidor)
// =====================================================================
/// Pantalla de un servicio en ruta: dirección, cómo llegar, evidencia y cobro.
class ServicioRutaPantalla extends ConsumerWidget {
  /// Crea una instancia de [ServicioRutaPantalla].
  const ServicioRutaPantalla({super.key, required this.pedidoId});
  /// Identificador de pedido.
  final String pedidoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(misServiciosProvider(true));
    return Scaffold(
      appBar: AppBar(title: const Text('Servicio')),
      body: VistaAsync<List<ServicioRuta>>(
        valor: valor,
        alReintentar: () => ref.invalidate(misServiciosProvider),
        datos: (lista) {
          final s = lista.where((x) => x.pedidoId == pedidoId).firstOrNull;
          if (s == null) {
            return const VistaVacia(
              icono: Ic.searchOff,
              titulo: 'Servicio no disponible',
              mensaje: 'Ya no está asignado a ti o se cerró hace más de 30 días.',
            );
          }
          return _DetalleServicio(servicio: s);
        },
      ),
    );
  }
}

class _DetalleServicio extends ConsumerWidget {
  const _DetalleServicio({required this.servicio});
  final ServicioRuta servicio;

  Future<void> _abrirNavegacion() async {
    final s = servicio;
    final destino = s.tieneUbicacion ? '${s.latitud},${s.longitud}' : Uri.encodeComponent(s.direccion ?? '');
    await launchUrl(Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$destino'),
        mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = servicio;
    final avances = s.estado.avancesPara(
      NivelRol.repartidor,
      aDomicilio: true,
      tieneRepartidor: true,
      cotizacionAceptada: s.total > 0,
    );
    final puedeCobrar = s.porCobrar && (s.estado.enRuta || s.estado == EstadoPedido.entregado);
    final evidencias = ref.watch(evidenciasProvider(s.pedidoId)).valueOrNull ?? const <EvidenciaReparto>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Centrado(
          anchoMaximo: 800,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('Pedido ${Formato.numeroPedido(s.numero)}', style: context.textos.headlineSmall),
              const Spacer(),
              ChipEstado(s.estado),
            ]),
            const SizedBox(height: 12),
            if (s.tieneUbicacion)
              MapaLava(
                alto: 220,
                marcadores: [MarcadorMapa(LatLng(s.latitud!, s.longitud!), TipoMarcador.destino, etiqueta: 'Domicilio')],
                zoom: 16,
              )
            else
              AvisoCaja(
                icono: Ic.infoOutline,
                color: context.colores.info,
                fondo: context.colores.infoSuave,
                texto: 'El cliente no marcó la ubicación en el mapa. Usa la dirección escrita.',
              ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _abrirNavegacion,
                  icon: const Icon(Ic.navigation),
                  label: const Text('Cómo llegar'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: s.clienteTelefono == null ? null : () => launchUrl(Uri.parse('tel:${s.clienteTelefono}')),
                  icon: const Icon(Ic.call),
                  label: const Text('Llamar'),
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filledTonal(
                tooltip: 'Mensaje rápido por WhatsApp',
                onPressed: s.clienteTelefono == null ? null : () => mostrarMensajesRapidos(context, s),
                icon: const Icon(Ic.chatBubble),
              ),
            ]),
            if (s.estado.enRuta) ...[const SizedBox(height: 12), const _EstadoUbicacion()],
            const SizedBox(height: 12),
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.fase == FaseServicio.entrega ? 'Entrega' : 'Recolección', style: context.textos.titleMedium),
                const SizedBox(height: 6),
                FilaDato('Cliente', s.clienteNombre, icono: Ic.personOutline),
                if (s.clienteTelefono != null) FilaDato('Teléfono', s.clienteTelefono!, icono: Ic.phone),
                FilaDato('Dirección', s.direccion ?? '—', icono: Ic.place),
                if (s.referencias != null) FilaDato('Referencias', s.referencias!, icono: Ic.signpost),
                if (s.fechaRecoleccion != null)
                  FilaDato('Recolección', Formato.fechaHora(s.fechaRecoleccion), icono: Ic.twoWheeler),
                if (s.fechaEntrega != null)
                  FilaDato('Entrega', Formato.fecha(s.fechaEntrega), icono: Ic.localShipping),
              ]),
            ),
            if (s.notas != null) ...[
              const SizedBox(height: 10),
              AvisoCaja(
                icono: Ic.stickyNote2,
                color: context.colores.atencion,
                fondo: context.colores.atencionSuave,
                texto: 'Notas del cliente: ${s.notas}',
              ),
            ],
            const SizedBox(height: 10),
            Tarjeta(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Servicios', style: context.textos.titleMedium),
                const SizedBox(height: 6),
                for (final l in s.servicios)
                  FilaDato(l.nombre, '${Formato.cantidad(l.cantidad)} ${l.unidad}', icono: Ic.localLaundryService),
                const Divider(height: 22),
                FilaDato('Pago', MetodoPago.nombreDe(s.metodoPago), icono: Ic.accountBalanceWallet),
                if (s.total > 0) FilaDato('Precio final', Formato.dinero(s.total), icono: Ic.receipt),
                if (s.total <= 0 && s.precioEstimado != null)
                  FilaDato('Precio estimado', Formato.dinero(s.precioEstimado), icono: Ic.receipt),
                if (s.saldo != null) FilaDato('Por cobrar', Formato.dinero(s.saldo), icono: Ic.payments),
              ]),
            ),
            const SizedBox(height: 16),
            for (final destino in avances) ..._pasoHacia(context, ref, destino, evidencias),
            if (puedeCobrar)
              BotonAccion(
                texto: 'Registrar cobro',
                icono: Ic.payments,
                estilo: EstiloBoton.tonal,
                alPresionar: () => _registrarCobro(context, ref),
              ),
          ]),
        ),
      ],
    );
  }

  Future<void> _avanzar(BuildContext context, WidgetRef ref, EstadoPedido destino) =>
      ejecutarConAviso(context, () async {
        await ref.read(pedidosRepoProvider).cambiarEstado(servicio.pedidoId, destino);
        ref.invalidate(misServiciosProvider);
        ref.invalidate(resumenDashboardProvider);
      }, exito: 'Listo: ${destino.etiqueta}.');

  /// Lo necesario para pasar a [destino]: la evidencia (si se exige) y el
  /// deslizador para confirmar, que se desbloquea al tener la evidencia.
  List<Widget> _pasoHacia(BuildContext context, WidgetRef ref, EstadoPedido destino, List<EvidenciaReparto> evidencias) {
    final s = servicio;
    final req = evidenciaRequerida(s.estado.valor, destino.valor);
    final evidencia = req == null ? null : evidencias.where((e) => e.tipo == req).firstOrNull;
    final bloqueado = req != null && evidencia == null;
    return [
      if (req != null) ...[
        _BloqueEvidencia(servicio: s, tipo: req, evidencia: evidencia),
        const SizedBox(height: 12),
      ],
      Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Text(
          bloqueado ? 'Se desbloquea al guardar la evidencia.' : _mensajeConfirmacion(destino),
          style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
        ),
      ),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 250),
        child: bloqueado
            ? Container(
                key: const ValueKey('bloqueado'),
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: context.colores.neutroSuave, borderRadius: BorderRadius.circular(30)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Ic.lock, size: 18, color: context.colores.neutro),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(s.estado.textoHacia(destino),
                        overflow: TextOverflow.ellipsis,
                        style: context.textos.titleSmall?.copyWith(color: context.colores.neutro)),
                  ),
                ]),
              )
            : DeslizarParaConfirmar(
                key: ValueKey('deslizar-${destino.valor}'),
                texto: s.estado.textoHacia(destino),
                icono: estiloEstado(context, destino).icono,
                color: destino == EstadoPedido.entregado ? context.colores.exito : null,
                alConfirmar: () => _avanzar(context, ref, destino),
                alActivarAccesible: () async {
                  final ok = await confirmar(
                    context,
                    titulo: s.estado.textoHacia(destino),
                    mensaje: _mensajeConfirmacion(destino),
                  );
                  if (!ok || !context.mounted) return;
                  await _avanzar(context, ref, destino);
                },
              ),
      ),
      const SizedBox(height: 14),
    ];
  }

  String _mensajeConfirmacion(EstadoPedido destino) => switch (destino) {
        EstadoPedido.enRecoleccion =>
          'Se avisará al cliente y verá tu ubicación en el mapa mientras vas en camino. Ten la app abierta durante el trayecto.',
        EstadoPedido.enCamino =>
          'Se avisará al cliente y verá tu ubicación en el mapa hasta que confirmes la entrega.',
        EstadoPedido.enRevision || EstadoPedido.enProduccion =>
          'Confirma que dejaste la ropa en sucursal. Se deja de compartir tu ubicación para este pedido.',
        EstadoPedido.entregado => 'Confirma que el cliente recibió su pedido. Se deja de compartir tu ubicación.',
        _ => 'El pedido pasará a "${destino.etiqueta}".',
      };

  Future<void> _registrarCobro(BuildContext context, WidgetRef ref) async {
    final s = servicio;
    final r = await showModalBottomSheet<({String metodo, double monto, String? folio})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _HojaCobro(saldo: s.saldo ?? 0, metodoInicial: s.metodoPago),
    );
    if (r == null || !context.mounted) return;
    await ejecutarConAviso(context, () async {
      await ref.read(pagosRepoProvider).registrar(
            s.pedidoId,
            metodo: r.metodo,
            monto: r.monto,
            referencia: r.folio == null || r.folio!.isEmpty ? 'Cobrado por repartidor' : 'Terminal · folio ${r.folio}',
          );
      ref.invalidate(misServiciosProvider);
    }, exito: 'Cobro registrado.');
  }
}

/// Tarjeta de evidencia dentro del servicio: pendiente (botón grande para
/// tomarla) o lista (miniatura, datos y opción de repetirla).
class _BloqueEvidencia extends StatelessWidget {
  const _BloqueEvidencia({required this.servicio, required this.tipo, required this.evidencia});
  final ServicioRuta servicio;
  final TipoEvidencia tipo;
  final EvidenciaReparto? evidencia;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final e = evidencia;
    final esEntrega = tipo == TipoEvidencia.entrega;
    if (e == null) {
      return Tarjeta(
        color: c.atencionSuave,
        onTap: () => capturarEvidencia(context, servicio, tipo),
        child: Row(children: [
          IconoDegradado(Ic.camara, color: c.atencion, tamano: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(esEntrega ? 'Toma la evidencia de entrega' : 'Toma la evidencia de recolección',
                  style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                esEntrega
                    ? 'Foto, quién recibió y el código del cliente.'
                    : 'Foto de las bolsas y cuántas prendas llevas.',
                style: context.textos.bodySmall,
              ),
            ]),
          ),
          Icon(Ic.chevronRight, color: c.atencion),
        ]),
      );
    }
    return Tarjeta(
      color: c.exitoSuave,
      child: Row(children: [
        FotoPrivada(e.fotoRuta, alto: 64, ancho: 64, radio: 12),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Ic.escudoCheck, size: 18, color: c.exito),
              const SizedBox(width: 6),
              Flexible(
                child: Text('Evidencia guardada',
                    style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: c.exito)),
              ),
            ]),
            Text(
              [
                Formato.fechaHora(e.fecha),
                if (e.recibio != null) 'Recibió ${e.recibio}',
                if (e.prendas != null) '${e.prendas} prendas',
                if (e.codigoVerificado) 'con código',
              ].join(' · '),
              style: context.textos.bodySmall,
            ),
          ]),
        ),
        TextButton(onPressed: () => capturarEvidencia(context, servicio, tipo), child: const Text('Repetir')),
      ]),
    );
  }
}

/// Cobro contra entrega: efectivo (con cálculo del cambio) o terminal.
class _HojaCobro extends StatefulWidget {
  const _HojaCobro({required this.saldo, required this.metodoInicial});
  final double saldo;
  final String metodoInicial;

  @override
  State<_HojaCobro> createState() => _HojaCobroState();
}

class _HojaCobroState extends State<_HojaCobro> {
  late String _metodo = widget.metodoInicial == 'tarjeta_entrega' ? 'tarjeta_entrega' : 'efectivo';
  late final _monto = TextEditingController(text: widget.saldo.toStringAsFixed(2));
  final _pagaCon = TextEditingController();
  final _folio = TextEditingController();

  @override
  void dispose() {
    _monto.dispose();
    _pagaCon.dispose();
    _folio.dispose();
    super.dispose();
  }

  double? _num(String t) => double.tryParse(t.replaceAll(',', '.').replaceAll(r'$', '').trim());

  /// Billetes con los que probablemente pagará (mayores que el monto).
  List<double> get _sugerencias {
    final m = _num(_monto.text) ?? widget.saldo;
    final opciones = <double>{};
    for (final b in const [50.0, 100.0, 200.0, 500.0, 1000.0]) {
      if (b >= m) opciones.add(b);
      if (opciones.length == 3) break;
    }
    final redondo = (m / 100).ceil() * 100.0;
    if (redondo > m) opciones.add(redondo);
    return (opciones.toList()..sort()).take(4).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final monto = _num(_monto.text);
    final pagaCon = _num(_pagaCon.text);
    final cambio = (monto != null && pagaCon != null) ? pagaCon - monto : null;
    final montoValido = monto != null && monto > 0 && monto <= widget.saldo + 0.001;
    final efectivo = _metodo == 'efectivo';

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconoDegradado(Ic.monedas, color: c.exito, tamano: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Registrar cobro', style: context.textos.titleLarge),
                Text('Por cobrar: ${Formato.dinero(widget.saldo)}',
                    style: context.textos.bodySmall?.copyWith(color: c.neutro)),
              ]),
            ),
          ]),
          const SizedBox(height: 16),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'efectivo', label: Text('Efectivo'), icon: Icon(Ic.billete)),
              ButtonSegment(value: 'tarjeta_entrega', label: Text('Terminal'), icon: Icon(Ic.creditCard)),
            ],
            selected: {_metodo},
            onSelectionChanged: (v) => setState(() => _metodo = v.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _monto,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Monto que cobras',
              prefixText: r'$ ',
              errorText: _monto.text.isEmpty || montoValido ? null : 'Entre \$1 y ${Formato.dinero(widget.saldo)}',
            ),
          ),
          if (efectivo) ...[
            const SizedBox(height: 14),
            Text('¿Con cuánto paga?', style: context.textos.labelLarge),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(
                label: const Text('Exacto'),
                selected: pagaCon != null && monto != null && (pagaCon - monto).abs() < 0.005,
                onSelected: (_) => setState(() => _pagaCon.text = _monto.text),
              ),
              for (final b in _sugerencias)
                ChoiceChip(
                  label: Text(Formato.dinero(b)),
                  selected: pagaCon == b,
                  onSelected: (_) => setState(() => _pagaCon.text = b.toStringAsFixed(0)),
                ),
            ]),
            const SizedBox(height: 10),
            TextField(
              controller: _pagaCon,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Otro monto', prefixText: r'$ '),
            ),
            const SizedBox(height: 12),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: cambio == null
                  ? const SizedBox.shrink()
                  : Container(
                      key: ValueKey(cambio < 0),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cambio < 0 ? c.peligroSuave : c.exitoSuave,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(children: [
                        Icon(cambio < 0 ? Ic.alerta : Ic.vuelto, color: cambio < 0 ? c.peligro : c.exito),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(cambio < 0 ? 'Le faltan ${Formato.dinero(-cambio)}' : 'Cambio a entregar',
                              style: context.textos.titleSmall),
                        ),
                        if (cambio >= 0)
                          Text(Formato.dinero(cambio),
                              style: context.textos.headlineSmall?.copyWith(color: c.exito, fontWeight: FontWeight.w900)),
                      ]),
                    ),
            ),
          ] else ...[
            const SizedBox(height: 12),
            TextField(
              controller: _folio,
              decoration: const InputDecoration(labelText: 'Folio del ticket (opcional)', prefixIcon: Icon(Ic.numeral)),
            ),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: !montoValido || (efectivo && cambio != null && cambio < 0)
                ? null
                : () => Navigator.pop(context, (metodo: _metodo, monto: monto, folio: efectivo ? null : _folio.text.trim())),
            icon: const Icon(Ic.check),
            label: Text(montoValido ? 'Registrar ${Formato.dinero(monto)}' : 'Registrar'),
          ),
        ]),
      ),
    );
  }
}
