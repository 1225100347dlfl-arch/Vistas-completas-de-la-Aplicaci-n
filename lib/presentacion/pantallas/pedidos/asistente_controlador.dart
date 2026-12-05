import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/errores.dart';
import '../../../dominio/entidades/direccion.dart';
import '../../../dominio/entidades/pedido.dart';
import '../../../dominio/entidades/servicio.dart';
import '../../../dominio/entidades/varios.dart';
import '../../../dominio/reglas/borrador_pedido.dart';
import '../../../dominio/reglas/estados_pedido.dart';
import '../../../dominio/repositorios/repositorios.dart';
import '../../../servicios/servicio_archivos.dart';

/// Lógica del asistente "Nuevo pedido" (4 pasos). No depende de widgets, así
/// que se prueba con repositorios en memoria.
///
/// El borrador se guarda en el servidor la primera vez que hace falta
/// (al guardar, al adjuntar archivos o al enviar): los archivos necesitan un
/// pedido existente para quedar protegidos por las reglas de acceso.
class AsistentePedidoControlador extends ChangeNotifier {
  /// Crea una instancia de [AsistentePedidoControlador].
  AsistentePedidoControlador({
    required PedidosRepositorio pedidos,
    required ArchivosRepositorio archivos,
    DateTime Function()? reloj,
  })  : _pedidos = pedidos,
        _archivos = archivos,
        _reloj = reloj ?? DateTime.now;

  final PedidosRepositorio _pedidos;
  final ArchivosRepositorio _archivos;
  final DateTime Function() _reloj;

  /// Total pasos.
  static const int totalPasos = 4;

  /// Paso.
  int paso = 0;
  /// Identificador de pedido.
  String? pedidoId;
  /// Comentarios.
  String comentarios = '';
  /// Fecha deseada.
  DateTime? fechaDeseada;
  /// Indica si requiere entrega.
  bool requiereEntrega = false;
  /// Dirección.
  Direccion? direccion;
  /// Método de pago.
  String metodoPago = 'efectivo';

  /// Recolección a domicilio: fecha y hora en un solo dato.
  DateTime? fechaRecoleccion;
  /// Notas de repartidor.
  String notasRepartidor = '';
  /// Líneas.
  List<LineaBorrador> lineas = [];

  /// Suma de cantidad × precio de referencia (null si algo se cotiza a la medida).
  double? get precioEstimadoActual => precioEstimado(lineas);
  /// Archivos.
  List<ArchivoPedido> archivos = [];
  /// Estimacion.
  EstimacionEntrega? estimacion;
  /// Indica si está estimando.
  bool estimando = false;
  /// Indica si está ocupado.
  bool ocupado = false;
  /// Indica si está cargando.
  bool cargando = false;
  /// Error carga.
  Object? errorCarga;

  Timer? _esperaEstimacion;
  bool _cambiosSinGuardar = false;
  /// Indica si está cambios sin guardar.
  bool get cambiosSinGuardar => _cambiosSinGuardar;

  // -------------------------------------------------------------------
  // Carga de un borrador existente (continuar o repetir pedido)
  // -------------------------------------------------------------------
  /// Carga un borrador guardado para seguir editándolo.
  Future<void> cargarBorrador(String id, List<Servicio> catalogo, List<Direccion> direcciones) async {
    cargando = true;
    errorCarga = null;
    notifyListeners();
    try {
      final p = await _pedidos.obtener(id);
      if (p.estado != EstadoPedido.borrador) {
        throw const ErrorApp('Este pedido ya fue enviado y no se puede editar.');
      }
      pedidoId = p.id;
      comentarios = p.comentarios ?? '';
      fechaDeseada = p.fechaEntregaDeseada;
      requiereEntrega = p.requiereEntrega;
      metodoPago = p.metodoPago;
      fechaRecoleccion = p.fechaRecoleccion?.toLocal();
      notasRepartidor = p.notasRepartidor ?? '';
      direccion = direcciones.where((d) => d.id == p.direccionId).firstOrNull;
      lineas = [
        for (final d in p.detalles)
          LineaBorrador(
            idServidor: d.id,
            servicio: catalogo.where((s) => s.id == d.servicioId).firstOrNull ??
                Servicio(id: d.servicioId, nombre: d.servicioNombre, descripcion: '', unidad: d.unidad, activo: d.servicioActivo),
            cantidad: d.cantidad,
            tamano: d.tamano,
            material: d.material,
            acabado: d.acabado,
            especificaciones: d.especificaciones,
          ),
      ];
      archivos = await _archivos.dePedido(id);
      _cambiosSinGuardar = false;
      _programarEstimacion(inmediato: true);
    } catch (e) {
      errorCarga = e;
    } finally {
      cargando = false;
      notifyListeners();
    }
  }

  // -------------------------------------------------------------------
  // Paso 1
  // -------------------------------------------------------------------
  /// Cambia los comentarios generales del pedido.
  void cambiarComentarios(String v) {
    comentarios = v;
    _marcar();
  }

  /// Cambia la fecha de entrega deseada.
  void cambiarFecha(DateTime? f) {
    fechaDeseada = f;
    _marcar(notificar: true);
  }

  /// Indica si el pedido se entrega a domicilio.
  void cambiarRequiereEntrega(bool v) {
    requiereEntrega = v;
    _marcar(notificar: true);
  }

  /// Cambia la fecha y hora de recolección.
  void cambiarRecoleccion(DateTime? f) {
    fechaRecoleccion = f;
    _marcar(notificar: true);
  }

  /// Cambia las notas para el repartidor.
  void cambiarNotasRepartidor(String v) {
    notasRepartidor = v;
    _marcar();
  }

  /// Cambia el método de pago elegido.
  void cambiarMetodoPago(String clave) {
    metodoPago = clave;
    _marcar(notificar: true);
  }

  /// Cambia la dirección de recolección y entrega.
  void cambiarDireccion(Direccion? d) {
    direccion = d;
    _marcar(notificar: true);
  }

  // -------------------------------------------------------------------
  // Paso 2: detalles
  // -------------------------------------------------------------------
  /// Agrega un servicio al pedido.
  void agregarLinea(LineaBorrador l) {
    lineas = [...lineas, l];
    _marcar(notificar: true);
    _programarEstimacion();
  }

  /// Reemplaza el servicio de la posición [i].
  void reemplazarLinea(int i, LineaBorrador l) {
    final copia = [...lineas];
    copia[i] = l.copiarCon(idServidor: lineas[i].idServidor);
    lineas = copia;
    _marcar(notificar: true);
    _programarEstimacion();
  }

  /// Quita el servicio de la posición [i].
  void quitarLinea(int i) {
    lineas = [...lineas]..removeAt(i);
    _marcar(notificar: true);
    _programarEstimacion();
  }

  /// Quita los servicios que ya no están activos.
  void quitarInactivos() {
    lineas = lineas.where((l) => l.servicio.activo).toList();
    _marcar(notificar: true);
    _programarEstimacion();
  }

  // -------------------------------------------------------------------
  // Avisos del asistente y navegación entre pasos
  // -------------------------------------------------------------------
  /// Avisos que corresponden al paso [p] del asistente.
  List<AvisoAsistente> avisosDelPaso(int p) => switch (p) {
        0 => ValidadorPedido.paso1(
            requiereEntrega: requiereEntrega,
            direccion: direccion,
            fechaDeseada: fechaDeseada,
            hoy: _reloj(),
            fechaEstimada: estimacion?.fecha,
            fechaRecoleccion: fechaRecoleccion,
          ),
        1 => ValidadorPedido.paso2(lineas),
        2 => ValidadorPedido.paso3(archivos: archivos.length, lineas: lineas),
        _ => const [],
      };

  /// Indica si paso válido.
  bool pasoValido(int p) => !avisosDelPaso(p).any((a) => a.bloquea);

  /// Errores que impiden enviar el pedido.
  List<AvisoAsistente> get erroresParaEnviar => ValidadorPedido.errores(
        requiereEntrega: requiereEntrega,
        direccion: direccion,
        fechaDeseada: fechaDeseada,
        hoy: _reloj(),
        lineas: lineas,
        fechaRecoleccion: fechaRecoleccion,
      );

  /// Avanza al paso siguiente.
  bool siguiente() {
    if (!pasoValido(paso) || paso >= totalPasos - 1) return false;
    paso++;
    notifyListeners();
    return true;
  }

  /// Regresa al paso anterior.
  void anterior() {
    if (paso == 0) return;
    paso--;
    notifyListeners();
  }

  /// Va directamente al paso [p] si los anteriores están completos.
  void irAPaso(int p) {
    if (p < 0 || p >= totalPasos) return;
    for (var i = 0; i < p; i++) {
      if (!pasoValido(i)) {
        paso = i;
        notifyListeners();
        return;
      }
    }
    paso = p;
    notifyListeners();
  }

  // -------------------------------------------------------------------
  // Estimación de entrega (datos reales del servidor)
  // -------------------------------------------------------------------
  void _programarEstimacion({bool inmediato = false}) {
    _esperaEstimacion?.cancel();
    if (lineas.isEmpty) {
      estimacion = null;
      return;
    }
    _esperaEstimacion = Timer(inmediato ? Duration.zero : const Duration(milliseconds: 600), actualizarEstimacion);
  }

  /// Recalcula la fecha estimada de entrega.
  Future<void> actualizarEstimacion() async {
    if (lineas.isEmpty) return;
    estimando = true;
    notifyListeners();
    try {
      estimacion = await _pedidos.estimar(lineas);
    } catch (_) {
      estimacion = EstimacionEntrega.pendiente;
    } finally {
      estimando = false;
      notifyListeners();
    }
  }

  // -------------------------------------------------------------------
  // Guardado, archivos y envío
  // -------------------------------------------------------------------
  Future<String> _asegurarBorrador() async {
    final id = pedidoId ??
        await _pedidos.crearBorrador(
          comentarios: comentarios,
          fechaDeseada: fechaDeseada,
          requiereEntrega: requiereEntrega,
          direccionId: direccion?.id,
          metodoPago: metodoPago,
          fechaRecoleccion: fechaRecoleccion,
          notasRepartidor: notasRepartidor,
        );
    if (pedidoId != null) {
      await _pedidos.actualizarBorrador(id,
          comentarios: comentarios,
          fechaDeseada: fechaDeseada,
          requiereEntrega: requiereEntrega,
          direccionId: direccion?.id,
          metodoPago: metodoPago,
          fechaRecoleccion: fechaRecoleccion,
          notasRepartidor: notasRepartidor);
    }
    pedidoId = id;
    lineas = await _pedidos.sincronizarDetalles(id, lineas);
    _cambiosSinGuardar = false;
    return id;
  }

  Future<T> _ocupado<T>(Future<T> Function() f) async {
    if (ocupado) throw const ErrorApp('Espera a que termine la operación en curso.');
    ocupado = true;
    notifyListeners();
    try {
      return await f();
    } finally {
      ocupado = false;
      notifyListeners();
    }
  }

  /// Guarda el borrador y devuelve su id.
  Future<String> guardarBorrador() => _ocupado(_asegurarBorrador);

  /// Sube los archivos elegidos y los adjunta al borrador.
  Future<void> adjuntar(List<ArchivoSeleccionado> seleccion) => _ocupado(() async {
        if (seleccion.isEmpty) return;
        final id = await _asegurarBorrador();
        for (final a in seleccion) {
          final subido = await _archivos.subir(pedidoId: id, nombre: a.nombre, bytes: a.bytes, mime: a.mime);
          archivos = [...archivos, subido];
          notifyListeners();
        }
      });

  /// Quita un archivo adjunto del borrador.
  Future<void> quitarArchivo(ArchivoPedido a) => _ocupado(() async {
        await _archivos.eliminar(a);
        archivos = archivos.where((x) => x.id != a.id).toList();
      });

  /// Envía el pedido. Devuelve su id.
  Future<String> enviar() => _ocupado(() async {
        final errores = erroresParaEnviar;
        if (errores.isNotEmpty) throw ErrorApp(errores.first.mensaje);
        final id = await _asegurarBorrador();
        await _pedidos.enviar(id);
        return id;
      });

  void _marcar({bool notificar = false}) {
    _cambiosSinGuardar = true;
    if (notificar) notifyListeners();
  }

  @override
  void dispose() {
    _esperaEstimacion?.cancel();
    super.dispose();
  }
}
