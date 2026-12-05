/// Tendencia de pedidos para el panel del administrador: últimos 7 días
/// contra los 7 anteriores, y cuántos pedidos hay en cada etapa.
/// Lógica pura (sin Flutter) para poder probarla sola.
library;

import 'estados_pedido.dart';

/// Comparación de pedidos de esta semana contra la anterior.
class TendenciaSemanal {
  /// Crea una instancia de [TendenciaSemanal].
  const TendenciaSemanal({required this.serie, required this.anterior});

  /// Pedidos por día, del más antiguo (hace 6 días) a hoy.
  final List<int> serie;

  /// Total de los 7 días previos.
  final int anterior;

  /// Total de pedidos de la serie.
  int get total => serie.fold(0, (a, b) => a + b);

  /// Cambio porcentual contra la semana anterior; null si no hay con qué comparar.
  double? get cambio => anterior == 0 ? null : (total - anterior) / anterior * 100;

  /// Valor más alto de la serie (para escalar la gráfica).
  int get maximo => serie.fold(0, (a, b) => a > b ? a : b);
}

DateTime _dia(DateTime f) => DateTime(f.year, f.month, f.day);

/// Lee el arreglo 'por_dia' que devuelve reporte_pedidos():
/// [{"fecha": "2026-11-27", "pedidos": 3, ...}, ...]
Map<DateTime, int> porDiaDesdeReporte(Object? crudo) {
  final r = <DateTime, int>{};
  if (crudo is! List) return r;
  for (final e in crudo) {
    if (e is! Map) continue;
    final f = DateTime.tryParse('${e['fecha']}');
    final n = e['pedidos'];
    if (f == null) continue;
    r[_dia(f)] = (r[_dia(f)] ?? 0) + (n is num ? n.toInt() : int.tryParse('$n') ?? 0);
  }
  return r;
}

/// Calcula la [TendenciaSemanal] a partir de los pedidos por día.
TendenciaSemanal tendenciaSemanal(Map<DateTime, int> porDia, DateTime hoy) {
  final h = _dia(hoy);
  int en(int haceDias) => porDia[h.subtract(Duration(days: haceDias))] ?? 0;
  return TendenciaSemanal(
    serie: [for (var d = 6; d >= 0; d--) en(d)],
    anterior: [for (var d = 13; d >= 7; d--) en(d)].fold(0, (a, b) => a + b),
  );
}

/// Etapas del flujo de trabajo, en orden, para el tablero del administrador.
const etapasFlujo = <EstadoPedido>[
  EstadoPedido.recibido,
  EstadoPedido.enRevision,
  EstadoPedido.cotizado,
  EstadoPedido.confirmado,
  EstadoPedido.enRecoleccion,
  EstadoPedido.enProduccion,
  EstadoPedido.listo,
  EstadoPedido.enCamino,
];

/// Cuántos pedidos hay en cada etapa (incluye las etapas en cero).
Map<EstadoPedido, int> contarPorEtapa(Iterable<EstadoPedido> estados) {
  final r = {for (final e in etapasFlujo) e: 0};
  for (final e in estados) {
    if (r.containsKey(e)) r[e] = r[e]! + 1;
  }
  return r;
}

/// La etapa con más pedidos acumulados (posible cuello de botella).
EstadoPedido? cuelloDeBotella(Map<EstadoPedido, int> conteo) {
  EstadoPedido? mayor;
  var n = 1; // con 0 o 1 pedido no se considera cuello de botella
  for (final e in etapasFlujo) {
    final c = conteo[e] ?? 0;
    if (c > n) {
      mayor = e;
      n = c;
    }
  }
  return mayor;
}
