import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/perfil.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Roles (administración). Los roles del sistema no se borran ni se
/// desactivan; un rol con usuarios asignados tampoco se puede borrar.
class RolesPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [RolesPantalla].
  const RolesPantalla({super.key});

  @override
  ConsumerState<RolesPantalla> createState() => _RolesPantallaState();
}

class _RolesPantallaState extends ConsumerState<RolesPantalla> {
  String _busqueda = '';
  NivelRol? _nivel;
  bool? _activo;

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(rolesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Roles')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _formulario(null),
        icon: const Icon(Ic.add),
        label: const Text('Nuevo rol'),
      ),
      body: Centrado(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: CampoBusqueda(pista: 'Buscar rol', alCambiar: (v) => setState(() => _busqueda = v)),
          ),
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              children: [
                for (final (etq, nivel) in [('Todos', null), ...NivelRol.values.map((n) => (n.etiqueta, n))])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(etq),
                      selected: _nivel == nivel,
                      onSelected: (_) => setState(() => _nivel = nivel),
                    ),
                  ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Solo activos'),
                  selected: _activo == true,
                  onSelected: (s) => setState(() => _activo = s ? true : null),
                ),
              ],
            ),
          ),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(rolesProvider),
              datos: (todos) {
                final b = _busqueda.trim().toLowerCase();
                final lista = todos
                    .where((r) => _nivel == null || r.nivel == _nivel)
                    .where((r) => _activo == null || r.activo == _activo)
                    .where((r) => b.isEmpty || r.nombre.toLowerCase().contains(b) || (r.descripcion ?? '').toLowerCase().contains(b))
                    .toList();
                if (lista.isEmpty) return const VistaVacia(icono: Ic.adminPanelSettings, titulo: 'Sin roles');
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _TarjetaRol(rol: lista[i], alEditar: () => _formulario(lista[i])),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _formulario(Rol? rol) async {
    final ok = await showDialog<bool>(context: context, builder: (_) => _FormularioRol(rol: rol));
    if (ok == true) ref.invalidate(rolesProvider);
  }
}

class _TarjetaRol extends ConsumerWidget {
  const _TarjetaRol({required this.rol, required this.alEditar});
  final Rol rol;
  final VoidCallback alEditar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = rol;
    return Tarjeta(
      onTap: alEditar,
      child: Row(children: [
        IconoBurbuja(Ic.adminPanelSettings, color: r.activo ? null : context.colores.neutro),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(r.nombre, style: context.textos.titleSmall)),
              const SizedBox(width: 8),
              if (r.esSistema)
                Pildora('Sistema', color: context.colores.info, fondo: context.colores.infoSuave),
            ]),
            if (r.descripcion != null) Text(r.descripcion!, style: context.textos.bodySmall),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              Pildora('Permisos de ${r.nivel.etiqueta.toLowerCase()}',
                  color: context.colores.neutro, fondo: context.colores.neutroSuave),
              Pildora('${r.cantidadUsuarios ?? 0} usuario(s)',
                  color: context.esquema.primary, fondo: context.esquema.primary.withValues(alpha: 0.1)),
              Pildora(r.activo ? 'Activo' : 'Inactivo',
                  color: r.activo ? context.colores.exito : context.colores.peligro,
                  fondo: r.activo ? context.colores.exitoSuave : context.colores.peligroSuave),
            ]),
          ]),
        ),
        if (r.sePuedeEliminar)
          IconButton(
            tooltip: 'Eliminar rol',
            icon: Icon(Ic.deleteOutline, color: context.colores.peligro),
            onPressed: () async {
              final ok = await confirmar(context,
                  titulo: 'Eliminar rol', mensaje: '¿Eliminar "${r.nombre}"?', aceptar: 'Eliminar', peligroso: true);
              if (!ok || !context.mounted) return;
              await ejecutarConAviso(context, () => ref.read(rolesRepoProvider).eliminar(r.id), exito: 'Rol eliminado');
              ref.invalidate(rolesProvider);
            },
          ),
      ]),
    );
  }
}

class _FormularioRol extends ConsumerStatefulWidget {
  const _FormularioRol({this.rol});
  final Rol? rol;

  @override
  ConsumerState<_FormularioRol> createState() => _FormularioRolState();
}

class _FormularioRolState extends ConsumerState<_FormularioRol> {
  final _form = GlobalKey<FormState>();
  late final _nombre = TextEditingController(text: widget.rol?.nombre ?? '');
  late final _descripcion = TextEditingController(text: widget.rol?.descripcion ?? '');
  late NivelRol _nivel = widget.rol?.nivel ?? NivelRol.empleado;
  late bool _activo = widget.rol?.activo ?? true;

  @override
  void dispose() {
    _nombre.dispose();
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    final repo = ref.read(rolesRepoProvider);
    final r = widget.rol;
    final ok = await ejecutarConAviso(
      context,
      () => r == null
          ? repo.crear(nombre: _nombre.text, descripcion: _descripcion.text, nivel: _nivel, activo: _activo)
          : repo.actualizar(id: r.id, nombre: _nombre.text, descripcion: _descripcion.text, activo: _activo),
      exito: r == null ? 'Rol creado' : 'Rol actualizado',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final sistema = widget.rol?.esSistema ?? false;
    return AlertDialog(
      title: Text(widget.rol == null ? 'Nuevo rol' : 'Editar rol'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextFormField(
                controller: _nombre,
                validator: (v) {
                  final t = (v ?? '').trim();
                  if (t.length < 3) return 'Mínimo 3 caracteres';
                  if (t.length > 40) return 'Máximo 40 caracteres';
                  return null;
                },
                decoration: const InputDecoration(labelText: 'Nombre'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descripcion,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Descripción'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<NivelRol>(
                initialValue: _nivel,
                decoration: const InputDecoration(
                  labelText: 'Permisos',
                  helperText: 'El nivel de permisos no se puede cambiar después de crear el rol.',
                  helperMaxLines: 2,
                ),
                items: [for (final n in NivelRol.values) DropdownMenuItem(value: n, child: Text('Como ${n.etiqueta.toLowerCase()}'))],
                onChanged: widget.rol == null ? (n) => setState(() => _nivel = n ?? _nivel) : null,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _activo,
                onChanged: sistema ? null : (v) => setState(() => _activo = v),
                title: const Text('Activo'),
                subtitle: sistema ? const Text('Los roles del sistema siempre están activos.') : null,
              ),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        BotonAccion(texto: 'Guardar', expandido: false, alPresionar: _guardar),
      ],
    );
  }
}
