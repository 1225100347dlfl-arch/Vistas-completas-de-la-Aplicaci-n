import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/tema/tema.dart';
import '../../proveedores/sesion.dart';
import '../../../core/tema/iconos.dart';

/// Tres pantallas de bienvenida que se muestran solo la primera vez.
class BienvenidaPantalla extends ConsumerStatefulWidget {
  /// Crea una instancia de [BienvenidaPantalla].
  const BienvenidaPantalla({super.key});

  @override
  ConsumerState<BienvenidaPantalla> createState() => _BienvenidaPantallaState();
}

class _BienvenidaPantallaState extends ConsumerState<BienvenidaPantalla> {
  final _paginas = PageController();
  int _actual = 0;

  static const _contenido = [
    (Ic.localLaundryService, 'Pide en minutos',
        'Elige servicios, indica cantidades, material y acabado, y adjunta fotos si hace falta.'),
    (Ic.requestQuote, 'Cotización clara',
        'Te enviamos una cotización. Solo pagas si la aceptas: en efectivo, con tarjeta al recibir o por transferencia.'),
    (Ic.notificationsActive, 'Sigue tu pedido',
        'Mira cada etapa en tiempo real y recibe avisos cuando cambie el estado o esté listo para entregar.'),
  ];

  @override
  void dispose() {
    _paginas.dispose();
    super.dispose();
  }

  Future<void> _terminar() => ref.read(sesionProvider).marcarBienvenidaVista();

  @override
  Widget build(BuildContext context) {
    final ultima = _actual == _contenido.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(key: const Key('bienvenida_omitir'), onPressed: _terminar, child: const Text('Omitir')),
          ),
          Expanded(
            child: PageView.builder(
              controller: _paginas,
              itemCount: _contenido.length,
              onPageChanged: (i) => setState(() => _actual = i),
              itemBuilder: (context, i) {
                final (icono, titulo, texto) = _contenido[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Container(
                      width: 168,
                      height: 168,
                      decoration: const BoxDecoration(shape: BoxShape.circle, gradient: PaletaLava.degradado),
                      child: Icon(icono, size: 80, color: Colors.white),
                    ),
                    const SizedBox(height: 36),
                    Text(titulo, textAlign: TextAlign.center, style: context.textos.headlineSmall),
                    const SizedBox(height: 12),
                    Text(texto,
                        textAlign: TextAlign.center,
                        style: context.textos.bodyLarge?.copyWith(color: context.colores.neutro)),
                  ]),
                );
              },
            ),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < _contenido.length; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: i == _actual ? 26 : 8,
                height: 8,
                decoration: BoxDecoration(
                  color: i == _actual ? context.esquema.primary : context.colores.neutroSuave,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ]),
          Padding(
            padding: const EdgeInsets.all(24),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const Key('bienvenida_siguiente'),
                onPressed: ultima
                    ? _terminar
                    : () => _paginas.nextPage(duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic),
                child: Text(ultima ? 'Comenzar' : 'Siguiente'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
