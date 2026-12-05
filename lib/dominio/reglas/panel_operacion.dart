/// Reglas de los paneles de administración y del repartidor: qué pendientes
/// mostrar primero, cuál es la siguiente parada y cuánto se lleva del día.
/// Lógica pura (sin Flutter) para poder probarla sola.
library;

import '../entidades/reparto.dart';
import '../entidades/varios.dart';

/// Un pendiente del administrador, con la ruta a la que lleva.
class AccionPendiente {
  /// Crea una instancia de [AccionPendiente].
  const AccionPendiente({required this.clave, required this.cantidad, required this.texto, required this.ruta});
  /// Clave.
  final String clave;
  /// Cantidad.
  final int cantidad;
  /// Texto.
  final String texto;
  /// Ruta.
  final String ruta;
}

/// Pendientes del administrador en orden de urgencia (solo los que hay).
/// [solicitudes] y [pagosPorVerificar] vienen de otras consultas.
List<AccionPendiente> accionesPendientesAdmin(ResumenDashboard r, {int solicitudes = 0, int pagosPorVerificar = 0}) {
  String plural(int n, String uno, String varios) => n == 1 ? uno : varios;
  final nuevos = r.entero('pedidos_nuevos');
  final sinRep = r.entero('sin_repartidor');
  final porCotizar = r.entero('por_cotizar');
  final sinRespuesta = r.entero('cotizaciones_pendientes');
  final lista = <AccionPendiente>[
    AccionPendiente(
      clave: 'pedidos_nuevos',
      cantidad: nuevos,
      texto: plural(nuevos, 'pedido nuevo por revisar', 'pedidos nuevos por revisar'),
      ruta: '/pedidos',
    ),
    AccionPendiente(
      clave: 'sin_repartidor',
      cantidad: sinRep,
      texto: plural(sinRep, 'pedido a domicilio sin repartidor', 'pedidos a domicilio sin repartidor'),
      ruta: '/pedidos',
    ),
    AccionPendiente(
      clave: 'pagos',
      cantidad: pagosPorVerificar,
      texto: plural(pagosPorVerificar, 'transferencia por verificar', 'transferencias por verificar'),
      ruta: '/pedidos',
    ),
    AccionPendiente(
      clave: 'por_cotizar',
      cantidad: porCotizar,
      texto: plural(porCotizar, 'pedido por cotizar', 'pedidos por cotizar'),
      ruta: '/pedidos',
    ),
    AccionPendiente(
      clave: 'solicitudes',
      cantidad: solicitudes,
      texto: plural(solicitudes, 'solicitud de rol por revisar', 'solicitudes de rol por revisar'),
      ruta: '/usuarios',
    ),
    AccionPendiente(
      clave: 'cotizaciones_pendientes',
      cantidad: sinRespuesta,
      texto: plural(sinRespuesta, 'cotización esperando al cliente', 'cotizaciones esperando al cliente'),
      ruta: '/cotizaciones',
    ),
  ];
  return lista.where((a) => a.cantidad > 0).toList();
}

/// Lo que el repartidor debe atender ahora: primero lo que ya va en ruta,
/// luego la recolección o entrega con la fecha más próxima.
ServicioRuta? siguienteParada(List<ServicioRuta> lista) {
  final enRuta = lista.where((s) => s.estado.enRuta).toList();
  if (enRuta.isNotEmpty) return enRuta.first;
  final pendientes = lista
      .where((s) => s.fase == FaseServicio.recoleccion || s.fase == FaseServicio.entrega)
      .toList()
    ..sort((a, b) => (a.fechaClave ?? DateTime(2100)).compareTo(b.fechaClave ?? DateTime(2100)));
  return pendientes.firstOrNull;
}

/// Avance del día del repartidor: entregados hoy contra todo lo que tiene.
class ProgresoDia {
  /// Crea una instancia de [ProgresoDia].
  const ProgresoDia({required this.hechos, required this.total});
  /// Hechos.
  final int hechos;
  /// Total.
  final int total;

  /// Avance como fracción entre 0 y 1.
  double get fraccion => total == 0 ? 0 : (hechos / total).clamp(0, 1).toDouble();
  /// Indica si está completo.
  bool get completo => total > 0 && hechos >= total;
}

/// Calcula el avance del día (pedidos entregados frente a programados) para el panel de operación.
ProgresoDia progresoDelDia(ResumenDashboard r) {
  final hechos = r.entero('entregados_hoy');
  final pendientes = r.entero('por_recoger') + r.entero('por_entregar') + r.entero('en_ruta');
  return ProgresoDia(hechos: hechos, total: hechos + pendientes);
}
