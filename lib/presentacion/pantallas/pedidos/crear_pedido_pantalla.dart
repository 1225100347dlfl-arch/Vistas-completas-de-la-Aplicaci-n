import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/tema.dart';
import '../../../core/validadores.dart';
import '../../../dominio/entidades/direccion.dart';
import '../../../dominio/entidades/pago.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/entidades/varios.dart';
import '../../../dominio/reglas/borrador_pedido.dart';
import '../../componentes/componentes.dart';
import '../../componentes/seguimiento_pedido.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../perfil/perfil_pantallas.dart';
import 'asistente_controlador.dart';
import '../../../core/tema/iconos.dart';

/// Asistente de creación de pedidos en 4 pasos con validaciones contextuales.
class CrearPedidoPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [CrearPedidoPantalla].
  const CrearPedidoPantalla({super.key, this.borradorId});

  /// Para continuar un borrador (o el creado al "repetir pedido").
  final String? borradorId;

  @override
  ConsumerState<CrearPedidoPantalla> createState() => _CrearPedidoPantallaState();
}

class _CrearPedidoPantallaState extends ConsumerState<CrearPedidoPantalla> {
  late final AsistentePedidoControlador _c;
  final _comentarios = TextEditingController();
  final _notasRepartidor = TextEditingController();
  bool _inicializado = false;

  static const _titulos = ['Recolección', 'Servicios', 'Archivos', 'Confirmación'];
  static const _iconos = [Ic.infoOutline, Ic.localLaundryService, Ic.attachFile, Ic.factCheck];

  @override
  void initState() {
    super.initState();
    _c = AsistentePedidoControlador(pedidos: ref.read(pedidosRepoProvider), archivos: ref.read(archivosRepoProvider));
    _c.addListener(_redibujar);
    WidgetsBinding.instance.addPostFrameCallback((_) => _inicializar());
  }

  void _redibujar() {
    if (mounted) setState(() {});
  }

  Future<void> _inicializar() async {
    final direcciones = await ref.read(direccionesRepoProvider).mias().catchError((_) => <Direccion>[]);
    if (widget.borradorId != null) {
      final catalogo = await ref.read(serviciosRepoProvider).listar().catchError((_) => <Servicio>[]);
      await _c.cargarBorrador(widget.borradorId!, catalogo, direcciones);
      _comentarios.text = _c.comentarios;
      _notasRepartidor.text = _c.notasRepartidor;
    } else {
      // Por defecto: recolección y entrega a domicilio en la dirección principal.
      _c.cambiarRequiereEntrega(true);
      _c.cambiarDireccion(direcciones.where((d) => d.predeterminada).firstOrNull ?? direcciones.firstOrNull);
    }
    if (mounted) setState(() => _inicializado = true);
  }

  @override
  void dispose() {
    _c.removeListener(_redibujar);
    _c.dispose();
    _comentarios.dispose();
    _notasRepartidor.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final ok = await ejecutarConAviso(context, () async {
      await _c.guardarBorrador();
    }, exito: 'Borrador guardado. Puedes continuarlo desde "Mis pedidos".');
    if (ok && mounted) ref.invalidate(pedidosProvider);
  }

  Future<void> _enviar() async {
    final seguro = await confirmar(
      context,
      titulo: _c.requiereEntrega ? 'Confirmar recolección' : 'Enviar pedido',
      mensaje: _c.requiereEntrega
          ? 'Pasaremos por tu ropa el ${Formato.fechaHora(_c.fechaRecoleccion)}. Al revisarla te enviaremos el precio final '
              'para que lo aceptes. Después de enviar ya no podrás editar los servicios.'
          : 'Revisaremos tu pedido y te enviaremos una cotización. Después de enviarlo ya no podrás editar los servicios.',
      aceptar: _c.requiereEntrega ? 'Solicitar recolección' : 'Enviar',
    );
    if (!seguro || !mounted) return;
    String? id;
    final ok = await ejecutarConAviso(context, () async {
      id = await _c.enviar();
    }, exito: _c.requiereEntrega
        ? '¡Recolección programada! Te avisaremos cuando el repartidor vaya en camino.'
        : '¡Pedido enviado! Te avisaremos cuando esté la cotización.');
    if (ok && mounted && id != null) {
      ref.invalidate(pedidosProvider);
      context.go('/pedidos/$id');
    }
  }

  Future<bool> _confirmarSalida() async {
    if (!_c.cambiosSinGuardar || (_c.lineas.isEmpty && _c.comentarios.isEmpty)) return true;
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Salir del pedido?'),
        content: const Text('Tienes cambios sin guardar.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'salir'), child: const Text('Descartar')),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Seguir editando')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'guardar'), child: const Text('Guardar borrador')),
        ],
      ),
    );
    if (r == 'guardar') {
      await _guardar();
      return true;
    }
    return r == 'salir';
  }

  @override
  Widget build(BuildContext context) {
    if (!_inicializado || _c.cargando) {
      return const Scaffold(body: VistaCargando(mensaje: 'Preparando el asistente…'));
    }
    if (_c.errorCarga != null) {
      return Scaffold(appBar: AppBar(), body: VistaError(error: _c.errorCarga!));
    }

    final avisos = _c.avisosDelPaso(_c.paso);
    final esUltimo = _c.paso == AsistentePedidoControlador.totalPasos - 1;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmarSalida() && context.mounted) {
          context.canPop() ? context.pop() : context.go('/pedidos');
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_c.pedidoId == null ? 'Nuevo pedido' : 'Borrador de pedido'),
          actions: [
            TextButton.icon(
              onPressed: _c.ocupado ? null : _guardar,
              icon: const Icon(Ic.save),
              label: const Text('Guardar'),
            ),
          ],
        ),
        body: Centrado(
          anchoMaximo: 760,
          child: Column(children: [
            _IndicadorPasos(
              actual: _c.paso,
              titulos: _titulos,
              iconos: _iconos,
              alTocar: _c.irAPaso,
            ),
            if (_c.ocupado) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                transitionBuilder: (child, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(
                    position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a),
                    child: child,
                  ),
                ),
                child: ListView(
                  key: ValueKey(_c.paso),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    _Asistente(avisos: avisos),
                    switch (_c.paso) {
                      0 => _paso1(),
                      1 => _paso2(),
                      2 => _paso3(),
                      _ => _paso4(),
                    },
                  ],
                ),
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  if (_c.paso > 0)
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _c.ocupado ? null : _c.anterior,
                        icon: const Icon(Ic.arrowBack),
                        label: const Text('Atrás'),
                      ),
                    ),
                  if (_c.paso > 0) const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: esUltimo
                        ? BotonAccion(
                            key: const Key('asistente_enviar'),
                            texto: 'Enviar pedido',
                            icono: Ic.send,
                            alPresionar: _c.erroresParaEnviar.isEmpty && !_c.ocupado ? _enviar : null,
                          )
                        : FilledButton.icon(
                            key: const Key('asistente_siguiente'),
                            onPressed: _c.pasoValido(_c.paso) && !_c.ocupado ? () => _c.siguiente() : null,
                            icon: const Icon(Ic.arrowForward),
                            label: const Text('Siguiente'),
                          ),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------
  // Paso 1: información general
  // -------------------------------------------------------------------
  Widget _paso1() {
    final direcciones = ref.watch(direccionesProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('¿Cómo nos das tu ropa?', style: context.textos.titleMedium),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('A domicilio'), icon: Icon(Ic.twoWheeler)),
              ButtonSegment(value: false, label: Text('En sucursal'), icon: Icon(Ic.store)),
            ],
            selected: {_c.requiereEntrega},
            onSelectionChanged: (v) => _c.cambiarRequiereEntrega(v.first),
          ),
          const SizedBox(height: 8),
          Text(
            _c.requiereEntrega
                ? 'Recogemos tu ropa y te la llevamos limpia a la misma dirección.'
                : 'Llevas y recoges tu ropa en sucursal.',
            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
          ),
        ]),
      ),
      if (_c.requiereEntrega) ...[
        const SizedBox(height: 12),
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Dirección', style: context.textos.titleMedium),
            const SizedBox(height: 4),
            direcciones.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => VistaError(error: e),
              data: (lista) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (lista.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text('Todavía no tienes direcciones guardadas. Agrega una para continuar.'),
                  )
                else
                  RadioGroup<String>(
                    groupValue: _c.direccion?.id,
                    onChanged: (id) => _c.cambiarDireccion(lista.where((d) => d.id == id).firstOrNull),
                    child: Column(children: [
                      for (final d in lista)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: d.id,
                          title: Row(children: [
                            Flexible(child: Text(d.alias)),
                            if (d.tieneUbicacion) ...[
                              const SizedBox(width: 6),
                              Icon(Ic.locationOn, size: 16, color: context.colores.exito),
                            ],
                          ]),
                          subtitle: Text(d.lineaCorta),
                        ),
                    ]),
                  ),
                TextButton.icon(
                  onPressed: () async {
                    final nueva = await mostrarFormularioDireccion(context, ref);
                    if (nueva != null) {
                      ref.invalidate(direccionesProvider);
                      _c.cambiarDireccion(nueva);
                    }
                  },
                  icon: const Icon(Ic.addLocationAlt),
                  label: const Text('Agregar dirección'),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        Tarjeta(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Fecha y hora de recolección', style: context.textos.titleMedium),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (texto, fecha) in _sugerenciasRecoleccion())
                ChoiceChip(
                  label: Text(texto),
                  selected: _c.fechaRecoleccion == fecha,
                  onSelected: (_) => _c.cambiarRecoleccion(fecha),
                ),
            ]),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const Key('asistente_fecha_recoleccion'),
              onPressed: _elegirRecoleccion,
              icon: const Icon(Ic.schedule),
              label: Text(_c.fechaRecoleccion == null ? 'Elegir otro día y hora' : Formato.fechaHora(_c.fechaRecoleccion)),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _notasRepartidor,
              onChanged: _c.cambiarNotasRepartidor,
              maxLines: 2,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Notas para el repartidor (opcional)',
                hintText: 'Ej. tocar el timbre 2, dejar en recepción, perro en casa…',
              ),
            ),
          ]),
        ),
      ],
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('¿Para cuándo lo necesitas?', style: context.textos.titleMedium),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () async {
              final hoy = DateTime.now();
              final f = await showDatePicker(
                context: context,
                firstDate: DateTime(hoy.year, hoy.month, hoy.day),
                lastDate: hoy.add(const Duration(days: 180)),
                initialDate: _c.fechaDeseada ?? _c.estimacion?.fecha ?? hoy.add(const Duration(days: 2)),
                helpText: 'Fecha de entrega deseada',
              );
              if (f != null) _c.cambiarFecha(f);
            },
            icon: const Icon(Ic.event),
            label: Text(_c.fechaDeseada == null ? 'Elegir fecha (opcional)' : Formato.diaSemana(_c.fechaDeseada)),
          ),
          if (_c.fechaDeseada != null)
            TextButton(onPressed: () => _c.cambiarFecha(null), child: const Text('Quitar fecha')),
          const SizedBox(height: 14),
          TextField(
            controller: _comentarios,
            onChanged: _c.cambiarComentarios,
            maxLines: 3,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Comentarios sobre la ropa (opcional)',
              hintText: 'Indicaciones de lavado, prendas delicadas, etc.',
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      _SelectorMetodoPago(seleccionado: _c.metodoPago, alCambiar: _c.cambiarMetodoPago),
    ]);
  }

  /// Atajos: en 2 horas (si cabe hoy antes de las 19 h), mañana 9:00 y 17:00.
  List<(String, DateTime)> _sugerenciasRecoleccion() {
    final ahora = DateTime.now();
    final manana = DateTime(ahora.year, ahora.month, ahora.day + 1);
    final enDos = DateTime(ahora.year, ahora.month, ahora.day, ahora.hour + 2);
    return [
      if (enDos.hour >= 8 && enDos.hour <= 19 && enDos.day == ahora.day) ('Hoy ${_hora(enDos)}', enDos),
      ('Mañana 9:00', manana.add(const Duration(hours: 9))),
      ('Mañana 17:00', manana.add(const Duration(hours: 17))),
    ];
  }

  static String _hora(DateTime f) => '${f.hour}:${f.minute.toString().padLeft(2, '0')}';

  Future<void> _elegirRecoleccion() async {
    final ahora = DateTime.now();
    final base = _c.fechaRecoleccion ?? ahora.add(const Duration(hours: 2));
    final dia = await showDatePicker(
      context: context,
      firstDate: DateTime(ahora.year, ahora.month, ahora.day),
      lastDate: ahora.add(const Duration(days: 60)),
      initialDate: DateTime(base.year, base.month, base.day),
      helpText: 'Día de recolección',
    );
    if (dia == null || !mounted) return;
    final hora = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(base),
      helpText: 'Hora de recolección',
    );
    if (hora == null) return;
    _c.cambiarRecoleccion(DateTime(dia.year, dia.month, dia.day, hora.hour, hora.minute));
  }

  // -------------------------------------------------------------------
  // Paso 2: servicios
  // -------------------------------------------------------------------
  Widget _paso2() {
    final hayInactivos = _c.lineas.any((l) => !l.servicio.activo);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (hayInactivos)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            onPressed: _c.quitarInactivos,
            icon: const Icon(Ic.cleaningServices),
            label: const Text('Quitar servicios no disponibles'),
          ),
        ),
      if (_c.lineas.isEmpty)
        const VistaVacia(
          icono: Ic.localLaundryService,
          titulo: 'Agrega tu primer servicio',
          mensaje: 'Puedes agregar varios servicios al mismo pedido.',
        ),
      for (var i = 0; i < _c.lineas.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _TarjetaLinea(
            linea: _c.lineas[i],
            alEditar: () async {
              final l = await _formularioLinea(_c.lineas[i]);
              if (l != null) _c.reemplazarLinea(i, l);
            },
            alQuitar: () => _c.quitarLinea(i),
          ),
        ),
      const SizedBox(height: 4),
      FilledButton.tonalIcon(
        key: const Key('asistente_agregar_servicio'),
        onPressed: () async {
          final l = await _formularioLinea(null);
          if (l != null) _c.agregarLinea(l);
        },
        icon: const Icon(Ic.add),
        label: const Text('Agregar servicio'),
      ),
      const SizedBox(height: 16),
      _TarjetaPrecioEstimado(precio: _c.precioEstimadoActual, hayLineas: _c.lineas.isNotEmpty),
      const SizedBox(height: 12),
      _TarjetaEstimacion(estimacion: _c.estimacion, cargando: _c.estimando),
    ]);
  }

  Future<LineaBorrador?> _formularioLinea(LineaBorrador? actual) async {
    final servicios = await ref.read(serviciosRepoProvider).listar(soloActivos: true).catchError((_) => <Servicio>[]);
    if (!mounted) return null;
    if (servicios.isEmpty) {
      mostrarError(context, 'No hay servicios disponibles en este momento.');
      return null;
    }
    return showModalBottomSheet<LineaBorrador>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FormularioLinea(servicios: servicios, actual: actual),
    );
  }

  // -------------------------------------------------------------------
  // Paso 3: archivos
  // -------------------------------------------------------------------
  Widget _paso3() {
    final config = ref.watch(configuracionProvider);
    final cfg = config.maybeWhen(data: (c) => c, orElse: () => const ConfiguracionSistema());
    final tipos = (cfg.tiposPermitidos.isEmpty ? ConfiguracionSistema.tiposPorDefecto : cfg.tiposPermitidos).keys;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Fotos o documentos (opcional)', style: context.textos.titleMedium),
          const SizedBox(height: 4),
          Text('Permitidos: ${tipos.map((e) => '.$e').join(', ')} · máximo ${cfg.tamanoMaxMb.toStringAsFixed(0)} MB por archivo.',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          const SizedBox(height: 12),
          BotonAccion(
            texto: 'Adjuntar archivos',
            icono: Ic.uploadFile,
            estilo: EstiloBoton.tonal,
            alPresionar: _c.ocupado
                ? null
                : () async {
                    try {
                      final sel = await ref.read(servicioArchivosProvider).elegir(cfg);
                      if (sel.isEmpty) return;
                      await _c.adjuntar(sel);
                      if (mounted) mostrarExito(context, sel.length == 1 ? 'Archivo adjuntado' : '${sel.length} archivos adjuntados');
                    } catch (e) {
                      if (mounted) mostrarError(context, e);
                    }
                  },
          ),
        ]),
      ),
      const SizedBox(height: 12),
      if (_c.archivos.isEmpty)
        const VistaVacia(icono: Ic.photoLibrary, titulo: 'Sin archivos adjuntos')
      else
        for (final a in _c.archivos)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tarjeta(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                IconoBurbuja(a.esImagen ? Ic.image : Ic.pictureAsPdf, tamano: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(a.nombreOriginal, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text('${Formato.tamanoArchivo(a.tamanoBytes)} · ${a.tipoArchivo}',
                        style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                  ]),
                ),
                IconButton(
                  tooltip: 'Quitar archivo',
                  onPressed: _c.ocupado
                      ? null
                      : () => ejecutarConAviso(context, () => _c.quitarArchivo(a), exito: 'Archivo quitado'),
                  icon: Icon(Ic.deleteOutline, color: context.colores.peligro),
                ),
              ]),
            ),
          ),
    ]);
  }

  // -------------------------------------------------------------------
  // Paso 4: confirmación
  // -------------------------------------------------------------------
  Widget _paso4() {
    final errores = _c.erroresParaEnviar;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Resumen del pedido', style: context.textos.titleMedium),
          const SizedBox(height: 8),
          FilaDato('Fecha deseada', _c.fechaDeseada == null ? 'Sin fecha específica' : Formato.fecha(_c.fechaDeseada),
              icono: Ic.event),
          FilaDato('Modalidad', _c.requiereEntrega ? 'Recolección y entrega a domicilio' : 'En sucursal',
              icono: Ic.localShipping),
          if (_c.requiereEntrega) ...[
            FilaDato('Dirección', _c.direccion?.completa ?? 'Falta dirección', icono: Ic.place),
            FilaDato('Recolección', _c.fechaRecoleccion == null ? 'Falta elegir' : Formato.fechaHora(_c.fechaRecoleccion),
                icono: Ic.twoWheeler),
            if (_c.notasRepartidor.trim().isNotEmpty)
              FilaDato('Notas al repartidor', _c.notasRepartidor.trim(), icono: Ic.stickyNote2),
          ],
          FilaDato('Método de pago', MetodoPago.nombreDe(_c.metodoPago), icono: Ic.payments),
          FilaDato('Comentarios', _c.comentarios.trim().isEmpty ? '—' : _c.comentarios.trim(), icono: Ic.notes),
          FilaDato('Archivos', '${_c.archivos.length}', icono: Ic.attachFile),
        ]),
      ),
      const SizedBox(height: 12),
      Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Servicios (${_c.lineas.length})', style: context.textos.titleMedium)),
            TextButton(onPressed: () => _c.irAPaso(1), child: const Text('Editar')),
          ]),
          for (final l in _c.lineas)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Ic.checkCircleOutline),
              title: Text(l.servicio.nombre),
              subtitle: Text([
                '${Formato.cantidad(l.cantidad)} ${l.servicio.unidad}',
                if ((l.tamano ?? '').isNotEmpty) l.tamano!,
                if ((l.material ?? '').isNotEmpty) l.material!,
                if ((l.acabado ?? '').isNotEmpty) l.acabado!,
                if ((l.especificaciones ?? '').isNotEmpty) '“${l.especificaciones}”',
              ].join(' · ')),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      _TarjetaPrecioEstimado(precio: _c.precioEstimadoActual, hayLineas: _c.lineas.isNotEmpty),
      const SizedBox(height: 12),
      _TarjetaEstimacion(estimacion: _c.estimacion, cargando: _c.estimando),
      const SizedBox(height: 12),
      AvisoCaja(
        icono: Ic.infoOutline,
        color: context.colores.info,
        fondo: context.colores.infoSuave,
        texto: 'El precio estimado es orientativo. El precio final se define al revisar tu ropa y te lo enviamos '
            'para que lo aceptes. No hay cargo hasta entonces; pagas con el método que elegiste.',
      ),
      if (errores.isNotEmpty) ...[
        const SizedBox(height: 12),
        for (final e in errores)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: AvisoCaja(
                icono: Ic.errorOutline,
                color: context.colores.peligro,
                fondo: context.colores.peligroSuave,
                texto: e.mensaje),
          ),
      ],
    ]);
  }
}

// =====================================================================
// Widgets del asistente
// =====================================================================

/// Métodos de pago del catálogo. Los inactivos (p. ej. pago en línea sin
/// procesador integrado) se muestran como "Próximamente" y no se pueden elegir.
class _SelectorMetodoPago extends ConsumerWidget {
  const _SelectorMetodoPago({required this.seleccionado, required this.alCambiar});
  final String seleccionado;
  final ValueChanged<String> alCambiar;

  IconData _icono(MetodoPago m) => switch (m.clave) {
        'efectivo' => Ic.payments,
        'tarjeta_entrega' => Ic.creditCard,
        'transferencia' => Ic.accountBalance,
        _ => Ic.language,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(metodosPagoProvider(false));
    return Tarjeta(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('¿Cómo vas a pagar?', style: context.textos.titleMedium),
        const SizedBox(height: 4),
        Text('Pagas cuando aceptes la cotización. Puedes cambiarlo mientras no hayas pagado.',
            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
        const SizedBox(height: 10),
        valor.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => VistaError(error: e),
          data: (metodos) => Column(children: [
            for (final m in metodos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _OpcionPago(
                  metodo: m,
                  icono: _icono(m),
                  seleccionado: m.clave == seleccionado,
                  alTocar: m.activo ? () => alCambiar(m.clave) : null,
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}

class _OpcionPago extends StatelessWidget {
  const _OpcionPago({required this.metodo, required this.icono, required this.seleccionado, required this.alTocar});
  final MetodoPago metodo;
  final IconData icono;
  final bool seleccionado;
  final VoidCallback? alTocar;

  @override
  Widget build(BuildContext context) {
    final p = context.esquema.primary;
    final deshabilitado = alTocar == null;
    return Semantics(
      button: true,
      selected: seleccionado,
      enabled: !deshabilitado,
      label: metodo.nombre,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: seleccionado ? p.withValues(alpha: 0.08) : null,
            border: Border.all(color: seleccionado ? p : context.tema.dividerColor, width: seleccionado ? 2 : 1),
          ),
          child: Opacity(
            opacity: deshabilitado ? 0.5 : 1,
            child: Row(children: [
              IconoBurbuja(icono, tamano: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Flexible(child: Text(metodo.nombre, style: context.textos.titleSmall)),
                    if (deshabilitado) ...[
                      const SizedBox(width: 8),
                      Pildora('Próximamente', color: context.colores.neutro, fondo: context.colores.neutroSuave),
                    ],
                  ]),
                  Text(metodo.descripcion, style: context.textos.bodySmall),
                ]),
              ),
              if (seleccionado) Icon(Ic.checkCircle, color: p),
            ]),
          ),
        ),
      ),
    );
  }
}
class _IndicadorPasos extends StatelessWidget {
  const _IndicadorPasos({required this.actual, required this.titulos, required this.iconos, required this.alTocar});
  final int actual;
  final List<String> titulos;
  final List<IconData> iconos;
  final ValueChanged<int> alTocar;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(children: [
        Row(children: [
          for (var i = 0; i < titulos.length; i++) ...[
            Expanded(
              child: Semantics(
                button: true,
                selected: i == actual,
                label: 'Paso ${i + 1}: ${titulos[i]}',
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => alTocar(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: i <= actual ? context.esquema.primary : context.colores.neutroSuave,
                        ),
                        child: Icon(i < actual ? Ic.check : iconos[i],
                            size: 19, color: i <= actual ? context.esquema.onPrimary : context.colores.neutro),
                      ),
                      const SizedBox(height: 4),
                      Text(titulos[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.textos.labelSmall?.copyWith(
                              fontWeight: i == actual ? FontWeight.w800 : FontWeight.w500,
                              color: i == actual ? context.esquema.primary : null)),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: (actual + 1) / titulos.length),
            duration: const Duration(milliseconds: 300),
            builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 4),
          ),
        ),
      ]),
    );
  }
}

/// Recomendaciones y validaciones del paso actual.
class _Asistente extends StatelessWidget {
  const _Asistente({required this.avisos});
  final List<AvisoAsistente> avisos;

  @override
  Widget build(BuildContext context) {
    if (avisos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(children: [
        for (final a in avisos)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: switch (a.nivel) {
              NivelAviso.error => AvisoCaja(
                  icono: Ic.errorOutline,
                  color: context.colores.peligro,
                  fondo: context.colores.peligroSuave,
                  texto: a.mensaje),
              NivelAviso.advertencia => AvisoCaja(
                  icono: Ic.warningAmber,
                  color: context.colores.atencion,
                  fondo: context.colores.atencionSuave,
                  texto: a.mensaje),
              NivelAviso.consejo => AvisoCaja(
                  icono: Ic.tipsAndUpdates,
                  color: context.colores.info,
                  fondo: context.colores.infoSuave,
                  texto: a.mensaje),
            },
          ),
      ]),
    );
  }
}

class _TarjetaLinea extends StatelessWidget {
  const _TarjetaLinea({required this.linea, required this.alEditar, required this.alQuitar});
  final LineaBorrador linea;
  final VoidCallback alEditar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final l = linea;
    final extra = [l.tamano, l.material, l.acabado].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return Tarjeta(
      onTap: alEditar,
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      child: Row(children: [
        IconoBurbuja(Ic.localLaundryService,
            color: l.servicio.activo ? null : context.colores.peligro, tamano: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l.servicio.nombre, style: context.textos.titleSmall),
            Text('${Formato.cantidad(l.cantidad)} ${l.servicio.unidad}${extra.isEmpty ? '' : ' · $extra'}',
                style: context.textos.bodySmall),
            if ((l.especificaciones ?? '').isNotEmpty)
              Text('“${l.especificaciones}”',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            if (!l.servicio.activo)
              Text('Ya no disponible', style: TextStyle(color: context.colores.peligro, fontWeight: FontWeight.w700)),
          ]),
        ),
        IconButton(tooltip: 'Quitar servicio', onPressed: alQuitar, icon: const Icon(Ic.close)),
      ]),
    );
  }
}

class _TarjetaPrecioEstimado extends StatelessWidget {
  const _TarjetaPrecioEstimado({required this.precio, required this.hayLineas});
  final double? precio;
  final bool hayLineas;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Row(children: [
        IconoBurbuja(Ic.sell, color: context.esquema.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Precio estimado', style: context.textos.titleSmall),
            const SizedBox(height: 2),
            if (!hayLineas)
              const Text('Agrega servicios para calcularlo.')
            else if (precio == null)
              Text('Algún servicio se cotiza a la medida; te enviaremos el precio.',
                  style: context.textos.bodyMedium?.copyWith(color: context.colores.neutro))
            else
              Text(Formato.dinero(precio), style: context.textos.titleMedium?.copyWith(color: context.esquema.primary)),
          ]),
        ),
      ]),
    );
  }
}

class _TarjetaEstimacion extends StatelessWidget {
  const _TarjetaEstimacion({required this.estimacion, required this.cargando});
  final EstimacionEntrega? estimacion;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final e = estimacion;
    return Tarjeta(
      child: Row(children: [
        IconoBurbuja(Ic.autoAwesome, color: context.colores.exito),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Tiempo estimado de entrega', style: context.textos.titleSmall),
            const SizedBox(height: 2),
            if (cargando)
              const LinearProgressIndicator()
            else if (e == null)
              const Text('Agrega servicios para calcularla.')
            else if (e.estimada)
              Text(Formato.diaSemana(e.fecha), style: context.textos.titleMedium?.copyWith(color: context.colores.exito))
            else
              Text(
                'Pendiente de confirmación${e.faltan.isEmpty ? '' : ' (falta: ${e.faltan.join(', ')})'}',
                style: context.textos.bodyMedium?.copyWith(color: context.colores.neutro),
              ),
            if (e != null && e.estimada)
              Text('Calculada con la carga de trabajo actual y la capacidad del taller.',
                  style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          ]),
        ),
      ]),
    );
  }
}

/// Formulario de un detalle (servicio, cantidad, tamaño, material, acabado...).
class _FormularioLinea extends StatefulWidget {
  const _FormularioLinea({required this.servicios, this.actual});
  final List<Servicio> servicios;
  final LineaBorrador? actual;

  @override
  State<_FormularioLinea> createState() => _FormularioLineaState();
}

class _FormularioLineaState extends State<_FormularioLinea> {
  final _form = GlobalKey<FormState>();
  late Servicio? _servicio = widget.actual != null && widget.actual!.servicio.activo
      ? widget.servicios.where((s) => s.id == widget.actual!.servicio.id).firstOrNull
      : null;
  late final _cantidad = TextEditingController(
      text: widget.actual == null ? '' : Formato.cantidad(widget.actual!.cantidad));
  late final _tamano = TextEditingController(text: widget.actual?.tamano ?? '');
  late final _material = TextEditingController(text: widget.actual?.material ?? '');
  late final _acabado = TextEditingController(text: widget.actual?.acabado ?? '');
  late final _especificaciones = TextEditingController(text: widget.actual?.especificaciones ?? '');

  static const _tamanos = ['Chica', 'Mediana', 'Grande', 'Individual', 'Matrimonial', 'King size'];
  static const _materiales = ['Algodón', 'Mezclilla', 'Lana', 'Seda', 'Sintética', 'Delicada'];
  static const _acabados = ['Doblado', 'Planchado', 'En gancho', 'Empacado'];

  @override
  void dispose() {
    for (final c in [_cantidad, _tamano, _material, _acabado, _especificaciones]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _sugerencias(TextEditingController control, List<String> opciones) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(spacing: 6, runSpacing: 6, children: [
          for (final o in opciones)
            ChoiceChip(
              label: Text(o),
              selected: control.text == o,
              onSelected: (s) => setState(() => control.text = s ? o : ''),
              visualDensity: VisualDensity.compact,
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.actual == null ? 'Agregar servicio' : 'Editar servicio', style: context.textos.titleLarge),
            const SizedBox(height: 16),
            DropdownButtonFormField<Servicio>(
              key: const Key('linea_servicio'),
              initialValue: _servicio,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Servicio'),
              items: [
                for (final s in widget.servicios)
                  DropdownMenuItem(value: s, child: Text('${s.nombre} (por ${s.unidad})', overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (s) => setState(() => _servicio = s),
              validator: (s) => s == null ? 'Elige un servicio' : null,
            ),
            if (_servicio != null && _servicio!.descripcion.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, left: 4),
                child: Text(_servicio!.descripcion,
                    style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ),
            const SizedBox(height: 14),
            TextFormField(
              key: const Key('linea_cantidad'),
              controller: _cantidad,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              validator: Validadores.cantidad,
              decoration: InputDecoration(labelText: 'Cantidad', suffixText: _servicio?.unidad),
            ),
            const SizedBox(height: 14),
            TextFormField(controller: _tamano, decoration: const InputDecoration(labelText: 'Tamaño (opcional)')),
            _sugerencias(_tamano, _tamanos),
            const SizedBox(height: 14),
            TextFormField(
                controller: _material, decoration: const InputDecoration(labelText: 'Material o tipo de tela')),
            _sugerencias(_material, _materiales),
            const SizedBox(height: 14),
            TextFormField(controller: _acabado, decoration: const InputDecoration(labelText: 'Acabado (opcional)')),
            _sugerencias(_acabado, _acabados),
            const SizedBox(height: 14),
            TextFormField(
              controller: _especificaciones,
              maxLines: 3,
              maxLength: 1000,
              decoration: const InputDecoration(
                labelText: 'Especificaciones',
                hintText: 'Manchas, prendas delicadas, instrucciones especiales…',
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('linea_guardar'),
              onPressed: () {
                if (!_form.currentState!.validate()) return;
                Navigator.pop(
                  context,
                  LineaBorrador(
                    servicio: _servicio!,
                    cantidad: Validadores.aNumero(_cantidad.text)!,
                    tamano: _tamano.text,
                    material: _material.text,
                    acabado: _acabado.text,
                    especificaciones: _especificaciones.text,
                  ),
                );
              },
              child: Text(widget.actual == null ? 'Agregar' : 'Guardar cambios'),
            ),
          ]),
        ),
      ),
    );
  }
}
