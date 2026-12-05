import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errores.dart';
import '../../core/tema/tema.dart';
import '../../dominio/reglas/estados_pedido.dart';
import '../../core/tema/iconos.dart';

// ---------------------------------------------------------------------
// Tarjeta base
// ---------------------------------------------------------------------
/// Tarjeta base de LavaYa con bordes redondeados y animación al tocar.
class Tarjeta extends StatefulWidget {
  /// Crea una instancia de [Tarjeta].
  const Tarjeta({super.key, required this.child, this.padding = const EdgeInsets.all(18), this.onTap, this.color});

  /// Child.
  final Widget child;
  /// Padding.
  final EdgeInsetsGeometry padding;
  /// Acción que se ejecuta para on tap.
  final VoidCallback? onTap;
  /// Color.
  final Color? color;

  @override
  State<Tarjeta> createState() => _TarjetaState();
}

/// Las tarjetas que se pueden tocar se "hunden" un poco al presionarlas y
/// vibran levemente al soltar, para que se sienta la respuesta.
class _TarjetaState extends State<Tarjeta> {
  bool _presionada = false;

  void _presion(bool v) {
    if (widget.onTap == null || _presionada == v) return;
    setState(() => _presionada = v);
  }

  @override
  Widget build(BuildContext context) {
    final tocable = widget.onTap != null;
    return AnimatedScale(
      scale: _presionada ? 0.97 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
          boxShadow: [
            BoxShadow(
              color: context.colores.sombra,
              blurRadius: _presionada ? 8 : 18,
              offset: Offset(0, _presionada ? 2 : 6),
            ),
          ],
        ),
        child: Card(
          color: widget.color,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: tocable
                ? () {
                    HapticFeedback.selectionClick();
                    widget.onTap!();
                  }
                : null,
            onTapDown: tocable ? (_) => _presion(true) : null,
            onTapUp: tocable ? (_) => _presion(false) : null,
            onTapCancel: tocable ? () => _presion(false) : null,
            child: Padding(padding: widget.padding, child: widget.child),
          ),
        ),
      ),
    );
  }
}

/// Hace aparecer a su hijo deslizándose hacia arriba, con un retraso según
/// su posición ([indice]) para que las secciones entren una tras otra.
class AparecerEscalonado extends StatefulWidget {
  /// Crea una instancia de [AparecerEscalonado].
  const AparecerEscalonado({super.key, required this.indice, required this.child});
  /// Indice.
  final int indice;
  /// Child.
  final Widget child;

  @override
  State<AparecerEscalonado> createState() => _AparecerEscalonadoState();
}

class _AparecerEscalonadoState extends State<AparecerEscalonado> with SingleTickerProviderStateMixin {
  // El retraso va dentro de la misma animación (sin temporizadores sueltos).
  static const _duracion = 280;
  late final int _retraso = 35 * widget.indice.clamp(0, 6);
  late final AnimationController _c =
      AnimationController(vsync: this, duration: Duration(milliseconds: _duracion + _retraso))..forward();
  late final Animation<double> _a = CurvedAnimation(
    parent: _c,
    curve: Interval(_retraso / (_duracion + _retraso), 1, curve: Curves.easeOutCubic),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _c.value = 1;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _a,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, 0.08), end: Offset.zero).animate(_a),
        child: widget.child,
      ),
    );
  }
}

/// Título de una sección con acción opcional a la derecha.
class TituloSeccion extends StatelessWidget {
  /// Crea una instancia de [TituloSeccion].
  const TituloSeccion(this.texto, {super.key, this.accion, this.alAccion, this.icono});
  /// Texto.
  final String texto;
  /// Acción.
  final String? accion;
  /// Se llama al acción.
  final VoidCallback? alAccion;
  /// Ícono.
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Row(
        children: [
          if (icono != null) ...[Icon(icono, size: 20, color: context.esquema.primary), const SizedBox(width: 8)],
          Expanded(child: Text(texto, style: context.textos.titleMedium)),
          if (accion != null) TextButton(onPressed: alAccion, child: Text(accion!)),
        ],
      ),
    );
  }
}

/// Ícono dentro de un círculo de color suave.
class IconoBurbuja extends StatelessWidget {
  /// Crea una instancia de [IconoBurbuja].
  const IconoBurbuja(this.icono, {super.key, this.color, this.fondo, this.tamano = 44});
  /// Ícono.
  final IconData icono;
  /// Color.
  final Color? color;
  /// Fondo.
  final Color? fondo;
  /// Tamaño.
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.esquema.primary;
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(color: fondo ?? c.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: Icon(icono, color: c, size: tamano * 0.5),
    );
  }
}

/// Etiqueta pequeña redondeada con texto e ícono opcional.
class Pildora extends StatelessWidget {
  /// Crea una instancia de [Pildora].
  const Pildora(this.texto, {super.key, required this.color, required this.fondo, this.icono});
  /// Texto.
  final String texto;
  /// Color.
  final Color color;
  /// Fondo.
  final Color fondo;
  /// Ícono.
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icono != null) ...[Icon(icono, size: 14, color: color), const SizedBox(width: 4)],
        Text(texto, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
      ]),
    );
  }
}

// ---------------------------------------------------------------------
// Estados y prioridades con color semántico
// ---------------------------------------------------------------------
/// Color, fondo e ícono con que se muestra cada estado de pedido.
({Color color, Color fondo, IconData icono}) estiloEstado(BuildContext context, EstadoPedido e) {
  final c = context.colores;
  return switch (e) {
    EstadoPedido.borrador => (color: c.neutro, fondo: c.neutroSuave, icono: Ic.editNote),
    EstadoPedido.recibido => (color: c.info, fondo: c.infoSuave, icono: Ic.inbox),
    EstadoPedido.enRevision => (color: c.atencion, fondo: c.atencionSuave, icono: Ic.manageSearch),
    EstadoPedido.cotizado => (color: c.atencion, fondo: c.atencionSuave, icono: Ic.requestQuote),
    EstadoPedido.confirmado => (color: c.info, fondo: c.infoSuave, icono: Ic.verified),
    EstadoPedido.enRecoleccion => (color: c.atencion, fondo: c.atencionSuave, icono: Ic.twoWheeler),
    EstadoPedido.enProduccion => (color: c.info, fondo: c.infoSuave, icono: Ic.localLaundryService),
    EstadoPedido.listo => (color: c.exito, fondo: c.exitoSuave, icono: Ic.inventory2),
    EstadoPedido.enCamino => (color: c.atencion, fondo: c.atencionSuave, icono: Ic.deliveryDining),
    EstadoPedido.entregado => (color: c.exito, fondo: c.exitoSuave, icono: Ic.checkCircle),
    EstadoPedido.cancelado => (color: c.peligro, fondo: c.peligroSuave, icono: Ic.cancel),
  };
}

/// Chip con el color y nombre del estado de un pedido.
class ChipEstado extends StatelessWidget {
  /// Crea una instancia de [ChipEstado].
  const ChipEstado(this.estado, {super.key});
  /// Estado.
  final EstadoPedido estado;

  @override
  Widget build(BuildContext context) {
    final s = estiloEstado(context, estado);
    return Semantics(
      label: 'Estado: ${estado.etiqueta}',
      child: Pildora(estado.etiqueta, color: s.color, fondo: s.fondo, icono: s.icono),
    );
  }
}

/// Chip con la prioridad de un pedido.
class ChipPrioridad extends StatelessWidget {
  /// Crea una instancia de [ChipPrioridad].
  const ChipPrioridad(this.prioridad, {super.key, this.mostrarNormal = false});
  /// Prioridad.
  final Prioridad prioridad;
  /// Indica si se debe mostrar normal.
  final bool mostrarNormal;

  @override
  Widget build(BuildContext context) {
    if (prioridad == Prioridad.normal && !mostrarNormal) return const SizedBox.shrink();
    final c = context.colores;
    final (color, fondo) = switch (prioridad) {
      Prioridad.normal => (c.neutro, c.neutroSuave),
      Prioridad.media => (c.info, c.infoSuave),
      Prioridad.alta => (c.atencion, c.atencionSuave),
      Prioridad.urgente => (c.peligro, c.peligroSuave),
    };
    return Pildora(prioridad.etiqueta, color: color, fondo: fondo, icono: Ic.flag);
  }
}

/// Chip con el estado de una cotización.
class ChipCotizacion extends StatelessWidget {
  /// Crea una instancia de [ChipCotizacion].
  const ChipCotizacion(this.estado, {super.key});
  /// Estado.
  final EstadoCotizacion estado;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final (color, fondo) = switch (estado) {
      EstadoCotizacion.enviada => (c.atencion, c.atencionSuave),
      EstadoCotizacion.aceptada => (c.exito, c.exitoSuave),
      EstadoCotizacion.rechazada => (c.peligro, c.peligroSuave),
      _ => (c.neutro, c.neutroSuave),
    };
    return Pildora(estado.etiqueta, color: color, fondo: fondo);
  }
}

// ---------------------------------------------------------------------
// Carga, vacío y error
// ---------------------------------------------------------------------
/// Indicador de carga centrado.
class VistaCargando extends StatelessWidget {
  /// Crea una instancia de [VistaCargando].
  const VistaCargando({super.key, this.mensaje});
  /// Mensaje.
  final String? mensaje;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const IndicadorLava(),
          if (mensaje != null) ...[const SizedBox(height: 14), Text(mensaje!, textAlign: TextAlign.center)],
        ]),
      ),
    );
  }
}

/// Indicador de carga de marca: una lavadora con un anillo que gira.
class IndicadorLava extends StatefulWidget {
  /// Crea una instancia de [IndicadorLava].
  const IndicadorLava({super.key, this.tamano = 52});
  /// Tamaño.
  final double tamano;

  @override
  State<IndicadorLava> createState() => _IndicadorLavaState();
}

class _IndicadorLavaState extends State<IndicadorLava> with SingleTickerProviderStateMixin {
  late final AnimationController _giro =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _giro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.esquema.primary;
    final t = widget.tamano;
    return Semantics(
      label: 'Cargando',
      child: RepaintBoundary(
        child: SizedBox(
        width: t,
        height: t,
        child: Stack(alignment: Alignment.center, children: [
          Container(
            width: t,
            height: t,
            decoration: BoxDecoration(color: c.withValues(alpha: 0.10), shape: BoxShape.circle),
          ),
          RotationTransition(
            turns: _giro,
            child: SizedBox(
              width: t,
              height: t,
              child: CircularProgressIndicator(
                value: 0.28,
                strokeWidth: 3,
                strokeCap: StrokeCap.round,
                color: c,
                backgroundColor: Colors.transparent,
              ),
            ),
          ),
          Icon(Ic.localLaundryService, color: c, size: t * 0.46),
        ]),
        ),
      ),
    );
  }
}

/// Marcadores grises con brillo que se desplaza: muestran la forma del
/// contenido mientras carga, en lugar de un círculo girando.
class EsqueletoLista extends StatefulWidget {
  /// Crea una instancia de [EsqueletoLista].
  const EsqueletoLista({super.key, this.elementos = 3, this.alto = 96});
  /// Elementos.
  final int elementos;
  /// Alto.
  final double alto;

  @override
  State<EsqueletoLista> createState() => _EsqueletoListaState();
}

class _EsqueletoListaState extends State<EsqueletoLista> with SingleTickerProviderStateMixin {
  late final AnimationController _brillo =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _brillo.stop();
  }

  @override
  void dispose() {
    _brillo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = context.esOscuro ? const Color(0xFF1C2532) : const Color(0xFFE6ECF5);
    final luz = context.esOscuro ? const Color(0xFF2A3546) : const Color(0xFFF6F9FD);
    Widget barra(double ancho, double alto) => Container(
          width: ancho,
          height: alto,
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8)),
        );
    return Semantics(
      label: 'Cargando',
      child: AnimatedBuilder(
        animation: _brillo,
        builder: (context, hijo) => ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (r) => LinearGradient(
            begin: Alignment(-1 + 3 * _brillo.value - 1, 0),
            end: Alignment(3 * _brillo.value - 1, 0),
            colors: [base, luz, base],
          ).createShader(r),
          child: hijo,
        ),
        child: Column(children: [
          for (var i = 0; i < widget.elementos; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                height: widget.alto,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
                ),
                child: Row(children: [
                  Container(width: 44, height: 44, decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [barra(140, 14), const SizedBox(height: 10), barra(double.infinity, 10)],
                    ),
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Estado vacío ilustrado: icono grande sobre círculos concéntricos.
class VistaVacia extends StatelessWidget {
  /// Crea una instancia de [VistaVacia].
  const VistaVacia({
    super.key,
    required this.icono,
    required this.titulo,
    this.mensaje,
    this.accion,
    this.alAccion,
  });

  /// Ícono.
  final IconData icono;
  /// Título.
  final String titulo;
  /// Mensaje.
  final String? mensaje;
  /// Acción.
  final String? accion;
  /// Se llama al acción.
  final VoidCallback? alAccion;

  @override
  Widget build(BuildContext context) {
    final p = context.esquema.primary;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 132,
            height: 132,
            decoration: BoxDecoration(shape: BoxShape.circle, color: p.withValues(alpha: 0.06)),
            alignment: Alignment.center,
            child: Container(
              width: 92,
              height: 92,
              decoration: BoxDecoration(shape: BoxShape.circle, color: p.withValues(alpha: 0.10)),
              alignment: Alignment.center,
              child: Icon(icono, size: 44, color: p),
            ),
          ),
          const SizedBox(height: 20),
          Text(titulo, style: context.textos.titleMedium, textAlign: TextAlign.center),
          if (mensaje != null) ...[
            const SizedBox(height: 6),
            Text(mensaje!,
                textAlign: TextAlign.center,
                style: context.textos.bodyMedium?.copyWith(color: context.colores.neutro)),
          ],
          if (accion != null) ...[
            const SizedBox(height: 18),
            FilledButton.tonal(onPressed: alAccion, child: Text(accion!)),
          ],
        ]),
      ),
    );
  }
}

/// Mensaje de error con botón para reintentar.
class VistaError extends StatelessWidget {
  /// Crea una instancia de [VistaError].
  const VistaError({super.key, required this.error, this.alReintentar});
  /// Error.
  final Object error;
  /// Se llama al reintentar.
  final VoidCallback? alReintentar;

  @override
  Widget build(BuildContext context) {
    final e = traducirError(error);
    return VistaVacia(
      icono: e.sinConexion ? Ic.wifiOff : (e.sinPermiso ? Ic.lock : Ic.errorOutline),
      titulo: e.sinConexion ? 'Sin conexión' : (e.sinPermiso ? 'Sin permiso' : 'Algo salió mal'),
      mensaje: e.mensaje,
      accion: alReintentar == null ? null : 'Reintentar',
      alAccion: alReintentar,
    );
  }
}

/// Muestra carga / error / datos de un AsyncValue de forma uniforme.
class VistaAsync<T> extends StatelessWidget {
  /// Crea una instancia de [VistaAsync].
  const VistaAsync({super.key, required this.valor, required this.datos, this.alReintentar, this.cargando});

  /// Valor que se guarda en la base de datos.
  final AsyncValue<T> valor;
  /// Acción que se ejecuta para datos.
  final Widget Function(T datos) datos;
  /// Se llama al reintentar.
  final VoidCallback? alReintentar;
  /// Cargando.
  final Widget? cargando;

  @override
  Widget build(BuildContext context) {
    return valor.when(
      skipLoadingOnRefresh: true,
      skipLoadingOnReload: true,
      data: datos,
      loading: () => cargando ?? const VistaCargando(),
      error: (e, _) => VistaError(error: e, alReintentar: alReintentar),
    );
  }
}

// ---------------------------------------------------------------------
// Botón que muestra progreso y evita envíos duplicados
// ---------------------------------------------------------------------
/// Botón principal que se deshabilita mientras su acción asíncrona está en curso (evita envíos dobles).
class BotonAccion extends StatefulWidget {
  /// Crea una instancia de [BotonAccion].
  const BotonAccion({
    super.key,
    required this.texto,
    required this.alPresionar,
    this.icono,
    this.estilo = EstiloBoton.relleno,
    this.expandido = true,
    this.color,
  });

  /// Texto.
  final String texto;

  /// Si devuelve un Future, el botón queda deshabilitado hasta que termina.
  final Future<void> Function()? alPresionar;
  /// Ícono.
  final IconData? icono;
  /// Estilo.
  final EstiloBoton estilo;
  /// Indica si está expandido.
  final bool expandido;
  /// Color.
  final Color? color;

  @override
  State<BotonAccion> createState() => _BotonAccionState();
}

/// Estilos disponibles para [BotonAccion].
enum EstiloBoton {
  /// Botón relleno con el color principal.
  relleno,
  /// Botón con fondo de color suave.
  tonal,
  /// Botón con borde y sin relleno.
  contorno,
  /// Botón de solo texto.
  texto,
}

class _BotonAccionState extends State<BotonAccion> {
  bool _ocupado = false;

  Future<void> _ejecutar() async {
    if (_ocupado || widget.alPresionar == null) return;
    setState(() => _ocupado = true);
    try {
      await widget.alPresionar!();
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onPressed = (widget.alPresionar == null || _ocupado) ? null : _ejecutar;
    final hijo = AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: _ocupado
          ? const SizedBox(key: ValueKey('c'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
          : Row(key: const ValueKey('t'), mainAxisSize: MainAxisSize.min, children: [
              if (widget.icono != null) ...[Icon(widget.icono, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(widget.texto, overflow: TextOverflow.ellipsis)),
            ]),
    );
    final estiloColor = widget.color == null
        ? null
        : FilledButton.styleFrom(backgroundColor: widget.color, foregroundColor: Colors.white);
    final boton = switch (widget.estilo) {
      EstiloBoton.relleno => FilledButton(onPressed: onPressed, style: estiloColor, child: hijo),
      EstiloBoton.tonal => FilledButton.tonal(onPressed: onPressed, child: hijo),
      EstiloBoton.contorno => OutlinedButton(
          onPressed: onPressed,
          style: widget.color == null ? null : OutlinedButton.styleFrom(foregroundColor: widget.color),
          child: hijo),
      EstiloBoton.texto => TextButton(onPressed: onPressed, child: hijo),
    };
    return widget.expandido ? SizedBox(width: double.infinity, child: boton) : boton;
  }
}

// ---------------------------------------------------------------------
// Mensajes y confirmaciones
// ---------------------------------------------------------------------
/// Muestra un aviso verde de éxito en la parte inferior.
void mostrarExito(BuildContext context, String mensaje) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Row(children: [
        Icon(Ic.checkCircle, color: context.colores.exito),
        const SizedBox(width: 10),
        Expanded(child: Text(mensaje)),
      ]),
    ));
}

/// Muestra un aviso rojo con el error traducido a un mensaje comprensible.
void mostrarError(BuildContext context, Object error) {
  final e = traducirError(error);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      duration: const Duration(seconds: 5),
      content: Row(children: [
        Icon(e.sinConexion ? Ic.wifiOff : Ic.error, color: context.colores.peligro),
        const SizedBox(width: 10),
        Expanded(child: Text(e.mensaje)),
      ]),
    ));
}

/// Ejecuta [accion] mostrando el resultado. Devuelve true si salió bien.
Future<bool> ejecutarConAviso(BuildContext context, Future<void> Function() accion, {String? exito}) async {
  try {
    await accion();
    if (context.mounted && exito != null) mostrarExito(context, exito);
    return true;
  } catch (e) {
    if (context.mounted) mostrarError(context, e);
    return false;
  }
}

/// Pide confirmación con un diálogo. Devuelve `true` si la persona acepta.
Future<bool> confirmar(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String aceptar = 'Confirmar',
  bool peligroso = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          style: peligroso ? FilledButton.styleFrom(backgroundColor: ctx.colores.peligro) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(aceptar),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Pide un texto (motivo, comentario). Devuelve null si se cancela.
Future<String?> pedirTexto(
  BuildContext context, {
  required String titulo,
  String? mensaje,
  String etiqueta = 'Motivo',
  String aceptar = 'Aceptar',
  bool obligatorio = true,
  bool peligroso = false,
}) {
  final control = TextEditingController();
  final formKey = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(titulo),
      content: Form(
        key: formKey,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (mensaje != null) ...[Text(mensaje), const SizedBox(height: 14)],
          TextFormField(
            controller: control,
            autofocus: true,
            maxLines: 3,
            maxLength: 500,
            decoration: InputDecoration(labelText: etiqueta),
            validator: (v) => obligatorio && (v == null || v.trim().length < 3) ? 'Escribe al menos 3 caracteres' : null,
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(
          style: peligroso ? FilledButton.styleFrom(backgroundColor: ctx.colores.peligro) : null,
          onPressed: () {
            if (formKey.currentState!.validate()) Navigator.pop(ctx, control.text.trim());
          },
          child: Text(aceptar),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------
// Otros
// ---------------------------------------------------------------------
/// Círculo con las iniciales de una persona.
class Avatar extends StatelessWidget {
  /// Crea una instancia de [Avatar].
  const Avatar(this.iniciales, {super.key, this.radio = 22});
  /// Iniciales.
  final String iniciales;
  /// Radio.
  final double radio;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: radio * 2,
      height: radio * 2,
      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: PaletaLava.degradado),
      alignment: Alignment.center,
      child: Text(iniciales,
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: radio * 0.75)),
    );
  }
}

/// Tarjeta con un número destacado, su etiqueta e ícono (para los paneles).
class TarjetaDato extends StatelessWidget {
  /// Crea una instancia de [TarjetaDato].
  const TarjetaDato({
    super.key,
    required this.icono,
    required this.valor,
    required this.etiqueta,
    this.color,
    this.onTap,
  });

  /// Ícono.
  final IconData icono;
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Texto que se muestra al usuario.
  final String etiqueta;
  /// Color.
  final Color? color;
  /// Acción que se ejecuta para on tap.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.esquema.primary;
    return Tarjeta(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        IconoBurbuja(icono, color: c, tamano: 38),
        const SizedBox(height: 12),
        // Los números enteros "cuentan" desde 0 hasta su valor.
        if (int.tryParse(valor) case final n?)
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: n.toDouble()),
            duration: Duration(milliseconds: n == 0 ? 1 : 450),
            curve: Curves.easeOutCubic,
            builder: (_, v, __) => Text('${v.round()}',
                style: context.textos.headlineSmall?.copyWith(fontWeight: FontWeight.w900), maxLines: 1),
          )
        else
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.6, end: 1),
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            builder: (_, v, child) => Transform.scale(scale: v, alignment: Alignment.centerLeft, child: child),
            child: Text(valor,
                style: context.textos.headlineSmall?.copyWith(fontWeight: FontWeight.w900),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
        const SizedBox(height: 2),
        Text(etiqueta,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.textos.bodySmall?.copyWith(color: context.colores.neutro, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

/// Cuadrícula adaptable para tarjetas de datos.
class CuadriculaDatos extends StatelessWidget {
  /// Crea una instancia de [CuadriculaDatos].
  const CuadriculaDatos({super.key, required this.hijos});
  /// Hijos.
  final List<Widget> hijos;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final columnas = c.maxWidth >= 900 ? 4 : (c.maxWidth >= 560 ? 3 : 2);
      const espacio = 12.0;
      final ancho = (c.maxWidth - espacio * (columnas - 1)) / columnas;
      return Wrap(
        spacing: espacio,
        runSpacing: espacio,
        children: [for (final h in hijos) SizedBox(width: ancho, child: h)],
      );
    });
  }
}

/// Campo de texto para buscar en listas.
class CampoBusqueda extends StatelessWidget {
  /// Crea una instancia de [CampoBusqueda].
  const CampoBusqueda({super.key, required this.alCambiar, this.pista = 'Buscar'});
  /// Se llama al cambiar.
  final ValueChanged<String> alCambiar;
  /// Pista.
  final String pista;

  @override
  Widget build(BuildContext context) {
    return TextField(
      onChanged: alCambiar,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: pista,
        prefixIcon: const Icon(Ic.search),
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
      ),
    );
  }
}

/// Fila de etiqueta y valor para tarjetas de detalle.
class FilaDato extends StatelessWidget {
  /// Crea una instancia de [FilaDato].
  const FilaDato(this.etiqueta, this.valor, {super.key, this.icono});
  /// Texto que se muestra al usuario.
  final String etiqueta;
  /// Valor que se guarda en la base de datos.
  final String valor;
  /// Ícono.
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (icono != null) ...[Icon(icono, size: 18, color: context.colores.neutro), const SizedBox(width: 10)],
        SizedBox(
          width: 130,
          child: Text(etiqueta, style: context.textos.bodyMedium?.copyWith(color: context.colores.neutro)),
        ),
        Expanded(child: Text(valor, style: context.textos.bodyMedium?.copyWith(fontWeight: FontWeight.w600))),
      ]),
    );
  }
}

/// Contenedor con ancho máximo para que en pantallas grandes no se estire.
class Centrado extends StatelessWidget {
  /// Crea una instancia de [Centrado].
  const Centrado({super.key, required this.child, this.anchoMaximo = 1100});
  /// Child.
  final Widget child;
  /// Ancho máximo.
  final double anchoMaximo;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(constraints: BoxConstraints(maxWidth: anchoMaximo), child: child),
    );
  }
}


/// Tarjeta de sección con ícono en degradado, título y explicación corta.
class SeccionTarjeta extends StatelessWidget {
  /// Crea una instancia de [SeccionTarjeta].
  const SeccionTarjeta({
    super.key,
    required this.icono,
    required this.titulo,
    required this.child,
    this.subtitulo,
    this.color = PaletaLava.primario,
  });
  /// Ícono.
  final IconData icono;
  /// Color.
  final Color color;
  /// Título.
  final String titulo;
  /// Subtítulo.
  final String? subtitulo;
  /// Child.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconoDegradado(icono, color: color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: context.textos.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              if (subtitulo != null) ...[
                const SizedBox(height: 2),
                Text(subtitulo!, style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }
}

/// Cuadro redondeado con degradado del color dado y un ícono blanco.
class IconoDegradado extends StatelessWidget {
  /// Crea una instancia de [IconoDegradado].
  const IconoDegradado(this.icono, {super.key, this.color = PaletaLava.primario, this.tamano = 46});
  /// Ícono.
  final IconData icono;
  /// Color.
  final Color color;
  /// Tamaño.
  final double tamano;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color, Color.lerp(color, Colors.white, 0.3)!],
        ),
        borderRadius: BorderRadius.circular(tamano * 0.3),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: Icon(icono, color: Colors.white, size: tamano * 0.5),
    );
  }
}

/// Fila de menú moderna: ícono en degradado, título, descripción y flecha.
class FilaMenu extends StatelessWidget {
  /// Crea una instancia de [FilaMenu].
  const FilaMenu({
    super.key,
    required this.icono,
    required this.titulo,
    this.subtitulo,
    this.color = PaletaLava.primario,
    this.alTocar,
    this.extremo,
  });
  /// Ícono.
  final IconData icono;
  /// Título.
  final String titulo;
  /// Subtítulo.
  final String? subtitulo;
  /// Color.
  final Color color;
  /// Se llama al tocar.
  final VoidCallback? alTocar;
  /// Extremo.
  final Widget? extremo;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: alTocar == null
          ? null
          : () {
              HapticFeedback.selectionClick();
              alTocar!();
            },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(children: [
          IconoDegradado(icono, color: color, tamano: 40),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(titulo, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              if (subtitulo != null)
                Text(subtitulo!, style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
            ]),
          ),
          extremo ?? Icon(Ic.chevronRight, color: context.colores.neutro),
        ]),
      ),
    );
  }
}

/// Botón de "desliza para confirmar": evita marcar un paso por accidente
/// (por ejemplo, con el teléfono en la bolsa). Al llegar al final vibra y
/// ejecuta [alConfirmar]. Con lector de pantalla se activa con doble toque
/// y pasa por [alActivarAccesible] (normalmente una confirmación).
class DeslizarParaConfirmar extends StatefulWidget {
  /// Crea una instancia de [DeslizarParaConfirmar].
  const DeslizarParaConfirmar({
    super.key,
    required this.texto,
    required this.alConfirmar,
    this.icono = Ic.arrowForward,
    this.color,
    this.alActivarAccesible,
  });

  /// Texto.
  final String texto;
  /// Ícono.
  final IconData icono;
  /// Color.
  final Color? color;
  /// Se llama al confirmar.
  final Future<void> Function() alConfirmar;
  /// Se llama al activar accesible.
  final Future<void> Function()? alActivarAccesible;

  @override
  State<DeslizarParaConfirmar> createState() => _DeslizarParaConfirmarState();
}

class _DeslizarParaConfirmarState extends State<DeslizarParaConfirmar> {
  static const _alto = 60.0;
  double _x = 0;
  bool _ocupado = false;

  Future<void> _completar() async {
    setState(() => _ocupado = true);
    HapticFeedback.heavyImpact();
    try {
      await widget.alConfirmar();
    } finally {
      if (mounted) {
        setState(() {
          _ocupado = false;
          _x = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? context.esquema.primary;
    return LayoutBuilder(builder: (context, caja) {
      final maximo = (caja.maxWidth - _alto).clamp(0.0, double.infinity);
      final avance = maximo <= 0 ? 0.0 : (_x / maximo).clamp(0.0, 1.0);
      return Semantics(
        button: true,
        label: widget.texto,
        hint: 'Desliza a la derecha para confirmar',
        onTap: _ocupado ? null : () => (widget.alActivarAccesible ?? widget.alConfirmar)(),
        child: ExcludeSemantics(
          child: Container(
            height: _alto,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(_alto / 2),
              border: Border.all(color: color.withValues(alpha: 0.35)),
            ),
            child: Stack(children: [
              // Relleno que crece al deslizar.
              Container(
                width: _x + _alto,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.25 + 0.5 * avance),
                  borderRadius: BorderRadius.circular(_alto / 2),
                ),
              ),
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(left: _alto, right: 16),
                  child: Opacity(
                    opacity: (1 - avance * 1.6).clamp(0.0, 1.0),
                    child: Text('${widget.texto}  »',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 15.5)),
                  ),
                ),
              ),
              AnimatedPositioned(
                duration: Duration(milliseconds: _x == 0 ? 250 : 0),
                curve: Curves.easeOutBack,
                left: _x,
                top: 0,
                child: GestureDetector(
                  onHorizontalDragUpdate: _ocupado
                      ? null
                      : (d) => setState(() => _x = (_x + d.delta.dx).clamp(0.0, maximo)),
                  onHorizontalDragEnd: _ocupado
                      ? null
                      : (_) {
                          if (avance > 0.85) {
                            setState(() => _x = maximo);
                            _completar();
                          } else {
                            setState(() => _x = 0);
                          }
                        },
                  child: Container(
                    width: _alto,
                    height: _alto,
                    padding: const EdgeInsets.all(5),
                    child: Container(
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.4), blurRadius: 10, offset: const Offset(0, 3))],
                      ),
                      child: _ocupado
                          ? const Padding(
                              padding: EdgeInsets.all(14),
                              child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                            )
                          : Icon(widget.icono, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        ),
      );
    });
  }
}
