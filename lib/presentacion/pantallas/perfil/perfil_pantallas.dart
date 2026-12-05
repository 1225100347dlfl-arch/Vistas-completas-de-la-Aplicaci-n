import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_map/flutter_map.dart' show MapController;
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../../dominio/entidades/direccion.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../../servicios/servicio_push.dart';
import '../../componentes/cambiar_usuario.dart';
import '../../componentes/componentes.dart';
import '../../componentes/mapa.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../proveedores/ubicacion.dart';
import '../auth/auth_pantallas.dart' show mostrarTerminos;
import '../../../core/tema/iconos.dart';

final _permisoPushProvider = FutureProvider.autoDispose<EstadoPermisoPush>(
  (ref) => ref.watch(servicioPushProvider).estadoPermiso(),
);

/// Perfil de la persona usuaria: datos, tema, notificaciones, cambio de usuario y cierre de sesión.
class PerfilPantalla extends ConsumerWidget {
  /// Crea una instancia de [PerfilPantalla].
  const PerfilPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(perfilActualProvider);
    final modo = ref.watch(modoTemaProvider);
    final permiso = ref.watch(_permisoPushProvider);
    if (perfil == null) return const Scaffold(body: VistaCargando());

    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: Centrado(
        anchoMaximo: 720,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          AparecerEscalonado(
            indice: 0,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
              child: Container(
                decoration: const BoxDecoration(gradient: PaletaLava.degradado),
                child: Stack(children: [
                  Positioned(
                    right: -40,
                    top: -50,
                    child: Container(
                      width: 170,
                      height: 170,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 22, 12, 22),
                    child: Row(children: [
                      Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.8), width: 2),
                        ),
                        child: CircleAvatar(
                          radius: 32,
                          backgroundColor: Colors.white,
                          child: Text(perfil.iniciales,
                              style: const TextStyle(
                                  color: PaletaLava.primario, fontSize: 22, fontWeight: FontWeight.w900)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(perfil.nombreCompleto,
                              maxLines: 2,
                              style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                          const SizedBox(height: 2),
                          Text(perfil.correo, style: const TextStyle(color: Color(0xE6FFFFFF))),
                          Text(perfil.telefono ?? 'Sin teléfono', style: const TextStyle(color: Color(0xB3FFFFFF))),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
                            ),
                            child: Text(perfil.rol.nombre,
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                          ),
                        ]),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Editar datos',
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => const _EditarPerfil(),
                        ),
                        icon: const Icon(Ic.edit),
                      ),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (perfil.nivel == NivelRol.cliente) ...[
            AparecerEscalonado(
              indice: 1,
              child: Tarjeta(
                padding: const EdgeInsets.all(6),
                child: Column(children: [
                  FilaMenu(
                    icono: Ic.locationOn,
                    color: const Color(0xFFD9534F),
                    titulo: 'Mis direcciones',
                    subtitulo: 'Dónde recogemos y entregamos tu ropa',
                    alTocar: () => context.push('/perfil/direcciones'),
                  ),
                  FilaMenu(
                    icono: Ic.bascula,
                    color: const Color(0xFF0F9D8F),
                    titulo: 'Calculadora de carga',
                    subtitulo: 'Cuántos kilos son y cuánto costaría',
                    alTocar: () => context.push('/calculadora'),
                  ),
                  FilaMenu(
                    icono: Ic.localLaundryService,
                    titulo: 'Servicios y precios',
                    subtitulo: 'Lo que ofrecemos y cuánto cuesta',
                    alTocar: () => context.push('/catalogo'),
                  ),
                  FilaMenu(
                    icono: Ic.notifications,
                    color: const Color(0xFFE0A100),
                    titulo: 'Mis avisos',
                    subtitulo: 'Todo lo que ha pasado con tus pedidos',
                    alTocar: () => context.push('/notificaciones'),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 14),
          ],
          AparecerEscalonado(
            indice: 2,
            child: SeccionTarjeta(
              icono: Ic.brightnessAuto,
              color: const Color(0xFF7B5CD6),
              titulo: 'Apariencia',
              subtitulo: 'Elige cómo quieres ver LavaYa.',
              child: Row(children: [
                for (final (m, texto) in const [
                  (ThemeMode.light, 'Claro'),
                  (ThemeMode.dark, 'Oscuro'),
                  (ThemeMode.system, 'Automático'),
                ]) ...[
                  Expanded(
                    child: _VistaTema(
                      modo: m,
                      texto: texto,
                      elegido: modo == m,
                      alTocar: () {
                        HapticFeedback.selectionClick();
                        ref.read(modoTemaProvider.notifier).cambiar(m);
                      },
                    ),
                  ),
                  if (m != ThemeMode.system) const SizedBox(width: 10),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 14),
          AparecerEscalonado(
            indice: 3,
            child: SeccionTarjeta(
              icono: Ic.notificationsActive,
              color: const Color(0xFFE07A1F),
              titulo: 'Notificaciones en el teléfono',
              child: permiso.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => const Text('No se pudo consultar el permiso.'),
                data: (p) {
                  final activas = p == EstadoPermisoPush.concedido;
                  final c = activas ? context.colores.exito : context.colores.atencion;
                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Pildora(activas ? 'Activadas' : 'Desactivadas',
                          color: c, fondo: c.withValues(alpha: 0.14), icono: activas ? Ic.checkCircle : Ic.notificationsNone),
                    ]),
                    const SizedBox(height: 8),
                    Text(switch (p) {
                      EstadoPermisoPush.concedido => 'Te avisamos al instante cuando tu pedido cambie.',
                      EstadoPermisoPush.denegado =>
                        'Actívalas en Ajustes del teléfono > Apps > LavaYa > Notificaciones.',
                      EstadoPermisoPush.sinDecidir => 'Actívalas para saber al momento cuándo vamos por tu ropa.',
                      EstadoPermisoPush.noDisponible =>
                        'No disponibles en esta instalación. Los avisos dentro de la app siguen funcionando.',
                    }, style: context.textos.bodyMedium),
                    if (p == EstadoPermisoPush.sinDecidir || p == EstadoPermisoPush.denegado) ...[
                      const SizedBox(height: 12),
                      BotonAccion(
                        texto: 'Permitir notificaciones',
                        icono: Ic.notificationsActive,
                        estilo: EstiloBoton.tonal,
                        alPresionar: () async {
                          await ref.read(servicioPushProvider).vincularUsuario();
                          ref.invalidate(_permisoPushProvider);
                        },
                      ),
                    ],
                  ]);
                },
              ),
            ),
          ),
          const SizedBox(height: 14),
          AparecerEscalonado(
            indice: 4,
            child: Tarjeta(
              padding: const EdgeInsets.all(6),
              child: Column(children: [
                if (ref.watch(sesionProvider).cambioDeCuentaDisponible)
                  FilaMenu(
                    key: const Key('perfil_cambiar_usuario'),
                    icono: Ic.group,
                    color: const Color(0xFF7C4DDB),
                    titulo: 'Cambiar de usuario',
                    subtitulo: 'Entra como cliente, repartidor o administrador',
                    alTocar: () => mostrarCambiarUsuario(context),
                  ),
                if (perfil.puede(Permiso.verActividad))
                  FilaMenu(
                    icono: Ic.bolt,
                    color: const Color(0xFFE0A100),
                    titulo: 'Centro de actividad',
                    subtitulo: 'Todo lo que pasa en LavaYa',
                    alTocar: () => context.go('/actividad'),
                  ),
                FilaMenu(
                  icono: Ic.lockReset,
                  color: const Color(0xFF5B6B84),
                  titulo: 'Cambiar contraseña',
                  subtitulo: 'Te enviaremos un enlace a tu correo',
                  alTocar: () => ejecutarConAviso(
                    context,
                    () => ref.read(authRepoProvider).recuperarContrasena(perfil.correo),
                    exito: 'Revisa tu correo para crear una nueva contraseña',
                  ),
                ),
                FilaMenu(
                  icono: Ic.description,
                  color: const Color(0xFF5B6B84),
                  titulo: 'Términos y aviso de privacidad',
                  alTocar: () => mostrarTerminos(context),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 16),
          BotonAccion(
            texto: 'Cerrar sesión',
            icono: Ic.logout,
            estilo: EstiloBoton.contorno,
            color: context.colores.peligro,
            alPresionar: () async {
              final ok = await confirmar(context, titulo: 'Cerrar sesión', mensaje: '¿Quieres salir de tu cuenta?', aceptar: 'Salir');
              if (ok) await ref.read(sesionProvider).cerrarSesion();
            },
          ),
        ]),
      ),
    );
  }
}

/// Miniatura de cómo se ve la app en cada modo (claro, oscuro o automático).
class _VistaTema extends StatelessWidget {
  const _VistaTema({required this.modo, required this.texto, required this.elegido, required this.alTocar});
  final ThemeMode modo;
  final String texto;
  final bool elegido;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    Widget pantalla(bool oscura) {
      final fondo = oscura ? const Color(0xFF0B1017) : const Color(0xFFF3F6FB);
      final tarjeta = oscura ? const Color(0xFF1C2532) : Colors.white;
      return Container(
        color: fondo,
        padding: const EdgeInsets.all(6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(height: 16, decoration: BoxDecoration(gradient: PaletaLava.degradado, borderRadius: BorderRadius.circular(5))),
          const SizedBox(height: 5),
          for (var i = 0; i < 2; i++) ...[
            Container(height: 12, decoration: BoxDecoration(color: tarjeta, borderRadius: BorderRadius.circular(4))),
            const SizedBox(height: 4),
          ],
        ]),
      );
    }

    return Semantics(
      button: true,
      selected: elegido,
      label: 'Modo $texto',
      child: GestureDetector(
        onTap: alTocar,
        child: Column(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            height: 78,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: elegido ? context.esquema.primary : context.tema.dividerColor, width: elegido ? 2.5 : 1),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: modo == ThemeMode.system
                  ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Expanded(child: pantalla(false)),
                      Expanded(child: pantalla(true)),
                    ])
                  : pantalla(modo == ThemeMode.dark),
            ),
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (elegido) ...[Icon(Ic.checkCircle, size: 16, color: context.esquema.primary), const SizedBox(width: 4)],
              Text(texto,
                  style: context.textos.labelLarge?.copyWith(
                    fontWeight: elegido ? FontWeight.w800 : FontWeight.w600,
                    color: elegido ? context.esquema.primary : null,
                  )),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _EditarPerfil extends ConsumerStatefulWidget {
  const _EditarPerfil();

  @override
  ConsumerState<_EditarPerfil> createState() => _EditarPerfilState();
}

class _EditarPerfilState extends ConsumerState<_EditarPerfil> {
  final _form = GlobalKey<FormState>();
  late final _p = ref.read(perfilActualProvider)!;
  late final _nombre = TextEditingController(text: _p.nombre);
  late final _apellidos = TextEditingController(text: _p.apellidos);
  late final _telefono = TextEditingController(text: _p.telefono ?? '');

  @override
  void dispose() {
    _nombre.dispose();
    _apellidos.dispose();
    _telefono.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Mis datos', style: context.textos.titleLarge),
            const SizedBox(height: 4),
            Text('El correo y el rol solo los cambia la administración.',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            const SizedBox(height: 16),
            TextFormField(controller: _nombre, validator: Validadores.nombre, decoration: const InputDecoration(labelText: 'Nombre')),
            const SizedBox(height: 12),
            TextFormField(
                controller: _apellidos, validator: Validadores.apellidos, decoration: const InputDecoration(labelText: 'Apellidos')),
            const SizedBox(height: 12),
            TextFormField(
              controller: _telefono,
              keyboardType: TextInputType.phone,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
              validator: (v) => Validadores.telefono(v, obligatorio: false),
              decoration: const InputDecoration(labelText: 'Teléfono'),
            ),
            const SizedBox(height: 16),
            BotonAccion(
              texto: 'Guardar',
              alPresionar: () async {
                if (!_form.currentState!.validate()) return;
                final ok = await ejecutarConAviso(
                  context,
                  () => ref
                      .read(perfilesRepoProvider)
                      .actualizarMiPerfil(nombre: _nombre.text, apellidos: _apellidos.text, telefono: _telefono.text),
                  exito: 'Datos actualizados',
                );
                if (ok && context.mounted) {
                  await ref.read(sesionProvider).recargarPerfil();
                  if (context.mounted) Navigator.pop(context);
                }
              },
            ),
          ]),
        ),
      ),
    );
  }
}

// =====================================================================
// DIRECCIONES
// =====================================================================
/// Direcciones guardadas del cliente.
class DireccionesPantalla extends ConsumerWidget {
  /// Crea una instancia de [DireccionesPantalla].
  const DireccionesPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(direccionesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Mis direcciones')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () async {
          final d = await mostrarFormularioDireccion(context, ref);
          if (d != null) ref.invalidate(direccionesProvider);
        },
        icon: const Icon(Ic.addLocationAlt),
        label: const Text('Agregar'),
      ),
      body: Centrado(
        anchoMaximo: 720,
        child: VistaAsync(
          valor: valor,
          alReintentar: () => ref.invalidate(direccionesProvider),
          datos: (lista) => lista.isEmpty
              ? const VistaVacia(
                  icono: Ic.locationOff,
                  titulo: 'Sin direcciones',
                  mensaje: 'Agrega una dirección para que recojamos y entreguemos tu ropa a domicilio.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) {
                    final d = lista[i];
                    return Tarjeta(
                      onTap: () async {
                        final r = await mostrarFormularioDireccion(context, ref, actual: d);
                        if (r != null) ref.invalidate(direccionesProvider);
                      },
                      child: Row(children: [
                        const IconoBurbuja(Ic.locationOn),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Text(d.alias, style: context.textos.titleSmall),
                              const SizedBox(width: 8),
                              if (d.predeterminada)
                                Pildora('Predeterminada', color: context.colores.exito, fondo: context.colores.exitoSuave),
                            ]),
                            Text(d.lineaCorta),
                            Text('${d.ciudad}, ${d.estado} ${d.codigoPostal}',
                                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                            const SizedBox(height: 4),
                            Row(children: [
                              Icon(d.tieneUbicacion ? Ic.whereToVote : Ic.wrongLocation,
                                  size: 15, color: d.tieneUbicacion ? context.colores.exito : context.colores.atencion),
                              const SizedBox(width: 4),
                              Text(d.tieneUbicacion ? 'Ubicada en el mapa' : 'Sin ubicación en el mapa',
                                  style: context.textos.bodySmall),
                            ]),
                            if (d.referencias != null)
                              Text(d.referencias!, style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                          ]),
                        ),
                        IconButton(
                          tooltip: 'Eliminar',
                          icon: Icon(Ic.deleteOutline, color: context.colores.peligro),
                          onPressed: () async {
                            final ok = await confirmar(context,
                                titulo: 'Eliminar dirección',
                                mensaje: 'Los pedidos anteriores conservarán la dirección con la que se enviaron.',
                                aceptar: 'Eliminar',
                                peligroso: true);
                            if (!ok || !context.mounted) return;
                            await ejecutarConAviso(context, () => ref.read(direccionesRepoProvider).desactivar(d.id),
                                exito: 'Dirección eliminada');
                            ref.invalidate(direccionesProvider);
                          },
                        ),
                      ]),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

/// Formulario de dirección; devuelve la dirección guardada o null.
Future<Direccion?> mostrarFormularioDireccion(BuildContext context, WidgetRef ref, {Direccion? actual}) {
  return showModalBottomSheet<Direccion>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _FormularioDireccion(actual: actual),
  );
}

class _FormularioDireccion extends ConsumerStatefulWidget {
  const _FormularioDireccion({this.actual});
  final Direccion? actual;

  @override
  ConsumerState<_FormularioDireccion> createState() => _FormularioDireccionState();
}

class _FormularioDireccionState extends ConsumerState<_FormularioDireccion> {
  final _form = GlobalKey<FormState>();
  late final _alias = TextEditingController(text: widget.actual?.alias ?? 'Casa');
  late final _direccion = TextEditingController(text: widget.actual?.direccion ?? '');
  late final _colonia = TextEditingController(text: widget.actual?.colonia ?? '');
  late final _ciudad = TextEditingController(text: widget.actual?.ciudad ?? 'Dolores Hidalgo');
  late final _estado = TextEditingController(text: widget.actual?.estado ?? 'Guanajuato');
  late final _cp = TextEditingController(text: widget.actual?.codigoPostal ?? '');
  late final _referencias = TextEditingController(text: widget.actual?.referencias ?? '');
  late bool _predeterminada = widget.actual?.predeterminada ?? false;
  late LatLng? _punto = widget.actual?.tieneUbicacion == true
      ? LatLng(widget.actual!.latitud!, widget.actual!.longitud!)
      : null;
  final _mapa = MapController();
  bool _buscandoUbicacion = false;

  @override
  void dispose() {
    for (final c in [_alias, _direccion, _colonia, _ciudad, _estado, _cp, _referencias]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _usarMiUbicacion() async {
    setState(() => _buscandoUbicacion = true);
    try {
      final p = await ref.read(fuenteUbicacionProvider).actual();
      if (!mounted) return;
      setState(() => _punto = LatLng(p.latitud, p.longitud));
      _mapa.move(_punto!, 17);
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _buscandoUbicacion = false);
    }
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    try {
      final d = await ref.read(direccionesRepoProvider).guardar(
            Direccion(
              id: widget.actual?.id ?? '',
              alias: _alias.text,
              direccion: _direccion.text,
              colonia: _colonia.text,
              ciudad: _ciudad.text,
              estado: _estado.text,
              codigoPostal: _cp.text,
              referencias: _referencias.text,
              predeterminada: _predeterminada,
              latitud: _punto?.latitude,
              longitud: _punto?.longitude,
            ),
            id: widget.actual?.id,
          );
      if (mounted) {
        mostrarExito(context, 'Dirección guardada');
        Navigator.pop(context, d);
      }
    } catch (e) {
      if (mounted) mostrarError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.actual == null ? 'Nueva dirección' : 'Editar dirección', style: context.textos.titleLarge),
            const SizedBox(height: 16),
            TextFormField(
              controller: _alias,
              validator: (v) => Validadores.requerido(v, 'El alias'),
              maxLength: 40,
              decoration: const InputDecoration(labelText: 'Alias (Casa, Trabajo…)', counterText: ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _direccion,
              validator: (v) => (v ?? '').trim().length < 5 ? 'Escribe la calle y el número' : null,
              maxLength: 200,
              decoration: const InputDecoration(labelText: 'Calle y número', counterText: ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _colonia,
              validator: (v) => Validadores.requerido(v, 'La colonia'),
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Colonia', counterText: ''),
            ),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _ciudad,
                  validator: (v) => Validadores.requerido(v, 'La ciudad'),
                  decoration: const InputDecoration(labelText: 'Ciudad'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _estado,
                  validator: (v) => Validadores.requerido(v, 'El estado'),
                  decoration: const InputDecoration(labelText: 'Estado'),
                ),
              ),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _cp,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
              validator: Validadores.codigoPostal,
              decoration: const InputDecoration(labelText: 'Código postal'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _referencias,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Referencias (opcional)', hintText: 'Portón negro, entre calles…'),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(child: Text('Ubicación en el mapa', style: context.textos.titleMedium)),
              if (_punto != null)
                TextButton(onPressed: () => setState(() => _punto = null), child: const Text('Quitar')),
            ]),
            Text(
              _punto == null
                  ? 'Toca el mapa donde está tu domicilio o usa tu ubicación actual. Así el repartidor llega sin perderse.'
                  : 'Ubicación marcada. Toca otro punto para corregirla.',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
            ),
            const SizedBox(height: 8),
            MapaLava(
              controlador: _mapa,
              alto: 220,
              zoom: 17,
              marcadores: [if (_punto != null) MarcadorMapa(_punto!, TipoMarcador.seleccion, etiqueta: 'Domicilio')],
              alTocar: (p) => setState(() => _punto = p),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _buscandoUbicacion ? null : _usarMiUbicacion,
              icon: _buscandoUbicacion
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Ic.myLocation),
              label: const Text('Usar mi ubicación actual'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _predeterminada,
              onChanged: (v) => setState(() => _predeterminada = v),
              title: const Text('Usar como predeterminada'),
            ),
            const SizedBox(height: 8),
            BotonAccion(texto: 'Guardar dirección', alPresionar: _guardar),
          ]),
        ),
      ),
    );
  }
}
