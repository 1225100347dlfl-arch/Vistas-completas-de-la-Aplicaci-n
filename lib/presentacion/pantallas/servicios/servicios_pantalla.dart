import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../../core/tema/iconos.dart';

/// Catálogo de servicios (administración). Los servicios no se borran: se
/// desactivan, y así dejan de aparecer al crear pedidos nuevos.
class ServiciosPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [ServiciosPantalla].
  const ServiciosPantalla({super.key});

  @override
  ConsumerState<ServiciosPantalla> createState() => _ServiciosPantallaState();
}

class _ServiciosPantallaState extends ConsumerState<ServiciosPantalla> {
  String _busqueda = '';
  bool? _activos;

  @override
  Widget build(BuildContext context) {
    final valor = ref.watch(serviciosProvider(false));
    return Scaffold(
      appBar: AppBar(title: const Text('Servicios')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: null,
        onPressed: () => _abrirFormulario(null),
        icon: const Icon(Ic.add),
        label: const Text('Nuevo servicio'),
      ),
      body: Centrado(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: CampoBusqueda(pista: 'Buscar servicio', alCambiar: (v) => setState(() => _busqueda = v)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<bool?>(
              segments: const [
                ButtonSegment(value: null, label: Text('Todos')),
                ButtonSegment(value: true, label: Text('Activos')),
                ButtonSegment(value: false, label: Text('Inactivos')),
              ],
              selected: {_activos},
              onSelectionChanged: (s) => setState(() => _activos = s.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: VistaAsync(
              valor: valor,
              alReintentar: () => ref.invalidate(serviciosProvider(false)),
              datos: (todos) {
                final b = _busqueda.trim().toLowerCase();
                final lista = todos
                    .where((s) => _activos == null || s.activo == _activos)
                    .where((s) => b.isEmpty || s.nombre.toLowerCase().contains(b) || s.descripcion.toLowerCase().contains(b))
                    .toList();
                if (lista.isEmpty) {
                  return const VistaVacia(icono: Ic.localLaundryService, titulo: 'Sin servicios');
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: lista.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _TarjetaServicio(servicio: lista[i], alEditar: () => _abrirFormulario(lista[i])),
                );
              },
            ),
          ),
        ]),
      ),
    );
  }

  Future<void> _abrirFormulario(Servicio? s) async {
    final guardado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FormularioServicio(servicio: s),
    );
    if (guardado == true) ref.invalidate(serviciosProvider);
  }
}

class _TarjetaServicio extends ConsumerWidget {
  const _TarjetaServicio({required this.servicio, required this.alEditar});
  final Servicio servicio;
  final VoidCallback alEditar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = servicio;
    return Tarjeta(
      onTap: alEditar,
      child: Row(children: [
        IconoBurbuja(Ic.localLaundryService, color: s.activo ? null : context.colores.neutro),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(s.nombre, style: context.textos.titleSmall)),
              const SizedBox(width: 8),
              Pildora(
                s.activo ? 'Activo' : 'Inactivo',
                color: s.activo ? context.colores.exito : context.colores.neutro,
                fondo: s.activo ? context.colores.exitoSuave : context.colores.neutroSuave,
              ),
            ]),
            if (s.descripcion.isNotEmpty)
              Text(s.descripcion, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.textos.bodySmall),
            const SizedBox(height: 4),
            Text(
              'Unidad: ${s.unidad}'
              '${s.precioReferencia == null ? '' : ' · Referencia ${Formato.dinero(s.precioReferencia)}'}'
              '${s.tieneTiempoProduccion ? ' · ${s.horasBase} h + ${s.horasPorUnidad} h/${s.unidad}' : ' · sin tiempo de producción'}',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
            ),
          ]),
        ),
        Switch(
          value: s.activo,
          onChanged: (v) async {
            if (!v) {
              final ok = await confirmar(context,
                  titulo: 'Desactivar servicio',
                  mensaje: '"${s.nombre}" dejará de aparecer al crear pedidos nuevos. Los pedidos existentes no cambian.',
                  aceptar: 'Desactivar');
              if (!ok || !context.mounted) return;
            }
            await ejecutarConAviso(
              context,
              () => ref.read(serviciosRepoProvider).guardar(
                    Servicio(
                      id: s.id,
                      nombre: s.nombre,
                      descripcion: s.descripcion,
                      unidad: s.unidad,
                      precioReferencia: s.precioReferencia,
                      horasBase: s.horasBase,
                      horasPorUnidad: s.horasPorUnidad,
                      activo: v,
                    ),
                    id: s.id,
                  ),
              exito: v ? 'Servicio activado' : 'Servicio desactivado',
            );
            ref.invalidate(serviciosProvider);
          },
        ),
      ]),
    );
  }
}

class _FormularioServicio extends ConsumerStatefulWidget {
  const _FormularioServicio({this.servicio});
  final Servicio? servicio;

  @override
  ConsumerState<_FormularioServicio> createState() => _FormularioServicioState();
}

class _FormularioServicioState extends ConsumerState<_FormularioServicio> {
  final _form = GlobalKey<FormState>();
  late final _nombre = TextEditingController(text: widget.servicio?.nombre ?? '');
  late final _descripcion = TextEditingController(text: widget.servicio?.descripcion ?? '');
  late final _unidad = TextEditingController(text: widget.servicio?.unidad ?? 'kg');
  late final _precio = TextEditingController(text: widget.servicio?.precioReferencia?.toStringAsFixed(2) ?? '');
  late final _horasBase = TextEditingController(text: widget.servicio?.horasBase?.toString() ?? '');
  late final _horasUnidad = TextEditingController(text: widget.servicio?.horasPorUnidad?.toString() ?? '');
  late bool _activo = widget.servicio?.activo ?? true;

  static const _unidades = ['kg', 'pieza', 'par', 'carga', 'm²'];

  @override
  void dispose() {
    for (final c in [_nombre, _descripcion, _unidad, _precio, _horasBase, _horasUnidad]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    final s = Servicio(
      id: widget.servicio?.id ?? '',
      nombre: _nombre.text,
      descripcion: _descripcion.text,
      unidad: _unidad.text,
      precioReferencia: Validadores.aNumero(_precio.text),
      horasBase: Validadores.aNumero(_horasBase.text),
      horasPorUnidad: Validadores.aNumero(_horasUnidad.text),
      activo: _activo,
    );
    final ok = await ejecutarConAviso(
      context,
      () => ref.read(serviciosRepoProvider).guardar(s, id: widget.servicio?.id),
      exito: widget.servicio == null ? 'Servicio creado' : 'Servicio actualizado',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final numero = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.servicio == null ? 'Nuevo servicio' : 'Editar servicio', style: context.textos.titleLarge),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nombre,
              textCapitalization: TextCapitalization.sentences,
              validator: (v) => (v ?? '').trim().length < 3 ? 'Mínimo 3 caracteres' : null,
              decoration: const InputDecoration(labelText: 'Nombre'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _descripcion,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Descripción'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _unidad,
              validator: (v) => Validadores.requerido(v, 'La unidad'),
              decoration: const InputDecoration(labelText: 'Unidad de medida'),
            ),
            Wrap(spacing: 6, children: [
              for (final u in _unidades)
                ChoiceChip(label: Text(u), selected: _unidad.text == u, onSelected: (_) => setState(() => _unidad.text = u)),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: numero,
              validator: (v) => Validadores.precio(v, obligatorio: false),
              decoration: const InputDecoration(
                labelText: 'Precio de referencia (opcional)',
                prefixText: r'$ ',
                helperText: 'Solo orienta al personal al cotizar; no es el precio final.',
              ),
            ),
            const SizedBox(height: 12),
            Text('Tiempo de producción (para el estimador de entrega)', style: context.textos.titleSmall),
            const SizedBox(height: 6),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _horasBase,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numero,
                  validator: Validadores.numeroOpcional,
                  decoration: const InputDecoration(labelText: 'Horas base'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _horasUnidad,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: numero,
                  validator: Validadores.numeroOpcional,
                  decoration: const InputDecoration(labelText: 'Horas por unidad'),
                ),
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Si los dejas vacíos, la fecha estimada aparecerá como "pendiente de confirmación".',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _activo,
              onChanged: (v) => setState(() => _activo = v),
              title: const Text('Disponible para pedidos nuevos'),
            ),
            const SizedBox(height: 8),
            BotonAccion(texto: 'Guardar', alPresionar: _guardar),
          ]),
        ),
      ),
    );
  }
}
