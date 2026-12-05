import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pago.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/entidades/varios.dart';
import '../../../dominio/reglas/calculadora_carga.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../../dominio/reglas/panel_operacion.dart';
import '../../../dominio/reglas/tendencia.dart';
import '../../../dominio/repositorios/repositorios.dart';
import '../../componentes/componentes.dart';
import '../../componentes/evidencias.dart';
import '../../componentes/graficas_modernas.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../componentes/tarjeta_pedido.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../actividad/actividad_pantalla.dart';
import '../reparto/reparto_pantallas.dart';
import '../../../core/tema/iconos.dart';

/// Pantalla de inicio. Muestra un panel distinto según el rol de la persona.
class DashboardPantalla extends ConsumerWidget {
  /// Crea una instancia de [DashboardPantalla].
  const DashboardPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilActualProvider);
    if (perfil == null) return const Scaffold(body: VistaCargando());
    return switch (perfil.nivel) {
      NivelRol.cliente => _DashboardCliente(perfil: perfil),
      NivelRol.empleado => _DashboardEmpleado(perfil: perfil),
      NivelRol.administrador => _DashboardAdmin(perfil: perfil),
      NivelRol.repartidor => DashboardRepartidor(perfil: perfil),
    };
  }
}

/// Encabezado con saludo y degradado de marca.
class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.perfil, required this.subtitulo, this.accion, this.accionSuperior});
  final Perfil perfil;
  final String subtitulo;
  final Widget? accion;

  /// Botón pequeño junto al nombre (p. ej. la campana de avisos).
  final Widget? accionSuperior;

  String get _saludo {
    final h = DateTime.now().hour;
    if (h < 12) return 'Buenos días';
    if (h < 19) return 'Buenas tardes';
    return 'Buenas noches';
  }

  IconData get _iconoMomento {
    final h = DateTime.now().hour;
    return h >= 6 && h < 19 ? Ic.sol : Ic.luna;
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
      child: Container(
        width: double.infinity,
        decoration: const BoxDecoration(gradient: PaletaLava.degradado),
        child: Stack(children: [
          // Burbujas decorativas.
          const Positioned(right: -30, top: -40, child: _Burbuja(130, 0.10)),
          const Positioned(right: 70, bottom: -26, child: _Burbuja(70, 0.08)),
          const Positioned(left: -18, bottom: 18, child: _Burbuja(42, 0.07)),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Icon(_iconoMomento, color: const Color(0xFFFFE08A), size: 18),
                      const SizedBox(width: 6),
                      Text('$_saludo,', style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15)),
                    ]),
                    const SizedBox(height: 2),
                    Text(perfil.nombre.isEmpty ? perfil.nombreCompleto : perfil.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900, letterSpacing: -0.5)),
                  ]),
                ),
                if (accionSuperior != null)
                  accionSuperior!
                else
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                    ),
                    child: Text(perfil.rol.nombre,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
              ]),
              const SizedBox(height: 6),
              Text(subtitulo, style: const TextStyle(color: Color(0xE6FFFFFF), fontSize: 15)),
              if (accion != null) ...[const SizedBox(height: 16), accion!],
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Burbuja extends StatelessWidget {
  const _Burbuja(this.tamano, this.opacidad);
  final double tamano;
  final double opacidad;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white.withValues(alpha: opacidad),
        border: Border.all(color: Colors.white.withValues(alpha: opacidad + 0.08)),
      ),
    );
  }
}

/// Consejo de cuidado de la ropa (cambia cada día; se puede ver otro).
class _ConsejoDelDia extends StatefulWidget {
  const _ConsejoDelDia();

  @override
  State<_ConsejoDelDia> createState() => _ConsejoDelDiaState();
}

class _ConsejoDelDiaState extends State<_ConsejoDelDia> {
  int _desfase = 0;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Tarjeta(
      color: c.atencionSuave,
      onTap: () => setState(() => _desfase++),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconoBurbuja(Ic.tipsAndUpdates, color: c.atencion, fondo: c.atencion.withValues(alpha: 0.15)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_desfase == 0 ? 'Consejo del día' : 'Otro consejo',
                style: context.textos.labelLarge?.copyWith(color: c.atencion)),
            const SizedBox(height: 4),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(consejoDelDia(DateTime.now(), desfase: _desfase),
                  key: ValueKey(_desfase), style: context.textos.bodyMedium),
            ),
            const SizedBox(height: 6),
            Text('Toca para ver otro', style: context.textos.bodySmall?.copyWith(color: c.neutro)),
          ]),
        ),
      ]),
    );
  }
}

/// Acceso destacado a la calculadora de carga.
class _AccesoCalculadora extends StatelessWidget {
  const _AccesoCalculadora();

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      onTap: () => context.push('/calculadora'),
      child: Row(children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(gradient: PaletaLava.degradado, borderRadius: BorderRadius.circular(14)),
          child: const Icon(Ic.bascula, color: Colors.white),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('¿Cuántos kilos son?', style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            Text('Cuenta tus prendas y conoce el peso y precio estimado antes de pedir.',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          ]),
        ),
        Icon(Ic.chevronRight, color: context.esquema.primary),
      ]),
    );
  }
}

Widget _cuerpo(BuildContext context, WidgetRef ref, List<Widget> hijos) {
  return RefreshIndicator(
    onRefresh: () async {
      ref.invalidate(resumenDashboardProvider);
      ref.invalidate(pedidosProvider);
      ref.invalidate(pedidosActivosClienteProvider);
      await ref.read(resumenDashboardProvider.future);
    },
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [Centrado(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: hijos))],
    ),
  );
}

Widget _listaPedidos(BuildContext context, AsyncValue<List<Pedido>> valor,
    {required String vacio, bool mostrarCliente = false, int maximo = 5}) {
  return valor.when(
    skipLoadingOnRefresh: true,
    skipLoadingOnReload: true,
    loading: () => const EsqueletoLista(elementos: 2),
    error: (e, _) => VistaError(error: e),
    data: (lista) => lista.isEmpty
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(vacio, style: TextStyle(color: context.colores.neutro)),
          )
        : Column(children: [
            for (final p in lista.take(maximo))
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TarjetaPedido(pedido: p, mostrarCliente: mostrarCliente),
              ),
          ]),
  );
}

// =====================================================================
// CLIENTE
// =====================================================================
class _DashboardCliente extends ConsumerWidget {
  const _DashboardCliente({required this.perfil});
  final Perfil perfil;

  static const _recientes = FiltroPedidos(soloMios: true, limite: 6);

  /// El pedido que más le importa ahora: primero el que va en ruta, luego
  /// el que espera respuesta, luego el más reciente.
  static Pedido? _principal(List<Pedido> activos) {
    if (activos.isEmpty) return null;
    for (final p in activos) {
      if (p.estado.enRuta) return p;
    }
    for (final p in activos) {
      if (p.estado == EstadoPedido.cotizado) return p;
    }
    return activos.first;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumen = ref.watch(resumenDashboardProvider);
    final activos = ref.watch(pedidosActivosClienteProvider);
    final recientes = ref.watch(pedidosProvider(_recientes));
    final lista = activos.maybeWhen(data: (l) => l, orElse: () => const <Pedido>[]);
    final porResponder = lista.where((p) => p.estado == EstadoPedido.cotizado).toList();
    final r = resumen.maybeWhen(data: (r) => r, orElse: () => const ResumenDashboard({}));
    final principal = _principal(lista);
    final noLeidas = ref.watch(noLeidasProvider);

    return Scaffold(
      body: SafeArea(
        child: _cuerpo(context, ref, [
          _Encabezado(
            perfil: perfil,
            subtitulo: principal == null ? '¿Qué necesitas lavar hoy?' : 'Así va tu ropa.',
            accionSuperior: _Campana(noLeidas: noLeidas),
          ),
          const SizedBox(height: 16),
          if (perfil.rolSolicitado != null) ...[
            AvisoCaja(
              icono: Ic.hourglassTop,
              color: context.colores.info,
              fondo: context.colores.infoSuave,
              texto: 'Tu solicitud para ser ${perfil.rolSolicitado!.etiqueta.toLowerCase()} está en revisión. '
                  'Mientras tanto puedes usar LavaYa como cliente.',
            ),
            const SizedBox(height: 12),
          ],
          AparecerEscalonado(
            indice: 1,
            child: activos.isLoading && !activos.hasValue
                ? const EsqueletoLista(elementos: 1, alto: 150)
                : principal != null
                    ? _PedidoActivo(pedido: principal, total: lista.length)
                    : _SinPedidoActivo(onTap: () => context.go('/pedidos/nuevo')),
          ),
          const SizedBox(height: 12),
          const AparecerEscalonado(indice: 2, child: _AccesoCalculadora()),
          const SizedBox(height: 8),
          const TituloSeccion('Accesos rápidos'),
          AparecerEscalonado(
            indice: 3,
            child: _AccesosRapidos(opciones: [
              (Ic.twoWheeler, 'Solicitar recolección', '/pedidos/nuevo'),
              (Ic.receiptLong, 'Mis pedidos', '/pedidos'),
              (Ic.locationOn, 'Mis direcciones', '/perfil/direcciones'),
              (Ic.localLaundryService, 'Servicios y precios', '/catalogo'),
            ]),
          ),
          const SizedBox(height: 12),
          const AparecerEscalonado(indice: 4, child: _ConsejoDelDia()),
          if (r.entero('borradores') > 0) ...[
            const SizedBox(height: 12),
            Tarjeta(
              onTap: () => context.go('/pedidos'),
              child: Row(children: [
                IconoBurbuja(Ic.editNote, color: context.colores.neutro),
                const SizedBox(width: 12),
                Expanded(
                    child: Text('Tienes ${r.entero('borradores')} pedido(s) en borrador sin enviar.',
                        style: context.textos.bodyLarge)),
                const Icon(Ic.chevronRight),
              ]),
            ),
          ],
          if (porResponder.isNotEmpty && porResponder.first.id != principal?.id) ...[
            const SizedBox(height: 8),
            const TituloSeccion('Cotizaciones por responder', icono: Ic.requestQuote),
            for (final p in porResponder)
              Padding(padding: const EdgeInsets.only(bottom: 12), child: TarjetaPedido(pedido: p)),
          ],
          if (lista.length > 1) ...[
            const SizedBox(height: 8),
            TituloSeccion('Otros pedidos en curso', accion: 'Ver todos', alAccion: () => context.go('/pedidos')),
            _listaPedidos(context, AsyncValue.data(lista.where((p) => p.id != principal?.id).toList()),
                vacio: '', maximo: 3),
          ],
          const SizedBox(height: 8),
          const TituloSeccion('Pedidos recientes', icono: Ic.history),
          _listaPedidos(
            context,
            recientes.whenData((l) => l.where((p) => p.estado.esFinal).toList()),
            vacio: 'Aquí aparecerán tus pedidos entregados o cancelados.',
            maximo: 3,
          ),
        ]),
      ),
    );
  }
}

class _Campana extends StatelessWidget {
  const _Campana({required this.noLeidas});
  final int noLeidas;

  @override
  Widget build(BuildContext context) {
    final icono = const Icon(Ic.notifications, color: Colors.white);
    return IconButton(
      tooltip: 'Notificaciones',
      onPressed: () => context.push('/notificaciones'),
      icon: noLeidas == 0 ? icono : Badge(label: Text(noLeidas > 99 ? '99+' : '$noLeidas'), child: icono),
    );
  }
}

/// Tarjeta principal con el pedido activo, su estado y tiempo estimado.
class _PedidoActivo extends ConsumerWidget {
  const _PedidoActivo({required this.pedido, required this.total});
  final Pedido pedido;
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = pedido;
    final estimacion = ref.watch(estimacionPedidoProvider(p.id)).maybeWhen(data: (e) => e, orElse: () => null);
    final estilo = estiloEstado(context, p.estado);
    final (titulo, detalle) = _textos(p, estimacion);
    return Tarjeta(
      onTap: () => context.push('/pedidos/${p.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Pedido activo', style: context.textos.labelLarge?.copyWith(color: context.colores.neutro)),
          const Spacer(),
          if (total > 1) Text('1 de $total', style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          IconoBurbuja(estilo.icono, color: estilo.color, fondo: estilo.fondo, tamano: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: context.textos.titleLarge),
              const SizedBox(height: 2),
              Text('${Formato.numeroPedido(p.numero)} · ${p.resumenServicios}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: context.textos.bodyMedium),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        MiniProgreso(p.estado, aDomicilio: p.requiereEntrega),
        const SizedBox(height: 12),
        Row(children: [
          Icon(Ic.schedule, size: 18, color: context.colores.neutro),
          const SizedBox(width: 6),
          Expanded(child: Text(detalle, style: context.textos.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          if (p.estado.enRuta)
            Expanded(
              child: FilledButton.icon(
                onPressed: () => context.push('/seguimiento/${p.id}'),
                icon: const Icon(Ic.map),
                label: const Text('Seguir en el mapa'),
              ),
            )
          else if (p.estado == EstadoPedido.cotizado)
            Expanded(
              child: FilledButton.icon(
                onPressed: () => context.push('/pedidos/${p.id}'),
                icon: const Icon(Ic.requestQuote),
                label: const Text('Revisar cotización'),
              ),
            )
          else
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: () => context.push('/pedidos/${p.id}'),
                icon: const Icon(Ic.visibility),
                label: const Text('Ver detalle'),
              ),
            ),
        ]),
      ]),
    );
  }

  static (String, String) _textos(Pedido p, EstimacionEntrega? e) {
    final entrega = p.fechaEntregaConfirmada ?? (e != null && e.estimada ? e.fecha : null);
    final textoEntrega = entrega == null
        ? 'Te avisaremos la fecha de entrega.'
        : '${p.fechaEntregaConfirmada != null ? 'Entrega' : 'Entrega estimada'}: ${Formato.fecha(entrega)}';
    return switch (p.estado) {
      EstadoPedido.recibido when p.requiereEntrega => (
          'Recolección programada',
          p.fechaRecoleccion == null ? 'Te avisaremos cuando pasemos.' : 'Pasaremos el ${Formato.fechaHora(p.fechaRecoleccion)}'
        ),
      EstadoPedido.enRecoleccion => ('Vamos por tu ropa', 'El repartidor va en camino a tu domicilio.'),
      EstadoPedido.enCamino => ('Tu pedido va en camino', 'El repartidor salió a entregarlo.'),
      EstadoPedido.cotizado => ('Cotización lista', 'Revisa el precio final y acéptalo para continuar.'),
      EstadoPedido.listo when !p.requiereEntrega => ('Listo para recoger', 'Puedes pasar a sucursal.'),
      _ => (p.estado.etiqueta, textoEntrega),
    };
  }
}

class _SinPedidoActivo extends StatelessWidget {
  const _SinPedidoActivo({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      onTap: onTap,
      child: Row(children: [
        IconoBurbuja(Ic.localLaundryService, tamano: 52),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Sin pedidos en curso', style: context.textos.titleMedium),
            const SizedBox(height: 2),
            Text('Programa una recolección y te llevamos la ropa limpia a casa.', style: context.textos.bodyMedium),
          ]),
        ),
        const Icon(Ic.chevronRight),
      ]),
    );
  }
}

/// Botones grandes de acceso rápido (2 por fila en teléfono).
class _AccesosRapidos extends StatelessWidget {
  const _AccesosRapidos({required this.opciones});
  final List<(IconData, String, String)> opciones;

  @override
  Widget build(BuildContext context) {
    return CuadriculaDatos(hijos: [
      for (final (icono, texto, ruta) in opciones)
        Tarjeta(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
          onTap: () => ruta.startsWith('/perfil/') || ruta == '/catalogo' || ruta == '/calculadora'
              ? context.push(ruta)
              : context.go(ruta),
          child: Row(children: [
            IconoBurbuja(icono, tamano: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Text(texto, maxLines: 2, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
    ]);
  }
}

// =====================================================================
// EMPLEADO
// =====================================================================
class _DashboardEmpleado extends ConsumerWidget {
  const _DashboardEmpleado({required this.perfil});
  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumen = ref.watch(resumenDashboardProvider);
    final r = resumen.maybeWhen(data: (r) => r, orElse: () => const ResumenDashboard({}));
    final porRevisar = ref.watch(pedidosProvider(const FiltroPedidos(estados: [EstadoPedido.recibido], sinAsignar: true)));
    final asignados = ref.watch(pedidosProvider(FiltroPedidos(
      asignadosA: perfil.id,
      estados: const [
        EstadoPedido.enRevision,
        EstadoPedido.cotizado,
        EstadoPedido.confirmado,
        EstadoPedido.enProduccion,
        EstadoPedido.listo,
      ],
    )));
    final entregas = asignados.whenData((l) {
      final conFecha = l.where((p) => p.fechaEntregaConfirmada != null).toList()
        ..sort((a, b) => a.fechaEntregaConfirmada!.compareTo(b.fechaEntregaConfirmada!));
      return conFecha;
    });

    return Scaffold(
      body: SafeArea(
        child: _cuerpo(context, ref, [
          _Encabezado(
            perfil: perfil,
            subtitulo: 'Tus pedidos y actividades de hoy.',
            accion: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: PaletaLava.primario),
              onPressed: () => context.go('/agenda'),
              icon: const Icon(Ic.calendarMonth),
              label: const Text('Ver agenda de entregas'),
            ),
          ),
          const SizedBox(height: 16),
          CuadriculaDatos(hijos: [
            TarjetaDato(icono: Ic.assignmentInd, valor: '${r.entero('asignados')}', etiqueta: 'Pedidos asignados'),
            TarjetaDato(
              icono: Ic.manageSearch,
              valor: '${r.entero('pendientes_revision')}',
              etiqueta: 'Pendientes de revisión',
              color: context.colores.atencion,
            ),
            TarjetaDato(
              icono: Ic.localLaundryService,
              valor: '${r.entero('en_proceso')}',
              etiqueta: 'En proceso',
              color: context.colores.info,
            ),
            TarjetaDato(
              icono: Ic.localShipping,
              valor: '${r.entero('proximas_entregas')}',
              etiqueta: 'Entregas en 3 días',
              color: context.colores.exito,
            ),
          ]),
          const SizedBox(height: 8),
          _AvisoRutas(resumen: r),
          const _PagosPorVerificar(),
          const TituloSeccion('Nuevos sin asignar', icono: Ic.inbox),
          _listaPedidos(context, porRevisar, vacio: 'No hay pedidos nuevos por revisar.', mostrarCliente: true),
          const TituloSeccion('Mis pedidos en proceso', icono: Ic.assignmentInd),
          _listaPedidos(context, asignados, vacio: 'No tienes pedidos asignados.', mostrarCliente: true),
          const TituloSeccion('Próximas entregas', icono: Ic.localShipping),
          _listaPedidos(context, entregas, vacio: 'Sin entregas programadas.', mostrarCliente: true, maximo: 3),
        ]),
      ),
    );
  }
}

// =====================================================================
// ADMINISTRADOR
// =====================================================================
class _DashboardAdmin extends ConsumerWidget {
  const _DashboardAdmin({required this.perfil});
  final Perfil perfil;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumen = ref.watch(resumenDashboardProvider);
    final r = resumen.maybeWhen(data: (r) => r, orElse: () => const ResumenDashboard({}));
    final nuevos = ref.watch(pedidosProvider(const FiltroPedidos(estados: [EstadoPedido.recibido])));
    final enCurso = ref.watch(pedidosProvider(const FiltroPedidos(
        estados: [EstadoPedido.confirmado, EstadoPedido.enProduccion, EstadoPedido.listo])));
    final proximos = enCurso.whenData((l) {
      final hoy = DateTime.now();
      final limite = DateTime(hoy.year, hoy.month, hoy.day).add(const Duration(days: 4));
      return l.where((p) => p.fechaEntregaConfirmada != null && p.fechaEntregaConfirmada!.isBefore(limite)).toList()
        ..sort((a, b) => a.fechaEntregaConfirmada!.compareTo(b.fechaEntregaConfirmada!));
    });
    final ventas = r.numero('ventas_aprobadas_mes');
    final acciones = accionesPendientesAdmin(
      r,
      solicitudes: ref.watch(solicitudesRolProvider).maybeWhen(data: (l) => l.length, orElse: () => 0),
      pagosPorVerificar: ref.watch(pagosPorVerificarProvider).maybeWhen(data: (l) => l.length, orElse: () => 0),
    );

    return Scaffold(
      body: SafeArea(
        child: _cuerpo(context, ref, [
          AparecerEscalonado(
            indice: 0,
            child: _Encabezado(
              perfil: perfil,
              subtitulo: 'Resumen de la operación en tiempo real.',
              accion: resumen.hasValue ? _PulsoOperacion(acciones: acciones) : null,
            ),
          ),
          const SizedBox(height: 16),
          const AparecerEscalonado(indice: 1, child: _TarjetaTendencia()),
          const SizedBox(height: 12),
          if (acciones.isNotEmpty) ...[
            AparecerEscalonado(indice: 2, child: _CentroAcciones(acciones: acciones)),
            const SizedBox(height: 8),
          ],
          const TituloSeccion('Flujo de pedidos', icono: Ic.route),
          const AparecerEscalonado(indice: 3, child: _TableroFlujo()),
          const SizedBox(height: 8),
          const TituloSeccion('Indicadores', icono: Ic.insights),
          AparecerEscalonado(
            indice: 4,
            child: resumen.isLoading && !resumen.hasValue
                ? const EsqueletoLista(elementos: 2)
                : CuadriculaDatos(hijos: [
                    TarjetaDato(
                      icono: Ic.inbox,
                      valor: '${r.entero('pedidos_nuevos')}',
                      etiqueta: 'Pedidos nuevos',
                      onTap: () => context.go('/pedidos'),
                    ),
                    TarjetaDato(
                      icono: Ic.requestQuote,
                      valor: '${r.entero('cotizaciones_pendientes')}',
                      etiqueta: 'Cotizaciones sin respuesta',
                      color: context.colores.atencion,
                      onTap: () => context.go('/cotizaciones'),
                    ),
                    TarjetaDato(
                      icono: Ic.manageSearch,
                      valor: '${r.entero('por_cotizar')}',
                      etiqueta: 'En revisión (por cotizar)',
                      color: context.colores.atencion,
                    ),
                    TarjetaDato(
                      icono: Ic.localShipping,
                      valor: '${r.entero('proximos_a_entregar')}',
                      etiqueta: 'Entregas en 3 días',
                      color: context.colores.exito,
                    ),
                    TarjetaDato(
                      icono: Ic.localLaundryService,
                      valor: '${r.entero('en_produccion')}',
                      etiqueta: 'En producción',
                      color: context.colores.info,
                    ),
                    TarjetaDato(
                      icono: Ic.deliveryDining,
                      valor: '${r.entero('en_ruta')}',
                      etiqueta: 'Pedidos en ruta',
                      color: context.colores.atencion,
                      onTap: () => context.go('/repartidores'),
                    ),
                    TarjetaDato(
                      icono: Ic.twoWheeler,
                      valor: '${r.entero('repartidores_disponibles')}',
                      etiqueta: 'Repartidores disponibles',
                      color: context.colores.exito,
                      onTap: () => context.go('/repartidores'),
                    ),
                    TarjetaDato(
                      icono: Ic.group,
                      valor: '${r.entero('clientes')}',
                      etiqueta: 'Clientes registrados',
                      onTap: () => context.go('/usuarios'),
                    ),
                    if (ventas != null && ventas > 0)
                      TarjetaDato(
                        icono: Ic.payments,
                        valor: Formato.dinero(ventas),
                        etiqueta: 'Ventas aprobadas este mes',
                        color: context.colores.exito,
                        onTap: () => context.go('/reportes'),
                      ),
                  ]),
          ),
          const SizedBox(height: 8),
          const TituloSeccion('Accesos rápidos'),
          const AparecerEscalonado(indice: 5, child: _AccesosAdmin()),
          const SizedBox(height: 8),
          const _PagosPorVerificar(),
          TituloSeccion('Pedidos nuevos', accion: 'Ver todos', alAccion: () => context.go('/pedidos')),
          _listaPedidos(context, nuevos, vacio: 'No hay pedidos nuevos.', mostrarCliente: true),
          const TituloSeccion('Próximos a entregar', icono: Ic.localShipping),
          _listaPedidos(context, proximos, vacio: 'Sin entregas en los próximos días.', mostrarCliente: true),
          const _TarjetaSatisfaccion(),
          TituloSeccion('Actividad reciente', accion: 'Ver todo', alAccion: () => context.go('/actividad')),
          const ResumenActividad(maximo: 6),
        ]),
      ),
    );
  }
}

/// Pedidos de los últimos 7 días con gráfica de línea y comparación con la
/// semana anterior.
class _TarjetaTendencia extends ConsumerWidget {
  const _TarjetaTendencia();

  static const _dias = ['D', 'L', 'M', 'M', 'J', 'V', 'S'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(tendenciaPedidosProvider);
    final hoy = DateTime.now();
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF14213D), Color(0xFF1B3A6B), Color(0xFF2362B0)],
        ),
        boxShadow: [BoxShadow(color: context.colores.sombra, blurRadius: 20, offset: const Offset(0, 8))],
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 14),
      child: valor.when(
        skipLoadingOnRefresh: true,
        loading: () => const SizedBox(
          height: 150,
          child: Center(child: CircularProgressIndicator(color: Colors.white)),
        ),
        error: (e, _) => Text('No se pudo cargar la tendencia: $e', style: const TextStyle(color: Colors.white)),
        data: (t) {
          final cambio = t.cambio;
          final sube = (cambio ?? 0) >= 0;
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Ic.insights, color: Color(0xFF8AB8FF), size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Pedidos · últimos 7 días',
                    style: TextStyle(color: Color(0xCCFFFFFF), fontWeight: FontWeight.w700)),
              ),
              if (cambio != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: (sube ? const Color(0xFF2ECC71) : const Color(0xFFFF6B6B)).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${sube ? '▲' : '▼'} ${cambio.abs().toStringAsFixed(0)}%',
                    style: TextStyle(
                      color: sube ? const Color(0xFF7CF0B0) : const Color(0xFFFFA3A3),
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 6),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: t.total.toDouble()),
                duration: const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (_, v, __) => Text('${v.round()}',
                    style: const TextStyle(color: Colors.white, fontSize: 40, fontWeight: FontWeight.w900, height: 1)),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  cambio == null ? 'pedidos' : 'pedidos · ${t.anterior} la semana pasada',
                  style: const TextStyle(color: Color(0xB3FFFFFF)),
                ),
              ),
            ]),
            const SizedBox(height: 10),
            LineaTendencia(valores: t.serie, color: const Color(0xFF8AB8FF)),
            const SizedBox(height: 6),
            Row(children: [
              for (var d = 6; d >= 0; d--)
                Expanded(
                  child: Text(
                    _dias[hoy.subtract(Duration(days: d)).weekday % 7],
                    textAlign: d == 6 ? TextAlign.left : (d == 0 ? TextAlign.right : TextAlign.center),
                    style: TextStyle(
                      color: d == 0 ? Colors.white : const Color(0x99FFFFFF),
                      fontWeight: d == 0 ? FontWeight.w900 : FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
            ]),
          ]);
        },
      ),
    );
  }
}

/// Tablero tipo "tubería": cuántos pedidos hay en cada etapa, la dona de
/// distribución y aviso de la etapa más cargada.
class _TableroFlujo extends ConsumerWidget {
  const _TableroFlujo();

  static const _filtro = FiltroPedidos(estados: etapasFlujo);

  static String corto(EstadoPedido e) => switch (e) {
        EstadoPedido.recibido => 'Recibidos',
        EstadoPedido.enRevision => 'Revisión',
        EstadoPedido.cotizado => 'Cotizados',
        EstadoPedido.confirmado => 'Aceptados',
        EstadoPedido.enRecoleccion => 'Recolección',
        EstadoPedido.enProduccion => 'Producción',
        EstadoPedido.listo => 'Listos',
        EstadoPedido.enCamino => 'En camino',
        _ => e.etiqueta,
      };

  static Color colorDe(EstadoPedido e) => switch (e) {
        EstadoPedido.recibido => const Color(0xFF2D8CE0),
        EstadoPedido.enRevision => const Color(0xFF7B5CD6),
        EstadoPedido.cotizado => const Color(0xFFE0A100),
        EstadoPedido.confirmado => const Color(0xFF0F9D8F),
        EstadoPedido.enRecoleccion => const Color(0xFFE07A1F),
        EstadoPedido.enProduccion => const Color(0xFF2362B0),
        EstadoPedido.listo => const Color(0xFF1E9E55),
        EstadoPedido.enCamino => const Color(0xFFD9534F),
        _ => const Color(0xFF5B6B84),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(pedidosProvider(_filtro));
    if (valor.isLoading && !valor.hasValue) return const EsqueletoLista(elementos: 1, alto: 200);
    final lista = valor.maybeWhen(data: (l) => l, orElse: () => const <Pedido>[]);
    final conteo = contarPorEtapa(lista.map((p) => p.estado));
    final total = conteo.values.fold(0, (a, b) => a + b);
    final cuello = cuelloDeBotella(conteo);

    return Tarjeta(
      padding: const EdgeInsets.fromLTRB(0, 16, 0, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // Etapas en fila deslizable.
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: etapasFlujo.length,
            separatorBuilder: (_, __) => Icon(Ic.chevronRight, size: 18, color: context.colores.neutro),
            itemBuilder: (context, i) {
              final e = etapasFlujo[i];
              final n = conteo[e] ?? 0;
              final color = colorDe(e);
              final destacado = e == cuello;
              return Semantics(
                button: true,
                label: '${corto(e)}: $n',
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => context.go('/pedidos'),
                  child: Container(
                    width: 96,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: n == 0 ? 0.05 : 0.12),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: destacado ? color : Colors.transparent, width: 2),
                    ),
                    child: ExcludeSemantics(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Container(
                          width: 26,
                          height: 4,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                        ),
                        const Spacer(),
                        Text('$n',
                            style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w900,
                                color: n == 0 ? context.colores.neutro : color)),
                        Text(corto(e),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.textos.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(children: [
            Dona(
              tamano: 120,
              segmentos: [for (final e in etapasFlujo) SegmentoDona((conteo[e] ?? 0).toDouble(), colorDe(e))],
              centro: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$total', style: context.textos.headlineSmall?.copyWith(fontWeight: FontWeight.w900)),
                Text('activos', style: context.textos.labelSmall?.copyWith(color: context.colores.neutro)),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in etapasFlujo.where((e) => (conteo[e] ?? 0) > 0).take(5))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(children: [
                      Container(width: 10, height: 10, decoration: BoxDecoration(color: colorDe(e), shape: BoxShape.circle)),
                      const SizedBox(width: 8),
                      Expanded(child: Text(corto(e), style: context.textos.bodySmall)),
                      Text('${total == 0 ? 0 : ((conteo[e]! / total) * 100).round()}%',
                          style: context.textos.bodySmall?.copyWith(fontWeight: FontWeight.w800)),
                    ]),
                  ),
                if (total == 0)
                  Text('No hay pedidos en curso.', style: context.textos.bodyMedium?.copyWith(color: context.colores.neutro)),
              ]),
            ),
          ]),
        ),
        if (cuello != null) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: AvisoCaja(
              icono: Ic.warningAmber,
              color: context.colores.atencion,
              fondo: context.colores.atencionSuave,
              texto: 'La etapa con más pedidos es "${corto(cuello)}" (${conteo[cuello]}). '
                  'Si se acumulan ahí, conviene reforzarla.',
            ),
          ),
        ],
      ]),
    );
  }
}

/// Estado general dentro del encabezado: cuántos pendientes hay o "todo al día".
class _PulsoOperacion extends StatelessWidget {
  const _PulsoOperacion({required this.acciones});
  final List<AccionPendiente> acciones;

  @override
  Widget build(BuildContext context) {
    final total = acciones.fold<int>(0, (s, a) => s + a.cantidad);
    final alDia = total == 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: Row(children: [
        RepaintBoundary(child: _PuntoLatido(color: alDia ? const Color(0xFF7CF0B0) : const Color(0xFFFFD166))),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            alDia ? 'Todo al día: no hay pendientes urgentes.' : '$total pendiente(s) necesitan tu atención.',
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
        Icon(alDia ? Ic.checkCircle : Ic.bolt, color: Colors.white),
      ]),
    );
  }
}

/// Punto que "late" para indicar que el panel está en vivo.
class _PuntoLatido extends StatefulWidget {
  const _PuntoLatido({required this.color});
  final Color color;

  @override
  State<_PuntoLatido> createState() => _PuntoLatidoState();
}

class _PuntoLatidoState extends State<_PuntoLatido> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _c.stop();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 22,
      height: 22,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => Stack(alignment: Alignment.center, children: [
          Container(
            width: 10 + 12 * _c.value,
            height: 10 + 12 * _c.value,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: widget.color.withValues(alpha: 0.45 * (1 - _c.value)),
            ),
          ),
          Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: widget.color)),
        ]),
      ),
    );
  }
}

/// Lista de pendientes ordenada por urgencia; cada fila lleva a resolverlo.
class _CentroAcciones extends StatelessWidget {
  const _CentroAcciones({required this.acciones});
  final List<AccionPendiente> acciones;

  static IconData _icono(String clave) => switch (clave) {
        'pedidos_nuevos' => Ic.inbox,
        'sin_repartidor' => Ic.twoWheeler,
        'pagos' => Ic.accountBalance,
        'por_cotizar' => Ic.requestQuote,
        'solicitudes' => Ic.howToReg,
        _ => Ic.hourglassTop,
      };

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Tarjeta(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Ic.bolt, color: c.atencion, size: 20),
          const SizedBox(width: 8),
          Text('Por atender ahora', style: context.textos.titleMedium),
        ]),
        const SizedBox(height: 6),
        for (final (i, a) in acciones.indexed) ...[
          if (i > 0) const Divider(height: 1),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.go(a.ruta),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                IconoBurbuja(_icono(a.clave), color: i == 0 ? c.peligro : c.atencion, tamano: 38),
                const SizedBox(width: 12),
                Container(
                  constraints: const BoxConstraints(minWidth: 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    color: (i == 0 ? c.peligro : c.atencion).withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('${a.cantidad}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w900, color: i == 0 ? c.peligro : c.atencion)),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(a.texto, style: context.textos.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
                Icon(Ic.chevronRight, color: c.neutro),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}

/// Accesos del administrador como mosaico de iconos (4 por fila en teléfono).
class _AccesosAdmin extends StatelessWidget {
  const _AccesosAdmin();

  static const _opciones = [
    (Ic.receiptLong, 'Pedidos', '/pedidos', 0xFF2362B0),
    (Ic.calendarMonth, 'Agenda', '/agenda', 0xFF7B5CD6),
    (Ic.group, 'Usuarios', '/usuarios', 0xFF0F9D8F),
    (Ic.deliveryDining, 'Repartidores', '/repartidores', 0xFFE07A1F),
    (Ic.star, 'Calificaciones', '/calificaciones', 0xFFE0A100),
    (Ic.localLaundryService, 'Servicios', '/servicios', 0xFF2D8CE0),
    (Ic.insights, 'Reportes', '/reportes', 0xFF1E7F46),
    (Ic.tune, 'Configuración', '/configuracion', 0xFF5B6B84),
  ];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, caja) {
      final columnas = caja.maxWidth >= 700 ? 8 : 4;
      final ancho = (caja.maxWidth - 10 * (columnas - 1)) / columnas;
      return Wrap(spacing: 10, runSpacing: 12, children: [
        for (final (icono, texto, ruta, color) in _opciones)
          SizedBox(
            width: ancho,
            child: Semantics(
              button: true,
              label: texto,
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => context.go(ruta),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(children: [
                    Container(
                      width: 54,
                      height: 54,
                      decoration: BoxDecoration(
                        color: Color(color).withValues(alpha: context.esOscuro ? 0.22 : 0.12),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(icono, color: context.esOscuro ? Color(color).withValues(alpha: 0.95) : Color(color)),
                    ),
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: Text(texto,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textos.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }
}

/// Pedidos a domicilio que esperan repartidor.
class _AvisoRutas extends StatelessWidget {
  const _AvisoRutas({required this.resumen});
  final ResumenDashboard resumen;

  @override
  Widget build(BuildContext context) {
    final sin = resumen.entero('sin_repartidor');
    if (sin == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tarjeta(
        onTap: () => context.go('/pedidos'),
        color: context.colores.atencionSuave,
        child: Row(children: [
          IconoBurbuja(Ic.twoWheeler, color: context.colores.atencion),
          const SizedBox(width: 12),
          Expanded(
            child: Text('$sin pedido(s) a domicilio sin repartidor asignado.',
                style: context.textos.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          ),
          const Icon(Ic.chevronRight),
        ]),
      ),
    );
  }
}

/// Transferencias informadas por clientes, pendientes de verificar en el banco.
class _PagosPorVerificar extends ConsumerWidget {
  const _PagosPorVerificar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(pagosPorVerificarProvider).maybeWhen(data: (l) => l, orElse: () => const <Pago>[]);
    if (lista.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TituloSeccion('Pagos por verificar (${lista.length})', icono: Ic.accountBalance),
      for (final p in lista.take(5))
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Tarjeta(
            onTap: () => context.push('/pedidos/${p.pedidoId}'),
            child: Row(children: [
              if (p.comprobanteRuta != null)
                FotoPrivada(p.comprobanteRuta!, alto: 48, ancho: 48, radio: 12)
              else
                IconoBurbuja(Ic.accountBalance, color: context.colores.atencion),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Pedido #${p.numeroPedido ?? '?'} · ${Formato.dinero(p.monto)}', style: context.textos.titleSmall),
                  if (p.comprobanteRuta != null)
                    Text('Con comprobante adjunto',
                        style: context.textos.bodySmall?.copyWith(color: context.colores.exito, fontWeight: FontWeight.w600)),
                  Text('${MetodoPago.nombreDe(p.metodo)}${p.referencia == null ? '' : ' · Ref. ${p.referencia}'}',
                      style: context.textos.bodySmall),
                  Text(Formato.relativo(p.fechaCreacion),
                      style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                ]),
              ),
              const Icon(Ic.chevronRight),
            ]),
          ),
        ),
    ]);
  }
}

/// Satisfacción de los últimos 30 días (calificaciones de clientes).
class _TarjetaSatisfaccion extends ConsumerWidget {
  const _TarjetaSatisfaccion();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(satisfaccion30Provider).maybeWhen(data: (s) => s, orElse: () => null);
    if (s == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Tarjeta(
        onTap: () => context.go('/reportes'),
        child: Row(children: [
          IconoBurbuja(Ic.star, color: context.colores.estrella),
          const SizedBox(width: 12),
          Expanded(
            child: s.total == 0
                ? const Text('Aún no hay calificaciones en los últimos 30 días.')
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Satisfacción: ${s.promedio?.toStringAsFixed(1) ?? '—'} / 5', style: context.textos.titleMedium),
                    Text(
                      '${s.total} calificación(es) · ${((s.porcentajeSatisfechos ?? 0) * 100).round()}% con 4 o 5 estrellas'
                      '${s.sinCalificar > 0 ? ' · ${s.sinCalificar} entregas sin calificar' : ''}',
                      style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                    ),
                  ]),
          ),
          const Icon(Ic.chevronRight),
        ]),
      ),
    );
  }
}
