import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/tema/tema.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../reparto/reparto_pantallas.dart';
import '../../../core/tema/iconos.dart';

/// Destino de la navegación inferior o lateral (ruta, ícono y etiqueta).
class Destino {
  /// Crea una instancia de [Destino].
  const Destino(this.ruta, this.etiqueta, this.icono, this.iconoActivo, {this.esNotificaciones = false});
  /// Ruta.
  final String ruta;
  /// Texto que se muestra al usuario.
  final String etiqueta;
  /// Ícono.
  final IconData icono;
  /// Ícono de activo.
  final IconData iconoActivo;
  /// Indica si es notificaciones.
  final bool esNotificaciones;
}

const _inicio = Destino('/inicio', 'Inicio', Ic.home, Ic.home);
const _dashboard = Destino('/inicio', 'Dashboard', Ic.dashboard, Ic.dashboard);
const _misPedidos = Destino('/pedidos', 'Mis pedidos', Ic.receiptLong, Ic.receiptLong);
const _pedidos = Destino('/pedidos', 'Pedidos', Ic.receiptLong, Ic.receiptLong);
const _nuevo = Destino('/pedidos/nuevo', 'Nuevo', Ic.addCircleOutline, Ic.addCircle);
const _notificaciones = Destino('/notificaciones', 'Avisos', Ic.notifications, Ic.notifications,
    esNotificaciones: true);
const _perfil = Destino('/perfil', 'Perfil', Ic.personOutline, Ic.person);
const _cotizaciones = Destino('/cotizaciones', 'Cotizaciones', Ic.requestQuote, Ic.requestQuote);
const _servicios = Destino('/servicios', 'Servicios', Ic.localLaundryService, Ic.localLaundryService);
const _usuarios = Destino('/usuarios', 'Usuarios', Ic.group, Ic.group);
const _roles = Destino('/roles', 'Roles', Ic.adminPanelSettings, Ic.adminPanelSettings);
const _reportes = Destino('/reportes', 'Reportes', Ic.insights, Ic.insights);
const _actividad = Destino('/actividad', 'Actividad', Ic.bolt, Ic.bolt);
const _configuracion = Destino('/configuracion', 'Configuración', Ic.tune, Ic.tune);
const _agenda = Destino('/agenda', 'Agenda', Ic.calendarMonth, Ic.calendarMonth);
const _mas = Destino('/mas', 'Más', Ic.apps, Ic.apps);
const _seguimiento = Destino('/seguimiento', 'Seguimiento', Ic.route, Ic.route);
const _servicioRuta = Destino('/inicio', 'Servicios', Ic.deliveryDining, Ic.deliveryDining);
const _repartidores =
    Destino('/repartidores', 'Repartidores', Ic.twoWheeler, Ic.twoWheeler);
const _calificaciones = Destino('/calificaciones', 'Calificaciones', Ic.starOutline, Ic.star);

/// Destinos de navegación según el rol (y según el tamaño de pantalla).
List<Destino> destinosPara(NivelRol nivel, {required bool amplia}) => switch (nivel) {
      // Cliente: Inicio, Nuevo pedido, Mis pedidos, Seguimiento del pedido
      // activo y Perfil (direcciones y avisos se abren desde Inicio/Perfil).
      NivelRol.cliente => amplia
          ? const [_inicio, _nuevo, _misPedidos, _seguimiento, _notificaciones, _perfil]
          : const [_inicio, _nuevo, _misPedidos, _seguimiento, _perfil],
      NivelRol.repartidor => const [_servicioRuta, _notificaciones, _perfil],
      NivelRol.empleado => amplia
          ? const [_dashboard, _pedidos, _agenda, _repartidores, _cotizaciones, _actividad, _notificaciones, _perfil]
          : const [_dashboard, _pedidos, _cotizaciones, _notificaciones, _perfil],
      NivelRol.administrador => amplia
          ? const [
              _dashboard, _pedidos, _agenda, _repartidores, _servicios, _usuarios, _roles, _cotizaciones,
              _notificaciones, _reportes, _calificaciones, _actividad, _configuracion, _perfil,
            ]
          : const [_dashboard, _pedidos, _cotizaciones, _notificaciones, _mas],
    };

/// Destinos que caben en la pestaña "Más" del administrador en el teléfono.
const destinosMas = [
  _agenda, _repartidores, _servicios, _usuarios, _roles, _reportes, _calificaciones, _actividad, _configuracion, _perfil,
];

/// Devuelve qué destino de la navegación corresponde a la ubicación actual.
int indiceSeleccionado(List<Destino> destinos, String ubicacion) {
  var mejor = -1;
  var largo = -1;
  for (var i = 0; i < destinos.length; i++) {
    final r = destinos[i].ruta;
    if ((ubicacion == r || ubicacion.startsWith('$r/')) && r.length > largo) {
      mejor = i;
      largo = r.length;
    }
  }
  if (mejor < 0) {
    final enMas = destinosMas.any((d) => ubicacion == d.ruta || ubicacion.startsWith('${d.ruta}/'));
    if (enMas) mejor = destinos.indexWhere((d) => d.ruta == '/mas');
  }
  return mejor < 0 ? 0 : mejor;
}

/// Estructura común con navegación inferior en teléfono y riel lateral en tableta.
class AppShell extends ConsumerWidget {
  /// Crea una instancia de [AppShell].
  const AppShell({super.key, required this.ubicacion, required this.child});
  /// Ubicación.
  final String ubicacion;
  /// Child.
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nivel = ref.watch(sesionProvider.select((s) => s.perfil?.nivel ?? NivelRol.cliente));
    final noLeidas = ref.watch(noLeidasProvider);
    final amplia = context.esPantallaAmplia;
    final destinos = destinosPara(nivel, amplia: amplia);
    final seleccionado = indiceSeleccionado(destinos, ubicacion);
    // El repartidor comparte ubicación mientras tenga pedidos en ruta,
    // aunque cambie de pantalla.
    final contenido = nivel == NivelRol.repartidor ? SincronizadorRuta(child: child) : child;

    Widget icono(Destino d, bool activo) {
      final i = Icon(activo ? d.iconoActivo : d.icono);
      if (!d.esNotificaciones || noLeidas == 0) return i;
      return Badge(label: Text(noLeidas > 99 ? '99+' : '$noLeidas'), child: i);
    }

    void ir(int i) {
      final ruta = destinos[i].ruta;
      if (ruta != ubicacion) context.go(ruta);
    }

    if (amplia) {
      final extendido = MediaQuery.sizeOf(context).width >= 1200;
      return Scaffold(
        body: Row(children: [
          LayoutBuilder(builder: (context, c) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: c.maxHeight),
                child: IntrinsicHeight(
                  child: NavigationRail(
                    extended: extendido,
                    selectedIndex: seleccionado,
                    onDestinationSelected: ir,
                    labelType: extendido ? NavigationRailLabelType.none : NavigationRailLabelType.all,
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(gradient: PaletaLava.degradado, borderRadius: BorderRadius.circular(12)),
                          child: const Icon(Ic.localLaundryService, color: Colors.white),
                        ),
                        if (extendido) ...[
                          const SizedBox(width: 10),
                          Text('LavaYa', style: context.textos.titleLarge),
                        ],
                      ]),
                    ),
                    destinations: [
                      for (var i = 0; i < destinos.length; i++)
                        NavigationRailDestination(
                          icon: icono(destinos[i], false),
                          selectedIcon: icono(destinos[i], true),
                          label: Text(destinos[i].etiqueta),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }),
          const VerticalDivider(width: 1),
          Expanded(child: contenido),
        ]),
      );
    }

    return Scaffold(
      body: contenido,
      bottomNavigationBar: BarraFlotante(
        destinos: destinos,
        seleccionado: seleccionado,
        alElegir: ir,
        noLeidas: noLeidas,
      ),
    );
  }
}

/// Barra de navegación flotante: tarjeta redondeada separada del borde, con
/// una píldora de color que se desliza al elemento elegido.
class BarraFlotante extends StatelessWidget {
  /// Crea una instancia de [BarraFlotante].
  const BarraFlotante({
    super.key,
    required this.destinos,
    required this.seleccionado,
    required this.alElegir,
    this.noLeidas = 0,
  });

  /// Destinos.
  final List<Destino> destinos;
  /// Seleccionado.
  final int seleccionado;
  /// Se llama al elegir.
  final ValueChanged<int> alElegir;
  /// No leidas.
  final int noLeidas;

  @override
  Widget build(BuildContext context) {
    final esquema = context.esquema;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            color: esquema.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: context.tema.dividerColor),
            boxShadow: [BoxShadow(color: context.colores.sombra, blurRadius: 24, offset: const Offset(0, 8))],
          ),
          child: LayoutBuilder(builder: (context, caja) {
            final ancho = caja.maxWidth / destinos.length;
            return Stack(children: [
              // Píldora que se desliza.
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                left: ancho * seleccionado + (ancho - 52) / 2,
                top: 8,
                child: Container(
                  width: 52,
                  height: 32,
                  decoration: BoxDecoration(gradient: PaletaLava.degradado, borderRadius: BorderRadius.circular(16)),
                ),
              ),
              Row(children: [
                for (var i = 0; i < destinos.length; i++)
                  Expanded(child: _ElementoBarra(
                    destino: destinos[i],
                    activo: i == seleccionado,
                    noLeidas: destinos[i].esNotificaciones ? noLeidas : 0,
                    alTocar: () {
                      HapticFeedback.selectionClick();
                      alElegir(i);
                    },
                  )),
              ]),
            ]);
          }),
        ),
      ),
    );
  }
}

class _ElementoBarra extends StatelessWidget {
  const _ElementoBarra({required this.destino, required this.activo, required this.noLeidas, required this.alTocar});
  final Destino destino;
  final bool activo;
  final int noLeidas;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final esquema = context.esquema;
    Widget icono = AnimatedScale(
      scale: activo ? 1.08 : 1,
      duration: const Duration(milliseconds: 200),
      child: Icon(activo ? destino.iconoActivo : destino.icono,
          size: 22, color: activo ? Colors.white : esquema.onSurfaceVariant),
    );
    if (noLeidas > 0) icono = Badge(label: Text(noLeidas > 99 ? '99+' : '$noLeidas'), child: icono);
    return Semantics(
      button: true,
      selected: activo,
      label: destino.etiqueta,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: alTocar,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox(height: 32, child: Center(child: icono)),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: (context.textos.labelSmall ?? const TextStyle()).copyWith(
                fontWeight: activo ? FontWeight.w800 : FontWeight.w600,
                color: activo ? esquema.primary : esquema.onSurfaceVariant,
              ),
              child: Text(destino.etiqueta, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Menú "Más" del administrador en teléfonos.
class MasPantalla extends ConsumerWidget {
  /// Crea una instancia de [MasPantalla].
  const MasPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nivel = ref.watch(sesionProvider.select((s) => s.perfil?.nivel ?? NivelRol.cliente));
    final opciones = destinosMas.where((d) => d.ruta == '/perfil' || _visible(nivel, d.ruta)).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Más opciones')),
      body: Centrado(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            LayoutBuilder(builder: (context, caja) {
              final columnas = caja.maxWidth >= 700 ? 4 : 2;
              final ancho = (caja.maxWidth - 12 * (columnas - 1)) / columnas;
              return Wrap(spacing: 12, runSpacing: 12, children: [
                for (final (i, d) in opciones.indexed)
                  SizedBox(
                    width: ancho,
                    child: AparecerEscalonado(
                      indice: i,
                      child: Tarjeta(
                        padding: const EdgeInsets.all(16),
                        onTap: () => context.go(d.ruta),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 46,
                            height: 46,
                            decoration: BoxDecoration(
                              gradient: PaletaLava.degradado,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(d.iconoActivo, color: Colors.white),
                          ),
                          const SizedBox(height: 14),
                          Text(d.etiqueta, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                        ]),
                      ),
                    ),
                  ),
              ]);
            }),
          ],
        ),
      ),
    );
  }

  bool _visible(NivelRol nivel, String ruta) => switch (ruta) {
        '/servicios' => nivel.puede(Permiso.gestionarServicios),
        '/usuarios' => nivel.puede(Permiso.gestionarUsuarios),
        '/roles' => nivel.puede(Permiso.gestionarRoles),
        '/reportes' => nivel.puede(Permiso.verReportes),
        '/configuracion' => nivel.puede(Permiso.configurarSistema),
        _ => true,
      };
}
