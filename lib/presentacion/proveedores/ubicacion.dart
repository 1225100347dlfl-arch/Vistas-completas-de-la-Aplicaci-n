import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errores.dart';
import '../../servicios/servicio_ubicacion.dart';
import 'base.dart';
import 'sesion.dart';

/// Fuente de ubicación GPS del teléfono.
final fuenteUbicacionProvider = Provider<FuenteUbicacion>((ref) => const FuenteUbicacionGps());

/// Estado de la ubicación compartida del repartidor mientras está en ruta.
class EstadoCompartir {
  /// Crea una instancia de [EstadoCompartir].
  const EstadoCompartir({this.pedidos = const {}, this.ultimoEnvio, this.error});

  /// Pedidos en ruta para los que se está compartiendo la ubicación.
  final Set<String> pedidos;
  /// Último envío.
  final DateTime? ultimoEnvio;
  /// Error.
  final String? error;

  /// Indica si está activo.
  bool get activo => pedidos.isNotEmpty;
}

/// Comparte la ubicación del repartidor SOLO mientras tiene pedidos en ruta
/// (recolección en curso o en camino) y la app está abierta. Al terminar la
/// ruta o cerrar sesión se detiene. La base de datos rechaza posiciones de
/// pedidos que no estén en ruta, así que la regla no depende de la app.
class CompartirUbicacion extends Notifier<EstadoCompartir> {
  /// Tiempo mínimo entre dos envíos de ubicación.
  static const intervaloMinimo = Duration(seconds: 15);
  /// Cada cuánto se reenvía la ubicación aunque el repartidor no se mueva.
  static const latido = Duration(seconds: 30);

  StreamSubscription<PosicionGps>? _sub;
  Timer? _timer;
  PosicionGps? _ultima;
  bool _enviando = false;

  @override
  EstadoCompartir build() {
    ref.listen(sesionProvider.select((s) => s.usuarioId), (_, __) => detener());
    ref.onDispose(_cancelar);
    return const EstadoCompartir();
  }

  /// Llamar cada vez que cambia la lista de servicios del repartidor.
  void sincronizar(Set<String> pedidosEnRuta) {
    if (pedidosEnRuta.isEmpty) {
      detener();
      return;
    }
    final antes = state.pedidos;
    state = EstadoCompartir(pedidos: pedidosEnRuta, ultimoEnvio: state.ultimoEnvio, error: state.error);
    if (antes.isEmpty || _sub == null) _iniciar();
  }

  /// Deja de compartir la ubicación.
  void detener() {
    _cancelar();
    if (state.activo || state.error != null) state = const EstadoCompartir();
  }

  void _cancelar() {
    _sub?.cancel();
    _sub = null;
    _timer?.cancel();
    _timer = null;
    _ultima = null;
  }

  void _iniciar() {
    _cancelar();
    final fuente = ref.read(fuenteUbicacionProvider);
    _sub = fuente.flujo().listen(
      (p) {
        _ultima = p;
        _enviar();
      },
      onError: (Object e) {
        _sub = null;
        state = EstadoCompartir(pedidos: state.pedidos, ultimoEnvio: state.ultimoEnvio, error: traducirError(e).mensaje);
      },
      // Si el GPS deja de enviar (permiso negado, servicio apagado), la
      // siguiente sincronización vuelve a intentarlo.
      onDone: () => _sub = null,
      cancelOnError: true,
    );
    // Aunque el repartidor esté detenido se reenvía la última posición para
    // que el cliente sepa que sigue en ruta.
    _timer = Timer.periodic(latido, (_) => _enviar(forzar: true));
  }

  /// Envía la ubicación actual sin esperar al siguiente intervalo.
  Future<void> enviarAhora() async {
    try {
      _ultima = await ref.read(fuenteUbicacionProvider).actual();
      await _enviar(forzar: true);
    } catch (e) {
      state = EstadoCompartir(pedidos: state.pedidos, ultimoEnvio: state.ultimoEnvio, error: traducirError(e).mensaje);
    }
  }

  Future<void> _enviar({bool forzar = false}) async {
    final p = _ultima;
    if (p == null || _enviando || !state.activo) return;
    final ultimo = state.ultimoEnvio;
    if (!forzar && ultimo != null && DateTime.now().difference(ultimo) < intervaloMinimo) return;
    _enviando = true;
    String? error;
    try {
      final repo = ref.read(repartoRepoProvider);
      for (final id in state.pedidos) {
        await repo.registrarUbicacion(id, p.latitud, p.longitud, precision: p.precision);
      }
    } catch (e) {
      error = traducirError(e).mensaje;
    } finally {
      _enviando = false;
    }
    if (state.activo) {
      state = EstadoCompartir(pedidos: state.pedidos, ultimoEnvio: error == null ? DateTime.now() : ultimo, error: error);
    }
  }
}

/// Controla cuándo el repartidor comparte su ubicación (solo en ruta).
final compartirUbicacionProvider =
    NotifierProvider<CompartirUbicacion, EstadoCompartir>(CompartirUbicacion.new);
