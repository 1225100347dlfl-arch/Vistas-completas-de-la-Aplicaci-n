import 'package:flutter/material.dart';

import '../../core/tema/tema.dart';

/// Valor con su etiqueta para las gráficas de barras.
class DatoGrafica {
  /// Crea una instancia de [DatoGrafica].
  const DatoGrafica(this.etiqueta, this.valor, {this.texto});
  /// Texto que se muestra al usuario.
  final String etiqueta;
  /// Valor que se guarda en la base de datos.
  final double valor;

  /// Texto a mostrar junto a la barra (por ejemplo "$1,200.00").
  final String? texto;
}

/// Barras horizontales animadas. Sin dependencias externas: funcionan igual
/// en modo claro y oscuro y son legibles por lectores de pantalla.
class BarrasHorizontales extends StatelessWidget {
  /// Crea una instancia de [BarrasHorizontales].
  const BarrasHorizontales({super.key, required this.datos, this.color});
  /// Datos.
  final List<DatoGrafica> datos;
  /// Color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Text('Sin datos en este periodo', style: TextStyle(color: context.colores.neutro)),
      );
    }
    final maximo = datos.map((d) => d.valor).fold<double>(0, (a, b) => b > a ? b : a);
    final c = color ?? context.esquema.primary;
    return Column(
      children: [
        for (final d in datos)
          Semantics(
            label: '${d.etiqueta}: ${d.texto ?? d.valor}',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                SizedBox(
                  width: 120,
                  child: Text(d.etiqueta, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.textos.bodySmall),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: LayoutBuilder(builder: (context, cons) {
                    final ancho = maximo <= 0 ? 0.0 : cons.maxWidth * (d.valor / maximo);
                    return Stack(children: [
                      Container(
                        height: 18,
                        decoration: BoxDecoration(
                          color: context.colores.neutroSuave,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: ancho),
                        duration: const Duration(milliseconds: 700),
                        curve: Curves.easeOutCubic,
                        builder: (_, w, __) => Container(
                          width: w,
                          height: 18,
                          decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                    ]);
                  }),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 86,
                  child: Text(d.texto ?? d.valor.toStringAsFixed(0),
                      textAlign: TextAlign.right,
                      style: context.textos.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          ),
      ],
    );
  }
}

/// Columnas verticales (por ejemplo pedidos por día).
class ColumnasVerticales extends StatelessWidget {
  /// Crea una instancia de [ColumnasVerticales].
  const ColumnasVerticales({super.key, required this.datos, this.altura = 150});
  /// Datos.
  final List<DatoGrafica> datos;
  /// Altura.
  final double altura;

  @override
  Widget build(BuildContext context) {
    if (datos.isEmpty) {
      return SizedBox(
        height: 60,
        child: Center(child: Text('Sin datos en este periodo', style: TextStyle(color: context.colores.neutro))),
      );
    }
    final maximo = datos.map((d) => d.valor).fold<double>(0, (a, b) => b > a ? b : a);
    return SizedBox(
      height: altura + 34,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: datos.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final d = datos[i];
          final h = maximo <= 0 ? 0.0 : altura * (d.valor / maximo);
          return Semantics(
            label: '${d.etiqueta}: ${d.texto ?? d.valor}',
            child: SizedBox(
              width: 34,
              child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text(d.valor.toStringAsFixed(0), style: context.textos.labelSmall),
                const SizedBox(height: 2),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: h),
                  duration: const Duration(milliseconds: 650),
                  curve: Curves.easeOutCubic,
                  builder: (_, v, __) => Container(
                    height: v,
                    decoration: BoxDecoration(
                      gradient: PaletaLava.degradado,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(d.etiqueta, style: context.textos.labelSmall, maxLines: 1),
              ]),
            ),
          );
        },
      ),
    );
  }
}
