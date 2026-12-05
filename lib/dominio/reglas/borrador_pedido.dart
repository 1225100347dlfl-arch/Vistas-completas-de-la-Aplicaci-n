import '../entidades/direccion.dart';
import '../entidades/servicio.dart';

/// Una línea del pedido mientras se está armando en el asistente.
class LineaBorrador {
  /// Crea una instancia de [LineaBorrador].
  const LineaBorrador({
    required this.servicio,
    required this.cantidad,
    this.idServidor,
    this.tamano,
    this.material,
    this.acabado,
    this.especificaciones,
  });

  /// id de detalles_pedido si ya se guardó; null si es nueva.
  final String? idServidor;
  /// Servicio.
  final Servicio servicio;
  /// Cantidad.
  final double cantidad;
  /// Tamaño.
  final String? tamano;
  /// Material.
  final String? material;
  /// Acabado.
  final String? acabado;
  /// Especificaciones.
  final String? especificaciones;

  /// Devuelve una copia de la línea con los campos indicados cambiados.
  LineaBorrador copiarCon({
    String? idServidor,
    Servicio? servicio,
    double? cantidad,
    String? tamano,
    String? material,
    String? acabado,
    String? especificaciones,
  }) =>
      LineaBorrador(
        idServidor: idServidor ?? this.idServidor,
        servicio: servicio ?? this.servicio,
        cantidad: cantidad ?? this.cantidad,
        tamano: tamano ?? this.tamano,
        material: material ?? this.material,
        acabado: acabado ?? this.acabado,
        especificaciones: especificaciones ?? this.especificaciones,
      );

  /// Convierte el objeto en un mapa para guardarlo en Supabase.
  Map<String, dynamic> aMapa(String pedidoId) => {
        'pedido_id': pedidoId,
        'servicio_id': servicio.id,
        'cantidad': cantidad,
        'tamano': _limpio(tamano),
        'material': _limpio(material),
        'acabado': _limpio(acabado),
        'especificaciones': _limpio(especificaciones),
      };

  /// Datos de la línea en el formato que espera la función SQL de estimación.
  Map<String, dynamic> aMapaEstimador() => {'servicio_id': servicio.id, 'cantidad': cantidad};

  static String? _limpio(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
}

/// Gravedad de un aviso del asistente de pedidos.
enum NivelAviso {
  /// Impide continuar hasta corregirlo.
  error,
  /// Se puede continuar, pero conviene revisarlo.
  advertencia,
  /// Sugerencia para mejorar el pedido.
  consejo,
}

/// Aviso que muestra el asistente de pedidos mientras el cliente llena los pasos.
class AvisoAsistente {
  /// Crea una instancia de [AvisoAsistente].
  const AvisoAsistente(this.nivel, this.mensaje);
  /// Nivel.
  final NivelAviso nivel;
  /// Mensaje.
  final String mensaje;

  /// Indica si está bloquea.
  bool get bloquea => nivel == NivelAviso.error;
}

/// Reglas del asistente de creación de pedidos. Detectan pedidos incompletos
/// ANTES de enviarlos. La base de datos vuelve a validar todo al enviar.
class ValidadorPedido {
  const ValidadorPedido._();

  /// Avisos del paso 1 del asistente (fecha, hora y dirección).
  static List<AvisoAsistente> paso1({
    required bool requiereEntrega,
    required Direccion? direccion,
    required DateTime? fechaDeseada,
    required DateTime hoy,
    DateTime? fechaEstimada,
    DateTime? fechaRecoleccion,
  }) {
    final avisos = <AvisoAsistente>[];
    final soloHoy = DateTime(hoy.year, hoy.month, hoy.day);
    if (requiereEntrega && direccion == null) {
      avisos.add(const AvisoAsistente(NivelAviso.error, 'Elige o agrega la dirección de recolección y entrega.'));
    }
    if (requiereEntrega) {
      avisos.addAll(recoleccion(fechaRecoleccion: fechaRecoleccion, fechaDeseada: fechaDeseada, ahora: hoy));
      if (direccion != null && !direccion.tieneUbicacion) {
        avisos.add(const AvisoAsistente(NivelAviso.consejo,
            'Marca tu dirección en el mapa (Perfil > Direcciones) para que el repartidor llegue más fácil.'));
      }
    }
    if (fechaDeseada != null && fechaDeseada.isBefore(soloHoy)) {
      avisos.add(const AvisoAsistente(NivelAviso.error, 'La fecha deseada no puede estar en el pasado.'));
    }
    if (fechaDeseada != null && fechaEstimada != null && fechaDeseada.isBefore(fechaEstimada)) {
      avisos.add(AvisoAsistente(
        NivelAviso.advertencia,
        'Pides la entrega antes de la fecha estimada. La confirmaremos al revisar tu pedido.',
      ));
    }
    if (fechaDeseada == null) {
      avisos.add(const AvisoAsistente(
          NivelAviso.consejo, 'Si necesitas tu pedido para un día específico, indica la fecha deseada.'));
    }
    return avisos;
  }

  /// Mismas reglas que privado.preparar_envio(): al menos 30 minutos
  /// después de ahora, máximo 60 días, y antes de la entrega deseada.
  static List<AvisoAsistente> recoleccion({
    required DateTime? fechaRecoleccion,
    required DateTime? fechaDeseada,
    required DateTime ahora,
  }) {
    if (fechaRecoleccion == null) {
      return const [AvisoAsistente(NivelAviso.error, 'Elige la fecha y hora de recolección.')];
    }
    final avisos = <AvisoAsistente>[];
    if (fechaRecoleccion.isBefore(ahora.add(const Duration(minutes: 30)))) {
      avisos.add(const AvisoAsistente(
          NivelAviso.error, 'La recolección debe programarse al menos 30 minutos después de ahora.'));
    } else if (fechaRecoleccion.isAfter(ahora.add(const Duration(days: 60)))) {
      avisos.add(const AvisoAsistente(NivelAviso.error, 'La recolección no puede programarse a más de 60 días.'));
    }
    if (fechaDeseada != null) {
      final diaRecoleccion = DateTime(fechaRecoleccion.year, fechaRecoleccion.month, fechaRecoleccion.day);
      if (fechaDeseada.isBefore(diaRecoleccion)) {
        avisos.add(const AvisoAsistente(NivelAviso.error, 'La entrega deseada no puede ser antes de la recolección.'));
      }
    }
    return avisos;
  }

  /// Avisos del paso 2 del asistente (servicios y cantidades).
  static List<AvisoAsistente> paso2(List<LineaBorrador> lineas) {
    final avisos = <AvisoAsistente>[];
    if (lineas.isEmpty) {
      avisos.add(const AvisoAsistente(NivelAviso.error, 'Agrega al menos un servicio.'));
      return avisos;
    }
    for (final l in lineas) {
      if (!l.servicio.activo) {
        avisos.add(AvisoAsistente(NivelAviso.error, '"${l.servicio.nombre}" ya no está disponible. Quítalo.'));
      }
      if (l.cantidad <= 0 || l.cantidad > 10000) {
        avisos.add(AvisoAsistente(NivelAviso.error, 'Revisa la cantidad de "${l.servicio.nombre}".'));
      }
      if ((l.material ?? '').trim().isEmpty) {
        avisos.add(AvisoAsistente(NivelAviso.consejo,
            'Indica el material o tipo de tela de "${l.servicio.nombre}" para cuidarla mejor.'));
      }
    }
    final ids = lineas.map((l) => '${l.servicio.id}|${l.tamano}|${l.material}|${l.acabado}').toList();
    if (ids.toSet().length != ids.length) {
      avisos.add(const AvisoAsistente(NivelAviso.advertencia,
          'Tienes servicios repetidos con las mismas características. ¿Quieres unirlos en una sola línea?'));
    }
    return avisos;
  }

  /// Avisos del paso 3 del asistente (archivos y especificaciones).
  static List<AvisoAsistente> paso3({required int archivos, required List<LineaBorrador> lineas}) {
    if (archivos == 0 && lineas.any((l) => (l.especificaciones ?? '').toLowerCase().contains('mancha'))) {
      return const [
        AvisoAsistente(NivelAviso.consejo, 'Mencionas manchas: una foto nos ayuda a cotizar con precisión.')
      ];
    }
    return const [];
  }

  /// Todos los errores que impiden enviar.
  static List<AvisoAsistente> errores({
    required bool requiereEntrega,
    required Direccion? direccion,
    required DateTime? fechaDeseada,
    required DateTime hoy,
    required List<LineaBorrador> lineas,
    DateTime? fechaRecoleccion,
  }) =>
      [
        ...paso1(
            requiereEntrega: requiereEntrega,
            direccion: direccion,
            fechaDeseada: fechaDeseada,
            hoy: hoy,
            fechaRecoleccion: fechaRecoleccion),
        ...paso2(lineas),
      ].where((a) => a.bloquea).toList();
}

/// Precio estimado = suma de cantidad × precio de referencia. Es null si
/// algún servicio se cotiza a la medida (igual que en la base de datos).
double? precioEstimado(List<LineaBorrador> lineas) {
  if (lineas.isEmpty) return null;
  var total = 0.0;
  for (final l in lineas) {
    final p = l.servicio.precioReferencia;
    if (p == null) return null;
    total += l.cantidad * p;
  }
  return (total * 100).roundToDouble() / 100;
}
