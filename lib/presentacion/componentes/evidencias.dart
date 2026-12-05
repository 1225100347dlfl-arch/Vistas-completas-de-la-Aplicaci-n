import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/formato.dart';
import '../../core/tema/iconos.dart';
import '../../core/tema/tema.dart';
import '../../dominio/entidades/evidencia.dart';
import '../../servicios/servicio_camara.dart';
import '../proveedores/datos.dart';
import 'componentes.dart';

/// Recuadro para tomar o elegir una foto, con vista previa y opción de
/// repetirla.
class SelectorFoto extends StatelessWidget {
  /// Crea una instancia de [SelectorFoto].
  const SelectorFoto({
    super.key,
    required this.foto,
    required this.alCambiar,
    this.titulo = 'Toma una foto',
    this.subtitulo,
    this.alto = 210,
    this.permitirGaleria = true,
  });

  /// Foto.
  final FotoTomada? foto;
  /// Se llama al cambiar.
  final ValueChanged<FotoTomada> alCambiar;
  /// Título.
  final String titulo;
  /// Subtítulo.
  final String? subtitulo;
  /// Alto.
  final double alto;
  /// Indica si está permitir galería.
  final bool permitirGaleria;

  Future<void> _tomar(BuildContext context, {required bool camara}) async {
    try {
      final f = await const ServicioCamara().tomar(desdeCamara: camara);
      if (f != null) {
        HapticFeedback.lightImpact();
        alCambiar(f);
      }
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final esquema = context.esquema;
    final radio = BorderRadius.circular(18);
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: foto == null
          ? Material(
              key: const ValueKey('vacio'),
              color: esquema.primary.withValues(alpha: 0.06),
              borderRadius: radio,
              child: InkWell(
                borderRadius: radio,
                onTap: () => _tomar(context, camara: true),
                child: Container(
                  height: alto,
                  decoration: BoxDecoration(
                    borderRadius: radio,
                    border: Border.all(color: esquema.primary.withValues(alpha: 0.35), width: 1.5),
                  ),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconoDegradado(Ic.camara, color: esquema.primary, tamano: 58),
                    const SizedBox(height: 12),
                    Text(titulo, style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                    if (subtitulo != null) ...[
                      const SizedBox(height: 4),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: Text(subtitulo!, textAlign: TextAlign.center,
                            style: context.textos.bodySmall?.copyWith(color: c.neutro)),
                      ),
                    ],
                    if (permitirGaleria) ...[
                      const SizedBox(height: 8),
                      TextButton.icon(
                        onPressed: () => _tomar(context, camara: false),
                        icon: const Icon(Ic.photoLibrary, size: 18),
                        label: const Text('Elegir de la galería'),
                      ),
                    ],
                  ]),
                ),
              ),
            )
          : ClipRRect(
              key: ValueKey(foto),
              borderRadius: radio,
              child: Stack(children: [
                Image.memory(foto!.bytes, height: alto, width: double.infinity, fit: BoxFit.cover, gaplessPlayback: true),
                Positioned(
                  left: 10,
                  top: 10,
                  child: Pildora('Foto lista', color: Colors.white, fondo: c.exito.withValues(alpha: 0.9), icono: Ic.checkCircle),
                ),
                Positioned(
                  right: 10,
                  bottom: 10,
                  child: FilledButton.tonalIcon(
                    onPressed: () => _tomar(context, camara: true),
                    icon: const Icon(Ic.replay, size: 18),
                    label: const Text('Repetir'),
                  ),
                ),
              ]),
            ),
    );
  }
}

/// Muestra una foto del bucket privado (pide una URL temporal). Al tocarla
/// se abre en pantalla completa con zoom.
class FotoPrivada extends ConsumerWidget {
  /// Crea una instancia de [FotoPrivada].
  const FotoPrivada(this.ruta, {super.key, this.alto = 160, this.ancho, this.radio = 14});
  /// Ruta.
  final String ruta;
  /// Alto.
  final double alto;
  /// Ancho.
  final double? ancho;
  /// Radio.
  final double radio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(urlFotoProvider(ruta));
    final fondo = context.colores.neutroSuave;
    Widget caja(Widget hijo) => Container(
          height: alto,
          width: ancho ?? double.infinity,
          color: fondo,
          alignment: Alignment.center,
          child: hijo,
        );
    return ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: url.when(
        loading: () => caja(const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
        error: (_, __) => caja(IconButton(
          tooltip: 'Reintentar',
          icon: const Icon(Ic.refresh),
          onPressed: () => ref.invalidate(urlFotoProvider(ruta)),
        )),
        data: (u) => GestureDetector(
          onTap: () => Navigator.of(context).push(PageRouteBuilder<void>(
            opaque: false,
            barrierColor: Colors.black,
            pageBuilder: (_, __, ___) => _FotoCompleta(url: u),
            transitionsBuilder: (_, a, __, hijo) => FadeTransition(opacity: a, child: hijo),
          )),
          child: Image.network(
            u,
            height: alto,
            width: ancho ?? double.infinity,
            fit: BoxFit.cover,
            loadingBuilder: (_, hijo, avance) => avance == null
                ? hijo
                : caja(const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
            errorBuilder: (_, __, ___) => caja(Icon(Ic.image, color: context.colores.neutro)),
          ),
        ),
      ),
    );
  }
}

class _FotoCompleta extends StatelessWidget {
  const _FotoCompleta({required this.url});
  final String url;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Foto'),
      ),
      body: InteractiveViewer(
        maxScale: 5,
        child: Center(child: Image.network(url, fit: BoxFit.contain)),
      ),
    );
  }
}

/// Evidencias de recolección y entrega de un pedido, para el cliente y el
/// personal. No se muestra nada si todavía no hay evidencias.
class TarjetaEvidencias extends ConsumerWidget {
  /// Crea una instancia de [TarjetaEvidencias].
  const TarjetaEvidencias({super.key, required this.pedidoId});
  /// Identificador de pedido.
  final String pedidoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(evidenciasProvider(pedidoId)).valueOrNull ?? const <EvidenciaReparto>[];
    if (lista.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tarjeta(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconoDegradado(Ic.escudoCheck, color: context.colores.exito, tamano: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Evidencias del reparto', style: context.textos.titleMedium),
                Text('Fotos tomadas por el repartidor', style: context.textos.bodySmall?.copyWith(color: context.colores.neutro)),
              ]),
            ),
          ]),
          for (final e in lista) ...[const SizedBox(height: 14), _FilaEvidencia(e)],
        ]),
      ),
    );
  }
}

class _FilaEvidencia extends StatelessWidget {
  const _FilaEvidencia(this.e);
  final EvidenciaReparto e;

  @override
  Widget build(BuildContext context) {
    final c = context.colores;
    final esEntrega = e.tipo == TipoEvidencia.entrega;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      FotoPrivada(e.fotoRuta, alto: 92, ancho: 92),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(esEntrega ? 'Entregado' : 'Recogido', style: context.textos.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            if (e.codigoVerificado)
              Pildora('Con código', color: c.exito, fondo: c.exitoSuave, icono: Ic.llave),
          ]),
          const SizedBox(height: 2),
          Text(Formato.fechaHora(e.fecha), style: context.textos.bodySmall?.copyWith(color: c.neutro)),
          if (e.recibio != null) _dato(context, Ic.recibioCheck, 'Recibió: ${e.recibio}'),
          if (e.prendas != null) _dato(context, Ic.camisa, '${e.prendas} prenda(s)'),
          if (e.nota != null) _dato(context, Ic.notes, e.nota!),
          if (e.tieneUbicacion)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
                onPressed: () => launchUrl(
                  Uri.parse('https://www.google.com/maps/search/?api=1&query=${e.latitud},${e.longitud}'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Ic.locationOn, size: 16),
                label: Text(e.precisionM == null ? 'Ver ubicación' : 'Ver ubicación (±${e.precisionM!.round()} m)'),
              ),
            ),
        ]),
      ),
    ]);
  }

  Widget _dato(BuildContext context, IconData icono, String texto) => Padding(
        padding: const EdgeInsets.only(top: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icono, size: 15, color: context.colores.neutro),
          const SizedBox(width: 6),
          Expanded(child: Text(texto, style: context.textos.bodySmall)),
        ]),
      );
}

/// Código de 4 dígitos que el cliente le dicta al repartidor al recibir.
class TarjetaCodigoEntrega extends ConsumerWidget {
  /// Crea una instancia de [TarjetaCodigoEntrega].
  const TarjetaCodigoEntrega({super.key, required this.pedidoId, required this.enCamino});
  /// Identificador de pedido.
  final String pedidoId;
  /// Indica si está en camino.
  final bool enCamino;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final codigo = ref.watch(codigoEntregaProvider(pedidoId)).valueOrNull;
    if (codigo == null) return const SizedBox.shrink();
    final esquema = context.esquema;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(TemaLava.radioTarjeta),
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [esquema.primary, Color.lerp(esquema.primary, const Color(0xFF14B8A6), 0.55)!],
          ),
          boxShadow: [BoxShadow(color: esquema.primary.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 8))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Ic.llave, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text('Código de entrega',
                  style: context.textos.titleSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w800)),
            ),
            if (enCamino)
              const Pildora('En camino', color: Colors.white, fondo: Color(0x33FFFFFF), icono: Ic.deliveryDining),
          ]),
          const SizedBox(height: 14),
          Semantics(
            label: 'Código ${codigo.split('').join(' ')}',
            child: ExcludeSemantics(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final d in codigo.split(''))
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 5),
                    width: 52,
                    height: 62,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(d,
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: esquema.primary, letterSpacing: 1)),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Dáselo al repartidor solo cuando tengas tu ropa en la mano. Así confirmamos que la recibiste tú.',
            textAlign: TextAlign.center,
            style: context.textos.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.92)),
          ),
        ]),
      ),
    );
  }
}
