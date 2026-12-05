import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

/// Usuarios (administración): búsqueda y filtros por rol y estado.
class UsuariosPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [UsuariosPantalla].
  const UsuariosPantalla({super.key});

  @override
  ConsumerState<UsuariosPantalla> createState() => _UsuariosPantallaState();
}

class _UsuariosPantallaState extends ConsumerState<UsuariosPantalla> {
  String _busqueda = '';
  int? _rolId;
  bool? _activos;

  @override
  Widget build(BuildContext context) {
    final FiltroUsuarios filtro = (busqueda: _busqueda, rolId: _rolId, activos: _activos);
    final valor = ref.watch(usuariosProvider(filtro));
    final roles = ref.watch(rolesProvider).maybeWhen(data: (r) => r, orElse: () => const <Rol>[]);

    return Scaffold(
      appBar: AppBar(title: const Text('Usuarios')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => context.push('/usuarios/nuevo'),
        icon: const Icon(Ic.personAddAlt1),
        label: const Text('Nuevo usuario'),
      ),
      body: Centrado(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: CampoBusqueda(
              pista: 'Buscar por nombre, correo o teléfono',
              alCambiar: (v) => setState(() => _busqueda = v),
            ),
          ),
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                      label: const Text('Todos los roles'),
                      selected: _rolId == null,
                      onSelected: (_) => setState(() => _rolId = null)),
                ),
                for (final r in roles)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                        label: Text(r.nombre), selected: _rolId == r.id, onSelected: (_) => setState(() => _rolId = r.id)),
                  ),
                const SizedBox(width: 8),
                ChoiceChip(
                    label: const Text('Activos'),
                    selected: _activos == true,
                    onSelected: (s) => setState(() => _activos = s ? true : null)),
                const SizedBox(width: 8),
                ChoiceChip(
                    label: const Text('Inactivos'),
                    selected: _activos == false,
                    onSelected: (s) => setState(() => _activos = s ? false : null)),
              ],
            ),
          ),
          const SolicitudesRol(),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(usuariosProvider(filtro)),
              datos: (lista) => lista.isEmpty
                  ? const VistaVacia(icono: Ic.groupOff, titulo: 'Ningún usuario coincide')
                  : RefreshIndicator(
                      onRefresh: () async => ref.invalidate(usuariosProvider(filtro)),
                      child: ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        itemCount: lista.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final u = lista[i];
                          return Tarjeta(
                            onTap: () => context.push('/usuarios/${u.id}'),
                            child: Row(children: [
                              Avatar(u.iniciales),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(u.nombreCompleto, style: context.textos.titleSmall),
                                  Text(u.correo, style: context.textos.bodySmall),
                                  Text(
                                    '${u.telefono ?? 'Sin teléfono'} · Registro ${Formato.fechaCorta(u.fechaRegistro)}',
                                    style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                                  ),
                                ]),
                              ),
                              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Pildora(u.rol.nombre, color: context.esquema.primary,
                                    fondo: context.esquema.primary.withValues(alpha: 0.1)),
                                const SizedBox(height: 6),
                                Pildora(
                                  u.activo ? 'Activo' : 'Inactivo',
                                  color: u.activo ? context.colores.exito : context.colores.peligro,
                                  fondo: u.activo ? context.colores.exitoSuave : context.colores.peligroSuave,
                                ),
                              ]),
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

/// Alta y edición de usuarios. El alta usa la Edge Function admin-usuarios
/// (requiere service_role en el servidor); la edición, la RPC
/// admin_actualizar_usuario. Nadie puede cambiar su propio rol o estado.
class FormularioUsuarioPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [FormularioUsuarioPantalla].
  const FormularioUsuarioPantalla({super.key, this.usuarioId, this.nivelInicial});
  /// Identificador de usuario.
  final String? usuarioId;

  /// Para altas desde "Repartidores": preselecciona un rol de ese nivel.
  final NivelRol? nivelInicial;

  @override
  ConsumerState<FormularioUsuarioPantalla> createState() => _FormularioUsuarioPantallaState();
}

class _FormularioUsuarioPantallaState extends ConsumerState<FormularioUsuarioPantalla> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _apellidos = TextEditingController();
  final _correo = TextEditingController();
  final _telefono = TextEditingController();
  final _contrasena = TextEditingController();
  int? _rolId;
  bool _activo = true;
  Perfil? _original;
  bool _cargado = false;

  bool get _esNuevo => widget.usuarioId == null;

  @override
  void initState() {
    super.initState();
    if (_esNuevo) {
      _cargado = true;
      final nivel = widget.nivelInicial;
      if (nivel != null) {
        ref.read(rolesRepoProvider).listar(conConteo: false).then((roles) {
          final rol = roles.where((r) => r.nivel == nivel && r.activo).firstOrNull;
          if (mounted && rol != null && _rolId == null) setState(() => _rolId = rol.id);
        }).catchError((Object _) {});
      }
    } else {
      ref.read(perfilesRepoProvider).obtener(widget.usuarioId!).then((u) {
        if (!mounted) return;
        setState(() {
          _original = u;
          _nombre.text = u.nombre;
          _apellidos.text = u.apellidos;
          _correo.text = u.correo;
          _telefono.text = u.telefono ?? '';
          _rolId = u.rol.id;
          _activo = u.activo;
          _cargado = true;
        });
      }).catchError((Object e) {
        if (mounted) {
          mostrarError(context, e);
          context.pop();
        }
      });
    }
  }

  @override
  void dispose() {
    for (final c in [_nombre, _apellidos, _correo, _telefono, _contrasena]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(perfilesRepoProvider);
    final ok = await ejecutarConAviso(context, () async {
      if (_esNuevo) {
        await repo.adminCrear(
          correo: _correo.text.trim(),
          contrasenaTemporal: _contrasena.text,
          nombre: _nombre.text.trim(),
          apellidos: _apellidos.text.trim(),
          telefono: _telefono.text.trim().isEmpty ? null : _telefono.text.trim(),
          rolId: _rolId!,
        );
      } else {
        final o = _original!;
        if (_correo.text.trim().toLowerCase() != o.correo.toLowerCase()) {
          await repo.adminCambiarCorreo(id: o.id, correo: _correo.text.trim());
        }
        await repo.adminActualizar(
          id: o.id,
          nombre: _nombre.text,
          apellidos: _apellidos.text,
          telefono: _telefono.text,
          rolId: _rolId!,
          activo: _activo,
        );
      }
    }, exito: _esNuevo ? 'Usuario creado' : 'Usuario actualizado');
    if (ok && mounted) {
      ref.invalidate(usuariosProvider);
      ref.invalidate(rolesProvider);
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final yo = ref.watch(perfilActualProvider);
    final esYoMismo = yo != null && yo.id == widget.usuarioId;
    final roles = ref.watch(rolesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(_esNuevo ? 'Nuevo usuario' : 'Editar usuario')),
      body: !_cargado
          ? const VistaCargando()
          : Centrado(
              anchoMaximo: 640,
              child: Form(
                key: _form,
                child: ListView(padding: const EdgeInsets.all(16), children: [
                  Tarjeta(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      TextFormField(
                        controller: _nombre,
                        textCapitalization: TextCapitalization.words,
                        validator: Validadores.nombre,
                        decoration: const InputDecoration(labelText: 'Nombre'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _apellidos,
                        textCapitalization: TextCapitalization.words,
                        validator: Validadores.apellidos,
                        decoration: const InputDecoration(labelText: 'Apellidos'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _correo,
                        keyboardType: TextInputType.emailAddress,
                        validator: Validadores.correo,
                        decoration: const InputDecoration(labelText: 'Correo'),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _telefono,
                        keyboardType: TextInputType.phone,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
                        validator: (v) => Validadores.telefono(v, obligatorio: false),
                        decoration: const InputDecoration(labelText: 'Teléfono (opcional)'),
                      ),
                      if (_esNuevo) ...[
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _contrasena,
                          validator: Validadores.contrasena,
                          decoration: const InputDecoration(
                            labelText: 'Contraseña temporal',
                            helperText: 'Compártela de forma segura; la persona podrá cambiarla con "¿Olvidaste tu contraseña?".',
                            helperMaxLines: 2,
                          ),
                        ),
                      ],
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Tarjeta(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (esYoMismo)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text('No puedes cambiar tu propio rol ni desactivar tu cuenta.',
                              style: TextStyle(color: context.colores.atencion, fontWeight: FontWeight.w600)),
                        ),
                      roles.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (e, _) => VistaError(error: e),
                        data: (lista) {
                          final activos = lista.where((r) => r.activo || r.id == _rolId).toList();
                          return DropdownButtonFormField<int>(
                            initialValue: _rolId,
                            decoration: const InputDecoration(labelText: 'Rol'),
                            items: [
                              for (final r in activos)
                                DropdownMenuItem(value: r.id, child: Text('${r.nombre} · ${r.nivel.etiqueta}')),
                            ],
                            onChanged: esYoMismo ? null : (v) => setState(() => _rolId = v),
                            validator: (v) => v == null ? 'Elige un rol' : null,
                          );
                        },
                      ),
                      if (!_esNuevo)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _activo,
                          onChanged: esYoMismo ? null : (v) => setState(() => _activo = v),
                          title: const Text('Cuenta activa'),
                          subtitle: const Text('Una cuenta inactiva no puede consultar ni modificar información.'),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 16),
                  BotonAccion(texto: _esNuevo ? 'Crear usuario' : 'Guardar cambios', alPresionar: _guardar),
                ]),
              ),
            ),
    );
  }
}


/// Personas que al registrarse pidieron ser repartidor o administrador.
class SolicitudesRol extends ConsumerWidget {
  /// Crea una instancia de [SolicitudesRol].
  const SolicitudesRol({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(solicitudesRolProvider).maybeWhen(data: (l) => l, orElse: () => const <SolicitudRol>[]);
    if (lista.isEmpty) return const SizedBox.shrink();
    Future<void> resolver(SolicitudRol s, bool aprobar) async {
      final ok = await confirmar(
        context,
        titulo: aprobar ? 'Aprobar solicitud' : 'Rechazar solicitud',
        mensaje: aprobar
            ? '${s.nombre} tendrá acceso como ${s.rolSolicitado.etiqueta.toLowerCase()}.'
            : '${s.nombre} seguirá como cliente.',
        aceptar: aprobar ? 'Aprobar' : 'Rechazar',
        peligroso: !aprobar,
      );
      if (!ok || !context.mounted) return;
      await ejecutarConAviso(context, () => ref.read(perfilesRepoProvider).resolverSolicitud(s.usuarioId, aprobar: aprobar),
          exito: aprobar ? 'Solicitud aprobada. Le avisamos.' : 'Solicitud rechazada.');
      ref.invalidate(solicitudesRolProvider);
      ref.invalidate(usuariosProvider);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Tarjeta(
        color: context.colores.atencionSuave,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Ic.howToReg, color: context.colores.atencion),
            const SizedBox(width: 8),
            Text('Solicitudes pendientes (${lista.length})', style: context.textos.titleSmall),
          ]),
          for (final s in lista)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.nombre.isEmpty ? s.correo : s.nombre, style: context.textos.bodyLarge?.copyWith(fontWeight: FontWeight.w700)),
                    Text('Quiere ser ${s.rolSolicitado.etiqueta.toLowerCase()} · ${s.correo}', style: context.textos.bodySmall),
                  ]),
                ),
                IconButton(
                  tooltip: 'Rechazar',
                  onPressed: () => resolver(s, false),
                  icon: Icon(Ic.close, color: context.colores.peligro),
                ),
                IconButton.filled(
                  tooltip: 'Aprobar',
                  onPressed: () => resolver(s, true),
                  icon: const Icon(Ic.check),
                ),
              ]),
            ),
        ]),
      ),
    );
  }
}
