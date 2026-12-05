import 'package:intl/intl.dart';

/// Formatos de fechas, dinero y cantidades en español de México.
class Formato {
  const Formato._();

  static final NumberFormat _dinero = NumberFormat.currency(locale: 'es_MX', symbol: r'$');
  static final DateFormat _fecha = DateFormat("d 'de' MMM yyyy", 'es_MX');
  static final DateFormat _fechaCorta = DateFormat('dd/MM/yyyy', 'es_MX');
  static final DateFormat _fechaHora = DateFormat('d MMM yyyy, HH:mm', 'es_MX');
  static final DateFormat _diaSemana = DateFormat("EEEE d 'de' MMMM", 'es_MX');
  static final DateFormat _iso = DateFormat('yyyy-MM-dd');

  /// Cantidad en pesos mexicanos (por ejemplo, "\$1,250.00"), o "—" si es `null`.
  static String dinero(num? valor) => valor == null ? '—' : _dinero.format(valor);
  /// Fecha larga en español, o "—".
  static String fecha(DateTime? f) => f == null ? '—' : _fecha.format(f.toLocal());
  /// Fecha corta (día y mes), o "—".
  static String fechaCorta(DateTime? f) => f == null ? '—' : _fechaCorta.format(f.toLocal());
  /// Fecha con hora, o "—".
  static String fechaHora(DateTime? f) => f == null ? '—' : _fechaHora.format(f.toLocal());
  /// Nombre del día de la semana, o "—".
  static String diaSemana(DateTime? f) => f == null ? '—' : _diaSemana.format(f.toLocal());

  /// Fecha para columnas DATE de PostgreSQL.
  static String fechaIso(DateTime f) => _iso.format(f);

  /// 6.0 -> "6"   2.5 -> "2.5"
  static String cantidad(num valor) {
    final d = valor.toDouble();
    return d == d.roundToDouble() ? d.toInt().toString() : d.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
  }

  /// Tamaño legible de un archivo (KB o MB).
  static String tamanoArchivo(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// "hace 5 min", "hace 2 h", "ayer", o la fecha.
  static String relativo(DateTime f, {DateTime? ahora}) {
    final ref = ahora ?? DateTime.now();
    final d = ref.difference(f.toLocal());
    if (d.inSeconds < 60) return 'hace un momento';
    if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
    if (d.inHours < 24) return 'hace ${d.inHours} h';
    if (d.inDays == 1) return 'ayer';
    if (d.inDays < 7) return 'hace ${d.inDays} días';
    return fecha(f);
  }

  /// Folio del pedido con el formato "#123".
  static String numeroPedido(int numero) => '#$numero';
}

/// Lectura segura de valores JSON que vienen de PostgREST.
class Json {
  const Json._();

  /// Convierte un valor del JSON a `double`, o [porDefecto] si no se puede.
  static double dbl(Object? v, [double porDefecto = 0]) =>
      v == null ? porDefecto : (v is num ? v.toDouble() : double.tryParse(v.toString()) ?? porDefecto);

  /// Convierte un valor del JSON a `double`, o `null`.
  static double? dblN(Object? v) =>
      v == null ? null : (v is num ? v.toDouble() : double.tryParse(v.toString()));

  /// Convierte un valor del JSON a `int`, o [porDefecto].
  static int entero(Object? v, [int porDefecto = 0]) =>
      v == null ? porDefecto : (v is num ? v.toInt() : int.tryParse(v.toString()) ?? porDefecto);

  /// Convierte un texto ISO 8601 a fecha, o `null`.
  static DateTime? fecha(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

  /// Convierte un valor a texto, o [porDefecto] si es `null`.
  static String texto(Object? v, [String porDefecto = '']) => v?.toString() ?? porDefecto;

  /// Convierte un valor a texto sin espacios sobrantes, o `null` si queda vacío.
  static String? textoN(Object? v) {
    final s = v?.toString();
    return (s == null || s.isEmpty) ? null : s;
  }

  /// Convierte un valor del JSON a mapa, o `null`.
  static Map<String, dynamic>? mapa(Object? v) {
    if (v is Map<String, dynamic>) return v;
    if (v is Map) return Map<String, dynamic>.from(v);
    if (v is List && v.isNotEmpty) return mapa(v.first);
    return null;
  }

  /// Convierte un valor del JSON a una lista de mapas (vacía si no es lista).
  static List<Map<String, dynamic>> lista(Object? v) {
    if (v is! List) return const [];
    return v.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }
}
