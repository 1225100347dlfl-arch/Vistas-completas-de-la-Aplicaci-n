import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errores.dart';
import '../../../core/formato.dart';
import '../../../core/tema/iconos.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/evidencia.dart';
import '../../../dominio/entidades/reparto.dart';
import '../../../servicios/servicio_camara.dart';
import '../../../servicios/servicio_ubicacion.dart';
import '../../componentes/componentes.dart';
import '../../componentes/evidencias.dart';
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/ubicacion.dart';

/// Abre la pantalla de evidencia y devuelve true si se registró.
Future<bool> capturarEvidencia(BuildContext context, ServicioRuta servicio, TipoEvidencia tipo) async {
  final ok = await Navigator.of(context).push<bool>(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => CapturaEvidenciaPantalla(servicio: servicio, tipo: tipo)),
  );
  return ok == true;
}

/// El repartidor toma la foto de la ropa (al recoger) o de la entrega, y
/// registra quién recibió, cuántas prendas y su ubicación.
class CapturaEvidenciaPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [CapturaEvidenciaPantalla].
  const CapturaEvidenciaPantalla({super.key, required this.servicio, required this.tipo});
  /// Servicio.
  final ServicioRuta servicio;
  /// Tipo.
  final TipoEvidencia tipo;

  @override
  ConsumerState<CapturaEvidenciaPantalla> createState() => _CapturaEvidenciaPantallaState();
}

class _CapturaEvidenciaPantallaState extends ConsumerState<CapturaEvidenciaPantalla> {
  FotoTomada? _foto;
  final _recibio = TextEditingController();
  final _nota = TextEditingController();
  final _codigo = TextEditingController();
  int? _prendas;
  PosicionGps? _gps;
  bool _buscandoGps = true;
  bool _enviando = false;
  String _paso = '';

  bool get _esEntrega => widget.tipo == TipoEvidencia.entrega;

  @override
  void initState() {
    super.initState();
    _leerUbicacion();
  }

  @override
  void dispose() {
    _recibio.dispose();
    _nota.dispose();
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _leerUbicacion() async {
    setState(() => _buscandoGps = true);
    try {
      final p = await ref.read(fuenteUbicacionProvider).actual().timeout(const Duration(seconds: 15));
      if (mounted) setState(() => _gps = p);
    } catch (_) {
      // Sin GPS se puede registrar igual; solo se pierde la ubicación.
    } finally {
      if (mounted) setState(() => _buscandoGps = false);
    }
  }

  String? get _faltante {
    if (_foto == null) return 'Toma la foto';
    if (_esEntrega && _recibio.text.trim().length < 2) return 'Escribe quién recibió';
    final cod = _codigo.text.trim();
    if (cod.isNotEmpty && cod.length != 4) return 'El código tiene 4 dígitos';
    return null;
  }

  Future<void> _guardar() async {
    final falta = _faltante;
    if (falta != null) {
      mostrarError(context, ErrorApp(falta));
      return;
    }
    setState(() {
      _enviando = true;
      _paso = 'Subiendo foto…';
    });
    final repo = ref.read(evidenciasRepoProvider);
    final s = widget.servicio;
    try {
      final ruta = await repo.subirFoto(s.pedidoId, widget.tipo.valor, _foto!.bytes, extension: _foto!.extension);
      if (mounted) setState(() => _paso = 'Guardando evidencia…');
      await repo.registrar(
        pedidoId: s.pedidoId,
        tipo: widget.tipo,
        fotoRuta: ruta,
        recibio: _esEntrega ? _recibio.text : null,
        prendas: _prendas,
        nota: _nota.text,
        latitud: _gps?.latitud,
        longitud: _gps?.longitud,
        precision: _gps?.precision,
        codigo: _esEntrega ? _codigo.text : null,
      );
      ref.invalidate(evidenciasProvider(s.pedidoId));
      HapticFeedback.mediumImpact();
      if (!mounted) return;
      mostrarExito(context, 'Evidencia guardada');
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _enviando = false);
        mostrarError(context, e);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.servicio;
    final c = context.colores;
    return Scaffold(
      appBar: AppBar(
        title: Text(_esEntrega ? 'Evidencia de entrega' : 'Evidencia de recolección'),
        leading: IconButton(
          tooltip: 'Cerrar',
          icon: const Icon(Ic.close),
          onPressed: _enviando ? null : () => Navigator.of(context).pop(false),
        ),
      ),
      body: AbsorbPointer(
        absorbing: _enviando,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
          children: [
            Centrado(
              anchoMaximo: 640,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Encabezado(servicio: s, esEntrega: _esEntrega),
                const SizedBox(height: 14),
                _Paso(numero: 1, titulo: 'Foto', hecho: _foto != null),
                const SizedBox(height: 8),
                SelectorFoto(
                  foto: _foto,
                  alCambiar: (f) => setState(() => _foto = f),
                  titulo: _esEntrega ? 'Foto de la entrega' : 'Foto de la ropa recogida',
                  subtitulo: _esEntrega
                      ? 'Que se vea la bolsa entregada en el domicilio (puerta o recepción).'
                      : 'Que se vean las bolsas o prendas antes de llevarlas a sucursal.',
                ),
                const SizedBox(height: 18),
                _Paso(
                  numero: 2,
                  titulo: _esEntrega ? '¿Quién recibió?' : 'Detalles',
                  hecho: !_esEntrega || _recibio.text.trim().length >= 2,
                ),
                const SizedBox(height: 8),
                if (_esEntrega) ...[
                  TextField(
                    controller: _recibio,
                    textCapitalization: TextCapitalization.words,
                    maxLength: 80,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nombre de quien recibió',
                      prefixIcon: Icon(Ic.recibioCheck),
                    ),
                  ),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    if (s.clienteNombre.trim().isNotEmpty)
                      ActionChip(
                        avatar: const Icon(Ic.person, size: 16),
                        label: Text('${s.clienteNombre} (cliente)'),
                        onPressed: () => setState(() => _recibio.text = s.clienteNombre),
                      ),
                    for (final quien in const ['Familiar', 'Vigilancia / recepción', 'Vecino'])
                      ActionChip(
                        label: Text(quien),
                        onPressed: () => setState(() => _recibio.text = quien),
                      ),
                  ]),
                  const SizedBox(height: 16),
                ],
                _ContadorPrendas(valor: _prendas, alCambiar: (v) => setState(() => _prendas = v)),
                const SizedBox(height: 12),
                TextField(
                  controller: _nota,
                  maxLength: 300,
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Nota (opcional)',
                    hintText: _esEntrega ? 'Ej. Se dejó con el guardia' : 'Ej. 2 bolsas, una con ropa delicada',
                    prefixIcon: const Icon(Ic.notes),
                  ),
                ),
                if (_esEntrega) ...[
                  const SizedBox(height: 10),
                  _Paso(numero: 3, titulo: 'Código del cliente (recomendado)', hecho: _codigo.text.trim().length == 4),
                  const SizedBox(height: 8),
                  _CampoCodigo(controlador: _codigo, alCambiar: () => setState(() {})),
                  const SizedBox(height: 6),
                  Text(
                    'El cliente ve un código de 4 dígitos en su app. Si te lo dicta, la entrega queda verificada. '
                    'Si recibe otra persona puedes dejarlo vacío.',
                    style: context.textos.bodySmall?.copyWith(color: c.neutro),
                  ),
                ],
                const SizedBox(height: 16),
                _EstadoGps(gps: _gps, buscando: _buscandoGps, alReintentar: _leerUbicacion),
              ]),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: _enviando
              ? Row(key: const ValueKey('enviando'), mainAxisAlignment: MainAxisAlignment.center, children: [
                  const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                  const SizedBox(width: 12),
                  Text(_paso, style: context.textos.titleSmall),
                ])
              : FilledButton.icon(
                  key: const ValueKey('guardar'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(54),
                    backgroundColor: _faltante == null ? c.exito : null,
                  ),
                  onPressed: _guardar,
                  icon: Icon(_faltante == null ? Ic.escudoCheck : Ic.camara),
                  label: Text(_faltante ?? 'Guardar evidencia'),
                ),
        ),
      ),
    );
  }
}

class _Encabezado extends StatelessWidget {
  const _Encabezado({required this.servicio, required this.esEntrega});
  final ServicioRuta servicio;
  final bool esEntrega;

  @override
  Widget build(BuildContext context) {
    final color = esEntrega ? context.colores.exito : context.esquema.primary;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18)),
      child: Row(children: [
        IconoDegradado(esEntrega ? Ic.paqueteCheck : Ic.shoppingBag, color: color, tamano: 44),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Pedido ${Formato.numeroPedido(servicio.numero)}', style: context.textos.titleMedium),
            Text(
              [servicio.clienteNombre, if (servicio.direccion != null) servicio.direccion!].join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({required this.numero, required this.titulo, required this.hecho});
  final int numero;
  final String titulo;
  final bool hecho;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    return Row(children: [
      AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        width: 26,
        height: 26,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: hecho ? c.exito : context.esquema.primary.withValues(alpha: 0.12),
        ),
        child: hecho
            ? const Icon(Ic.check, size: 16, color: Colors.white)
            : Text('$numero', style: TextStyle(fontWeight: FontWeight.w800, color: context.esquema.primary)),
      ),
      const SizedBox(width: 10),
      Text(titulo, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
    ]);
  }
}

class _ContadorPrendas extends StatelessWidget {
  const _ContadorPrendas({required this.valor, required this.alCambiar});
  final int? valor;
  final ValueChanged<int?> alCambiar;

  @override
  Widget build(BuildContext context) {
    final n = valor ?? 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        border: Border.all(color: context.tema.dividerColor),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(children: [
        const Icon(Ic.camisa),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Prendas o bolsas', style: context.textos.titleSmall),
            Text(n == 0 ? 'Opcional' : '$n en total',
                style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
          ]),
        ),
        IconButton.outlined(
          tooltip: 'Menos',
          onPressed: n == 0 ? null : () => alCambiar(n - 1 == 0 ? null : n - 1),
          icon: const Icon(Ic.menos),
        ),
        SizedBox(
          width: 44,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            transitionBuilder: (h, a) => ScaleTransition(scale: a, child: h),
            child: Text('$n', key: ValueKey(n), textAlign: TextAlign.center, style: context.textos.titleLarge),
          ),
        ),
        IconButton.filled(
          tooltip: 'Más',
          onPressed: n >= 500
              ? null
              : () {
                  HapticFeedback.selectionClick();
                  alCambiar(n + 1);
                },
          icon: const Icon(Ic.add),
        ),
      ]),
    );
  }
}

/// Cuatro casillas para el código de entrega.
class _CampoCodigo extends StatelessWidget {
  const _CampoCodigo({required this.controlador, required this.alCambiar});
  final TextEditingController controlador;
  final VoidCallback alCambiar;

  @override
  Widget build(BuildContext context) {
    final esquema = context.esquema;
    final texto = controlador.text;
    return Stack(alignment: Alignment.center, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 4; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            margin: const EdgeInsets.symmetric(horizontal: 6),
            width: 54,
            height: 62,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: i < texto.length ? esquema.primary.withValues(alpha: 0.1) : context.colores.neutroSuave,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: i == texto.length ? esquema.primary : Colors.transparent,
                width: 2,
              ),
            ),
            child: Text(i < texto.length ? texto[i] : '',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.w900, color: esquema.primary)),
          ),
      ]),
      // Campo real, invisible, encima de las casillas.
      Positioned.fill(
        child: Opacity(
          opacity: 0.01,
          child: TextField(
            controller: controlador,
            keyboardType: TextInputType.number,
            maxLength: 4,
            showCursor: false,
            enableInteractiveSelection: false,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            decoration: const InputDecoration(counterText: '', border: InputBorder.none),
            onChanged: (_) => alCambiar(),
          ),
        ),
      ),
    ]);
  }
}

class _EstadoGps extends StatelessWidget {
  const _EstadoGps({required this.gps, required this.buscando, required this.alReintentar});
  final PosicionGps? gps;
  final bool buscando;
  final VoidCallback alReintentar;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final (icono, color, texto) = buscando
        ? (Ic.myLocation, c.info, 'Obteniendo tu ubicación…')
        : gps == null
            ? (Ic.locationOff, c.atencion, 'Sin ubicación. Puedes guardar igual o reintentar.')
            : (Ic.whereToVote, c.exito,
                'Ubicación registrada${gps!.precision == null ? '' : ' (±${gps!.precision!.round()} m)'}');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        if (buscando)
          SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2, color: color))
        else
          Icon(icono, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(texto, style: context.textos.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w600))),
        if (!buscando && gps == null) TextButton(onPressed: alReintentar, child: const Text('Reintentar')),
      ]),
    );
  }
}
