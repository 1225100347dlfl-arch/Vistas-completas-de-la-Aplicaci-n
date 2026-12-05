import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tema/iconos.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/pago.dart';
import '../../../dominio/entidades/varios.dart';
import '../../componentes/componentes.dart';
import '../../componentes/seguimiento_pedido.dart' show AvisoCaja;
import '../../proveedores/base.dart';
import '../../proveedores/datos.dart';

/// Configuración del negocio (administración): capacidad de trabajo, días
/// laborales, cuenta para transferencias, métodos de pago y archivos.
///
/// Todo se ajusta con controles directos (botones +/−, días en círculo,
/// interruptores, deslizador) y una barra inferior aparece solo cuando hay
/// cambios sin guardar.
class ConfiguracionPantalla extends ConsumerWidget {
  /// Crea una instancia de [ConfiguracionPantalla].
  const ConfiguracionPantalla({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(configuracionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Configuración')),
      body: VistaAsync(
        valor: valor,
        alReintentar: () => ref.invalidate(configuracionProvider),
        datos: (cfg) => _Formulario(cfg: cfg),
      ),
    );
  }
}

class _Formulario extends ConsumerStatefulWidget {
  const _Formulario({required this.cfg});
  final ConfiguracionSistema cfg;

  @override
  ConsumerState<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends ConsumerState<_Formulario> {
  final _form = GlobalKey<FormState>();

  late double _horas = (widget.cfg.horasPorDia ?? 8).toDouble().clamp(1.0, 240.0);
  late double _mb = widget.cfg.tamanoMaxMb.toDouble().clamp(1.0, 10.0);
  late Set<int> _dias = widget.cfg.diasLaborales.toSet();
  late final _banco = TextEditingController(text: widget.cfg.datosTransferencia.banco);
  late final _clabe = TextEditingController(text: widget.cfg.datosTransferencia.clabe);
  late final _titular = TextEditingController(text: widget.cfg.datosTransferencia.titular);
  bool _guardando = false;

  static const _letras = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
  static const _nombresDias = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

  @override
  void initState() {
    super.initState();
    for (final c in [_banco, _clabe, _titular]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _banco.dispose();
    _clabe.dispose();
    _titular.dispose();
    super.dispose();
  }

  bool get _hayCambios {
    final c = widget.cfg;
    final t = c.datosTransferencia;
    return _horas != (c.horasPorDia ?? 8).toDouble().clamp(1.0, 240.0) ||
        _mb != c.tamanoMaxMb.toDouble().clamp(1.0, 10.0) ||
        !(_dias.length == c.diasLaborales.toSet().length && _dias.containsAll(c.diasLaborales)) ||
        _banco.text != t.banco ||
        _clabe.text != t.clabe ||
        _titular.text != t.titular;
  }

  void _restablecer() {
    final c = widget.cfg;
    setState(() {
      _horas = (c.horasPorDia ?? 8).toDouble().clamp(1.0, 240.0);
      _mb = c.tamanoMaxMb.toDouble().clamp(1.0, 10.0);
      _dias = c.diasLaborales.toSet();
      _banco.text = c.datosTransferencia.banco;
      _clabe.text = c.datosTransferencia.clabe;
      _titular.text = c.datosTransferencia.titular;
    });
  }

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    if (_dias.isEmpty) {
      mostrarError(context, 'Elige al menos un día laboral.');
      return;
    }
    setState(() => _guardando = true);
    final repo = ref.read(reportesRepoProvider);
    final ok = await ejecutarConAviso(context, () async {
      await repo.guardarConfiguracion('horas_produccion_por_dia', _horas);
      await repo.guardarConfiguracion('dias_laborales', (_dias.toList()..sort()));
      await repo.guardarConfiguracion('archivos_tamano_max_mb', _mb.roundToDouble());
      await repo.guardarConfiguracion('datos_transferencia',
          DatosTransferencia(banco: _banco.text.trim(), clabe: _clabe.text, titular: _titular.text.trim()).aMapa());
    }, exito: 'Configuración guardada');
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) {
      HapticFeedback.mediumImpact();
      ref.invalidate(configuracionProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cambios = _hayCambios;
    final semanal = _horas * _dias.length;
    return Form(
      key: _form,
      child: Stack(children: [
        ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 120),
          children: [
            Centrado(
              anchoMaximo: 720,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                AparecerEscalonado(
                  indice: 0,
                  child: _Resumen(horasSemana: semanal, dias: _dias.length, mb: _mb.round()),
                ),
                const SizedBox(height: 16),

                // ---------- Capacidad ----------
                AparecerEscalonado(
                  indice: 1,
                  child: SeccionTarjeta(
                    icono: Ic.cronometro,
                    color: const Color(0xFF2362B0),
                    titulo: 'Capacidad de trabajo',
                    subtitulo: 'Con esto la app calcula la fecha estimada de entrega de cada pedido.',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Horas de trabajo por día', style: context.textos.titleSmall),
                      const SizedBox(height: 10),
                      Row(children: [
                        IconButton.filledTonal(
                          tooltip: 'Menos horas',
                          onPressed: _horas <= 1 ? null : () => setState(() => _horas = (_horas - 1).clamp(1.0, 240.0)),
                          icon: const Icon(Ic.menos),
                        ),
                        Expanded(
                          child: Column(children: [
                            Text('${_horas % 1 == 0 ? _horas.toInt() : _horas}',
                                style: context.textos.displaySmall?.copyWith(fontWeight: FontWeight.w900)),
                            Text('horas al día', style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
                          ]),
                        ),
                        IconButton.filled(
                          tooltip: 'Más horas',
                          onPressed: _horas >= 240 ? null : () => setState(() => _horas = (_horas + 1).clamp(1.0, 240.0)),
                          icon: const Icon(Ic.add),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                        for (final (h, texto) in const [(8.0, '1 persona · 8 h'), (16.0, '2 personas · 16 h'), (24.0, '3 personas · 24 h')])
                          ChoiceChip(
                            label: Text(texto),
                            selected: _horas == h,
                            onSelected: (_) => setState(() => _horas = h),
                          ),
                      ]),
                      const SizedBox(height: 18),
                      Text('Días que se trabaja', style: context.textos.titleSmall),
                      const SizedBox(height: 10),
                      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                        for (var i = 1; i <= 7; i++)
                          _DiaCirculo(
                            letra: _letras[i - 1],
                            nombre: _nombresDias[i - 1],
                            activo: _dias.contains(i),
                            alTocar: () {
                              HapticFeedback.selectionClick();
                              setState(() => _dias = _dias.contains(i) ? (_dias.toSet()..remove(i)) : {..._dias, i});
                            },
                          ),
                      ]),
                      const SizedBox(height: 14),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: KeyedSubtree(
                          key: ValueKey('${_dias.length}-$_horas'),
                          child: AvisoCaja(
                          icono: _dias.isEmpty ? Ic.warningAmber : Ic.insights,
                          color: _dias.isEmpty ? context.colores.peligro : context.colores.info,
                          fondo: _dias.isEmpty ? context.colores.peligroSuave : context.colores.infoSuave,
                          texto: _dias.isEmpty
                              ? 'Elige al menos un día laboral.'
                              : 'Capacidad semanal: ${_fmt(semanal)} horas de trabajo '
                                  '(${_fmt(_horas)} h × ${_dias.length} día${_dias.length == 1 ? '' : 's'}).',
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),

                // ---------- Transferencias ----------
                AparecerEscalonado(
                  indice: 2,
                  child: SeccionTarjeta(
                    icono: Ic.accountBalance,
                    color: const Color(0xFF0F9D8F),
                    titulo: 'Cuenta para transferencias',
                    subtitulo: 'Los clientes que pagan por SPEI verán estos datos.',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _TarjetaBancaria(banco: _banco.text, titular: _titular.text, clabe: _clabe.text),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _banco,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Banco', prefixIcon: Icon(Ic.accountBalance)),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _titular,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(labelText: 'Titular de la cuenta', prefixIcon: Icon(Ic.person)),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _clabe,
                        keyboardType: TextInputType.number,
                        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(18)],
                        validator: (v) => (v ?? '').isEmpty || v!.length == 18 ? null : 'La CLABE tiene 18 dígitos',
                        decoration: InputDecoration(
                          labelText: 'CLABE interbancaria',
                          prefixIcon: const Icon(Ic.creditCard),
                          suffixText: '${_clabe.text.length}/18',
                        ),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 14),

                // ---------- Métodos de pago ----------
                const AparecerEscalonado(indice: 3, child: _MetodosPago()),
                const SizedBox(height: 14),

                // ---------- Archivos ----------
                AparecerEscalonado(
                  indice: 4,
                  child: SeccionTarjeta(
                    icono: Ic.attachFile,
                    color: const Color(0xFF7B5CD6),
                    titulo: 'Fotos y archivos',
                    subtitulo: 'Tamaño máximo de cada foto o PDF que adjuntan los clientes.',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(
                          child: Slider(
                            value: _mb,
                            min: 1,
                            max: 10,
                            divisions: 9,
                            label: '${_mb.round()} MB',
                            onChanged: (v) => setState(() => _mb = v),
                          ),
                        ),
                        SizedBox(
                          width: 64,
                          child: Text('${_mb.round()} MB',
                              textAlign: TextAlign.end,
                              style: context.textos.titleMedium?.copyWith(fontWeight: FontWeight.w900)),
                        ),
                      ]),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final ext in widget.cfg.tiposPermitidos.keys)
                          Pildora('.$ext', color: context.colores.neutro, fondo: context.colores.neutroSuave),
                      ]),
                    ]),
                  ),
                ),
              ]),
            ),
          ],
        ),

        // Barra de guardado: aparece solo cuando hay cambios.
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: AnimatedSlide(
            offset: cambios ? Offset.zero : const Offset(0, 1.3),
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Centrado(
                  anchoMaximo: 720,
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF14213D),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))],
                    ),
                    child: Row(children: [
                      const Icon(Ic.editNote, color: Colors.white),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text('Tienes cambios sin guardar',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                      ),
                      TextButton(
                        onPressed: _guardando ? null : _restablecer,
                        style: TextButton.styleFrom(foregroundColor: const Color(0xCCFFFFFF)),
                        child: const Text('Descartar'),
                      ),
                      const SizedBox(width: 4),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          backgroundColor: Colors.white,
                          foregroundColor: PaletaLava.primario,
                        ),
                        onPressed: _guardando || !cambios ? null : _guardar,
                        icon: _guardando
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Ic.save),
                        label: const Text('Guardar'),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  static String _fmt(double n) => n % 1 == 0 ? n.toInt().toString() : n.toStringAsFixed(1);
}

/// Resumen de la configuración actual en el encabezado.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.horasSemana, required this.dias, required this.mb});
  final double horasSemana;
  final int dias;
  final int mb;

  @override
  Widget build(BuildContext context) {
    Widget dato(String valor, String texto) => Expanded(
          child: Column(children: [
            Text(valor, style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900)),
            Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
          ]),
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
      child: Container(
        decoration: const BoxDecoration(gradient: PaletaLava.degradado),
        child: Stack(children: [
          Positioned(
            right: -30,
            top: -40,
            child: Container(
              width: 130,
              height: 130,
              decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.08)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Row(children: [
                Icon(Ic.tune, color: Colors.white),
                SizedBox(width: 10),
                Text('Tu negocio', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w900)),
              ]),
              const SizedBox(height: 4),
              const Text('Ajusta cómo trabaja LavaYa. Los cambios se aplican al guardar.',
                  style: TextStyle(color: Color(0xE6FFFFFF))),
              const SizedBox(height: 16),
              Row(children: [
                dato(horasSemana % 1 == 0 ? '${horasSemana.toInt()}' : horasSemana.toStringAsFixed(1), 'horas por\nsemana'),
                Container(width: 1, height: 36, color: Colors.white24),
                dato('$dias', 'días\nlaborales'),
                Container(width: 1, height: 36, color: Colors.white24),
                dato('$mb MB', 'máximo por\narchivo'),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _DiaCirculo extends StatelessWidget {
  const _DiaCirculo({required this.letra, required this.nombre, required this.activo, required this.alTocar});
  final String letra;
  final String nombre;
  final bool activo;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      toggled: activo,
      label: nombre,
      child: GestureDetector(
        onTap: alTocar,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
          width: 42,
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: activo ? PaletaLava.degradado : null,
            color: activo ? null : context.colores.neutroSuave,
            boxShadow: activo
                ? [BoxShadow(color: PaletaLava.primario.withValues(alpha: 0.35), blurRadius: 10, offset: const Offset(0, 4))]
                : null,
          ),
          child: ExcludeSemantics(
            child: Text(letra,
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  color: activo ? Colors.white : context.colores.neutro,
                )),
          ),
        ),
      ),
    );
  }
}

/// Vista previa de cómo verá el cliente los datos de la cuenta.
class _TarjetaBancaria extends StatelessWidget {
  const _TarjetaBancaria({required this.banco, required this.titular, required this.clabe});
  final String banco;
  final String titular;
  final String clabe;

  String get _clabeAgrupada {
    final b = StringBuffer();
    for (var i = 0; i < clabe.length; i++) {
      if (i > 0 && (i == 3 || i == 6 || i == 17)) b.write(' ');
      b.write(clabe[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final vacia = banco.trim().isEmpty && titular.trim().isEmpty && clabe.isEmpty;
    return Semantics(
      label: 'Vista previa de la cuenta',
      child: AspectRatio(
        aspectRatio: 1.75,
        child: Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF0B3D3A), Color(0xFF0F9D8F)],
            ),
            boxShadow: [BoxShadow(color: const Color(0xFF0F9D8F).withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 8))],
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(banco.trim().isEmpty ? 'Banco' : banco.trim(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w900)),
              ),
              const Text('SPEI', style: TextStyle(color: Color(0xCCFFFFFF), fontWeight: FontWeight.w800, letterSpacing: 2)),
            ]),
            const Spacer(),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                clabe.isEmpty ? '000 000 00000000000 0' : _clabeAgrupada,
                style: TextStyle(
                  color: clabe.isEmpty ? const Color(0x66FFFFFF) : Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: Text(
                  titular.trim().isEmpty ? 'Nombre del titular' : titular.trim().toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xE6FFFFFF), fontWeight: FontWeight.w700, letterSpacing: 0.8),
                ),
              ),
              if (vacia)
                const Text('Vista previa', style: TextStyle(color: Color(0x99FFFFFF), fontSize: 12)),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Activar o desactivar métodos de pago. El pago en línea solo se activa si
/// PayPal ya está configurado (lo comprueba la base de datos).
class _MetodosPago extends ConsumerWidget {
  const _MetodosPago();

  static IconData _icono(String clave) => switch (clave) {
        'efectivo' => Ic.payments,
        'tarjeta_entrega' => Ic.pointOfSale,
        'transferencia' => Ic.accountBalance,
        'pago_en_linea' => Ic.language,
        _ => Ic.creditCard,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final valor = ref.watch(metodosPagoProvider(false));
    final activos = valor.maybeWhen(data: (l) => l.where((m) => m.activo).length, orElse: () => 0);
    return SeccionTarjeta(
      icono: Ic.accountBalanceWallet,
      color: const Color(0xFFE07A1F),
      titulo: 'Métodos de pago',
      subtitulo: activos == 0
          ? 'Activa al menos uno para que los clientes puedan pagar.'
          : '$activos activo${activos == 1 ? '' : 's'}. Los cambios se aplican al momento.',
      child: valor.when(
        loading: () => const EsqueletoLista(elementos: 3, alto: 72),
        error: (e, _) => VistaError(error: e),
        data: (metodos) => Column(children: [
          for (final MetodoPago m in metodos)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: m.activo ? context.colores.exitoSuave : context.colores.neutroSuave,
                  border: Border.all(
                    color: m.activo ? context.colores.exito.withValues(alpha: 0.5) : Colors.transparent,
                  ),
                ),
                child: Row(children: [
                  IconoBurbuja(
                    _icono(m.clave),
                    tamano: 40,
                    color: m.activo ? context.colores.exito : context.colores.neutro,
                    fondo: (m.activo ? context.colores.exito : context.colores.neutro).withValues(alpha: 0.15),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(m.nombre, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        m.enLinea && !m.activo ? 'Requiere configurar PayPal antes de activarse.' : m.descripcion,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
                      ),
                    ]),
                  ),
                  Switch(
                    value: m.activo,
                    onChanged: (v) async {
                      HapticFeedback.selectionClick();
                      await ejecutarConAviso(
                        context,
                        () => ref
                            .read(pagosRepoProvider)
                            .actualizarMetodo(m.clave, nombre: m.nombre, descripcion: m.descripcion, activo: v),
                        exito: v ? '${m.nombre} activado' : '${m.nombre} desactivado',
                      );
                      ref.invalidate(metodosPagoProvider);
                    },
                  ),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}
