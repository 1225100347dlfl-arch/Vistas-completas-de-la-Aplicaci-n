import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/formato.dart';
import '../../../core/tema/iconos.dart';
import '../../../core/tema/tema.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/reglas/calculadora_carga.dart';
import '../../../dominio/reglas/nivel_rol.dart';
import '../../componentes/componentes.dart';
import '../../proveedores/datos.dart';
import '../../proveedores/sesion.dart';

/// Calculadora de carga: el cliente cuenta sus prendas y ve cuántos kilos
/// son aproximadamente y cuánto costaría con cada servicio por kilo.
class CalculadoraPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [CalculadoraPantalla].
  const CalculadoraPantalla({super.key});

  @override
  ConsumerState<CalculadoraPantalla> createState() => _CalculadoraPantallaState();
}

class _CalculadoraPantallaState extends ConsumerState<CalculadoraPantalla> {
  final Map<String, int> _cantidades = {};
  String? _servicioId;

  static const _iconos = <String, IconData>{
    'playera': Ic.camisa,
    'camisa': Ic.camisa,
    'pantalon': Ic.camisa,
    'sudadera': Ic.camisa,
    'vestido': Ic.camisa,
    'interior': Ic.camisa,
    'calcetines': Ic.calcetin,
    'bebe': Ic.bebe,
    'toalla': Ic.gotas,
    'sabanas': Ic.cama,
    'edredon': Ic.cama,
  };

  void _cambiar(String clave, int delta) {
    final n = ((_cantidades[clave] ?? 0) + delta).clamp(0, 999);
    HapticFeedback.selectionClick();
    setState(() => _cantidades[clave] = n);
  }

  @override
  Widget build(BuildContext context) {
    final servicios = ref.watch(serviciosProvider(true));
    final puedePedir = ref.watch(perfilActualProvider)?.nivel.puede(Permiso.crearPedido) ?? false;
    final lista = servicios.maybeWhen(data: (l) => l, orElse: () => const <Servicio>[]);
    final porKilo = lista.where((s) => s.unidad.toLowerCase() == 'kg' && s.precioReferencia != null).toList();
    final porPieza = lista.where((s) => s.nombre.toLowerCase().contains('edred') && s.precioReferencia != null);
    final elegido = porKilo.where((s) => s.id == _servicioId).firstOrNull ?? porKilo.firstOrNull;
    final resultado = calcularCarga(_cantidades);
    final precio = precioEstimadoCarga(
      resultado,
      precioKg: elegido?.precioReferencia,
      precioPieza: porPieza.firstOrNull?.precioReferencia,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Calculadora de carga'),
        actions: [
          if (!resultado.vacio)
            TextButton(onPressed: () => setState(_cantidades.clear), child: const Text('Limpiar')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 200),
        children: [
          Centrado(
            anchoMaximo: 760,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AparecerEscalonado(
                indice: 0,
                child: Text('¿Cuánta ropa tienes? Cuenta tus prendas y te decimos cuántos kilos son, más o menos.',
                    style: context.textos.bodyLarge?.copyWith(color: context.colores.neutro)),
              ),
              const SizedBox(height: 14),
              if (porKilo.length > 1) ...[
                AparecerEscalonado(
                  indice: 1,
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in porKilo)
                      ChoiceChip(
                        label: Text('${s.nombre} · ${Formato.dinero(s.precioReferencia)}/kg'),
                        selected: s.id == elegido?.id,
                        onSelected: (_) => setState(() => _servicioId = s.id),
                      ),
                  ]),
                ),
                const SizedBox(height: 14),
              ],
              for (final (i, p) in prendasCalculadora.indexed)
                AparecerEscalonado(
                  indice: i + 2,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _FilaPrenda(
                      prenda: p,
                      icono: _iconos[p.clave] ?? Ic.camisa,
                      cantidad: _cantidades[p.clave] ?? 0,
                      alCambiar: (d) => _cambiar(p.clave, d),
                    ),
                  ),
                ),
            ]),
          ),
        ],
      ),
      bottomSheet: _Resumen(
        resultado: resultado,
        precio: precio,
        servicio: elegido,
        puedePedir: puedePedir,
      ),
    );
  }
}

class _FilaPrenda extends StatelessWidget {
  const _FilaPrenda({required this.prenda, required this.icono, required this.cantidad, required this.alCambiar});
  final PrendaCalculadora prenda;
  final IconData icono;
  final int cantidad;
  final ValueChanged<int> alCambiar;

  @override
  Widget build(BuildContext context) {
    final activo = cantidad > 0;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: activo ? context.esquema.primary.withValues(alpha: 0.08) : context.esquema.surface,
        borderRadius: BorderRadius.circular(TemaLava.radio),
        border: Border.all(color: activo ? context.esquema.primary.withValues(alpha: 0.5) : context.tema.dividerColor),
      ),
      child: Row(children: [
        IconoBurbuja(icono, tamano: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(prenda.nombre, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            Text(
              prenda.voluminosa ? 'Se cobra por pieza' : '≈ ${Formato.cantidad(prenda.pesoKg)} kg c/u',
              style: context.textos.bodySmall?.copyWith(color: context.colores.neutro),
            ),
          ]),
        ),
        IconButton.filledTonal(
          tooltip: 'Quitar ${prenda.nombre.toLowerCase()}',
          onPressed: cantidad == 0 ? null : () => alCambiar(-1),
          icon: const Icon(Ic.menos),
        ),
        SizedBox(
          width: 40,
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 160),
            transitionBuilder: (h, a) => ScaleTransition(scale: a, child: h),
            child: Text('$cantidad',
                key: ValueKey(cantidad),
                textAlign: TextAlign.center,
                style: context.textos.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
          ),
        ),
        IconButton.filled(
          tooltip: 'Agregar ${prenda.nombre.toLowerCase()}',
          onPressed: () => alCambiar(1),
          icon: const Icon(Ic.add),
        ),
      ]),
    );
  }
}

class _Resumen extends StatelessWidget {
  const _Resumen({required this.resultado, required this.precio, required this.servicio, required this.puedePedir});
  final ResultadoCarga resultado;
  final double? precio;
  final Servicio? servicio;
  final bool puedePedir;

  @override
  Widget build(BuildContext context) {
    final r = resultado;
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 18 + MediaQuery.paddingOf(context).bottom),
        decoration: const BoxDecoration(
          gradient: PaletaLava.degradado,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, -6))],
        ),
        child: Centrado(
          anchoMaximo: 760,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Ic.bascula, color: Colors.white, size: 30),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    r.vacio
                        ? 'Agrega tus prendas'
                        : r.kilos > 0
                            ? '≈ ${Formato.cantidad(r.kilos)} kg'
                            : '${r.piezasVoluminosas} pieza(s) grandes',
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    r.vacio
                        ? 'Te mostramos el peso y un precio estimado.'
                        : [
                            '${r.prendas} prendas',
                            if (r.kilos > 0) '≈ ${Formato.cantidad(r.cargasDomesticas)} cargas de lavadora de casa',
                            if (r.piezasVoluminosas > 0 && r.kilos > 0) '+ ${r.piezasVoluminosas} pieza(s) grandes',
                          ].join(' · '),
                    style: const TextStyle(color: Color(0xE6FFFFFF)),
                  ),
                ]),
              ),
              if (!r.vacio)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  const Text('Estimado', style: TextStyle(color: Color(0xCCFFFFFF), fontSize: 12)),
                  Text(precio == null ? '—' : Formato.dinero(precio),
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                ]),
            ]),
            if (!r.vacio) ...[
              const SizedBox(height: 6),
              Text(
                servicio == null
                    ? 'El precio final se confirma al pesar tu ropa en sucursal.'
                    : 'Con "${servicio!.nombre}". El precio final se confirma al pesar tu ropa en sucursal.',
                style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12),
              ),
            ],
            if (puedePedir && !r.vacio) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: PaletaLava.primario),
                onPressed: () => context.go('/pedidos/nuevo'),
                icon: const Icon(Ic.twoWheeler),
                label: const Text('Solicitar recolección'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}
