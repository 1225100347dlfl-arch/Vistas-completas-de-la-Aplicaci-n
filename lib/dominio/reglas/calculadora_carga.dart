/// Calculadora de carga: el cliente dice cuántas prendas tiene y la app
/// estima cuántos kilos son y cuánto costaría, antes de pedir la
/// recolección. Es una estimación orientativa: el precio final siempre lo
/// fija la cotización después de pesar la ropa en sucursal.
///
/// Lógica pura (sin Flutter) para poder probarla sola.
library;

/// Tipo de prenda de la calculadora de carga con su peso aproximado.
class PrendaCalculadora {
  /// Crea una instancia de [PrendaCalculadora].
  const PrendaCalculadora({
    required this.clave,
    required this.nombre,
    required this.pesoKg,
    this.voluminosa = false,
  });

  /// Clave.
  final String clave;
  /// Nombre.
  final String nombre;

  /// Peso aproximado en seco de una pieza (o un par, en calcetines).
  final double pesoKg;

  /// Edredones, cobijas y similares: se cobran por pieza, no por kilo.
  final bool voluminosa;
}

/// Pesos promedio de referencia (ropa seca).
const prendasCalculadora = <PrendaCalculadora>[
  PrendaCalculadora(clave: 'playera', nombre: 'Playeras', pesoKg: 0.15),
  PrendaCalculadora(clave: 'camisa', nombre: 'Camisas y blusas', pesoKg: 0.2),
  PrendaCalculadora(clave: 'pantalon', nombre: 'Pantalones y jeans', pesoKg: 0.6),
  PrendaCalculadora(clave: 'sudadera', nombre: 'Sudaderas y suéteres', pesoKg: 0.5),
  PrendaCalculadora(clave: 'vestido', nombre: 'Vestidos y faldas', pesoKg: 0.3),
  PrendaCalculadora(clave: 'interior', nombre: 'Ropa interior', pesoKg: 0.05),
  PrendaCalculadora(clave: 'calcetines', nombre: 'Calcetines (pares)', pesoKg: 0.05),
  PrendaCalculadora(clave: 'bebe', nombre: 'Ropa de bebé', pesoKg: 0.08),
  PrendaCalculadora(clave: 'toalla', nombre: 'Toallas', pesoKg: 0.5),
  PrendaCalculadora(clave: 'sabanas', nombre: 'Juegos de sábanas', pesoKg: 1.2),
  PrendaCalculadora(clave: 'edredon', nombre: 'Edredones y cobijas', pesoKg: 2.5, voluminosa: true),
];

/// Capacidad típica de una lavadora doméstica, para comparar.
const kgPorCargaDomestica = 7.0;

/// Resultado de la calculadora: kilos estimados y precio aproximado.
class ResultadoCarga {
  /// Crea una instancia de [ResultadoCarga].
  const ResultadoCarga({
    required this.kilos,
    required this.kilosExactos,
    required this.piezasVoluminosas,
    required this.prendas,
  });

  /// Kilos redondeados hacia arriba al medio kilo (así se cobra).
  final double kilos;
  /// Kilos exactos.
  final double kilosExactos;

  /// Edredones y cobijas (se cotizan por pieza).
  final int piezasVoluminosas;

  /// Total de prendas contadas.
  final int prendas;

  /// Indica si está vacío.
  bool get vacio => prendas == 0;

  /// Equivale a cuántas cargas de una lavadora doméstica (con un decimal).
  double get cargasDomesticas => kilos == 0 ? 0 : (kilos / kgPorCargaDomestica * 10).ceil() / 10;
}

/// Suma los pesos. Las cantidades negativas o claves desconocidas se ignoran.
ResultadoCarga calcularCarga(Map<String, int> cantidades) {
  var kg = 0.0;
  var voluminosas = 0;
  var prendas = 0;
  for (final p in prendasCalculadora) {
    final n = cantidades[p.clave] ?? 0;
    if (n <= 0) continue;
    prendas += n;
    if (p.voluminosa) {
      voluminosas += n;
    } else {
      kg += p.pesoKg * n;
    }
  }
  final exactos = double.parse(kg.toStringAsFixed(2));
  final redondeados = exactos == 0 ? 0.0 : (exactos * 2).ceil() / 2;
  return ResultadoCarga(
    kilos: redondeados,
    kilosExactos: exactos,
    piezasVoluminosas: voluminosas,
    prendas: prendas,
  );
}

/// Precio orientativo: kilos × precio por kilo + piezas voluminosas × precio
/// por pieza. Devuelve null si falta algún precio que se necesite.
double? precioEstimadoCarga(ResultadoCarga r, {double? precioKg, double? precioPieza}) {
  if (r.vacio) return 0;
  var total = 0.0;
  if (r.kilos > 0) {
    if (precioKg == null) return null;
    total += r.kilos * precioKg;
  }
  if (r.piezasVoluminosas > 0) {
    if (precioPieza == null) return null;
    total += r.piezasVoluminosas * precioPieza;
  }
  return double.parse(total.toStringAsFixed(2));
}

/// Consejos de cuidado de la ropa. Cambian cada día.
const consejosLavado = <String>[
  'Voltea los jeans al revés antes de lavarlos: conservan el color por más tiempo.',
  'Separa la ropa blanca de la de color para que no se manche.',
  'Revisa los bolsillos: un pañuelo desechable puede llenar toda la carga de pelusa.',
  'Cierra cierres y broches para que no se atoren en otras prendas.',
  'Las toallas quedan más suaves si no se usa demasiado detergente.',
  'Lava la ropa de bebé aparte y con detergente suave.',
  'Las manchas salen mejor si se tratan pronto, antes de que se sequen.',
  'Desabotona las camisas: así se arrugan menos y los ojales duran más.',
  'Los suéteres de lana se secan mejor extendidos, no colgados.',
  'Lavar las sábanas cada semana ayuda a reducir ácaros y alergias.',
  'La etiqueta de cada prenda indica la temperatura máxima de lavado.',
  'Si tienes edredones, mándalos aparte: se lavan por pieza y quedan más esponjosos.',
  'Agenda tu recolección con un día de anticipación para tener tu ropa a tiempo.',
  'Puedes seguir al repartidor en el mapa cuando va en camino.',
];

/// Consejo del día (el mismo durante todo el día, cambia a medianoche).
String consejoDelDia(DateTime fecha, {int desfase = 0}) {
  final dia = DateTime.utc(fecha.year, fecha.month, fecha.day).difference(DateTime.utc(2024)).inDays;
  final i = (dia + desfase) % consejosLavado.length;
  return consejosLavado[i < 0 ? i + consejosLavado.length : i];
}
