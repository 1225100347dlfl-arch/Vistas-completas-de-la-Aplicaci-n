import '../../core/formato.dart';

/// Un método de pago del catálogo (tabla metodos_pago).
class MetodoPago {
  const MetodoPago({
    required this.clave,
    required this.nombre,
    this.descripcion = '',
    this.requiereReferencia = false,
    this.enLinea = false,
    this.activo = true,
    this.orden = 0,
  });

  /// efectivo, tarjeta_entrega, transferencia, pago_en_linea...
  final String clave;
  final String nombre;
  final String descripcion;

  /// true = el cliente informa una referencia (transferencia) y el personal la verifica.
  final bool requiereReferencia;

  /// true = requiere un procesador de pagos real; no se activa sin integración.
  final bool enLinea;
  final bool activo;
  final int orden;

  /// Se paga al recibir el pedido y lo registra el personal.
  bool get seCobraAlEntregar => !requiereReferencia && !enLinea;

  factory MetodoPago.desdeMapa(Map<String, dynamic> m) => MetodoPago(
        clave: Json.texto(m['clave']),
        nombre: Json.texto(m['nombre']),
        descripcion: Json.texto(m['descripcion']),
        requiereReferencia: m['requiere_referencia'] == true,
        enLinea: m['en_linea'] == true,
        activo: m['activo'] != false,
        orden: Json.entero(m['orden']),
      );

  /// Nombre legible cuando solo se conoce la clave.
  static String nombreDe(String? clave) => switch (clave) {
        'efectivo' => 'Efectivo al entregar',
        'tarjeta_entrega' => 'Tarjeta al entregar',
        'transferencia' => 'Transferencia SPEI',
        'pago_en_linea' => 'PayPal',
        null => '—',
        _ => clave,
      };
}

/// Estado de un pago: informado por el cliente, confirmado por el personal o rechazado.
enum EstadoPago {
  pendiente('pendiente', 'Por verificar'),
  confirmado('confirmado', 'Confirmado'),
  rechazado('rechazado', 'Rechazado'),
  fallido('fallido', 'Fallido'),
  reembolsado('reembolsado', 'Reembolsado');

  const EstadoPago(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static EstadoPago desde(String? v) =>
      EstadoPago.values.firstWhere((e) => e.valor == v, orElse: () => EstadoPago.pendiente);
}

/// Pago de un pedido con su método, monto, referencia, comprobante y estado.
class Pago {
  const Pago({
    required this.id,
    required this.pedidoId,
    required this.monto,
    required this.estado,
    required this.fechaCreacion,
    this.metodo,
    this.referencia,
    this.fechaConfirmacion,
    this.motivoRechazo,
    this.numeroPedido,
    this.comprobanteRuta,
  });

  final String id;
  final String pedidoId;
  final double monto;
  final EstadoPago estado;
  final String? metodo;
  final String? referencia;
  final DateTime fechaCreacion;
  final DateTime? fechaConfirmacion;
  final String? motivoRechazo;
  final int? numeroPedido;

  /// Captura de la transferencia que adjuntó el cliente (bucket "evidencias").
  final String? comprobanteRuta;

  factory Pago.desdeMapa(Map<String, dynamic> m) {
    final pedido = Json.mapa(m['pedido']);
    return Pago(
      id: Json.texto(m['id']),
      pedidoId: Json.texto(m['pedido_id']),
      monto: Json.dbl(m['monto']),
      estado: EstadoPago.desde(m['estado'] as String?),
      metodo: Json.textoN(m['metodo']),
      referencia: Json.textoN(m['referencia']),
      fechaCreacion: Json.fecha(m['fecha_creacion']) ?? DateTime.now(),
      fechaConfirmacion: Json.fecha(m['fecha_confirmacion']),
      motivoRechazo: Json.textoN(m['motivo_rechazo']),
      numeroPedido: pedido == null ? null : Json.entero(pedido['numero_pedido']),
      comprobanteRuta: Json.textoN(m['comprobante_ruta']),
    );
  }
}

/// Situación de cobro de un pedido. Solo cuentan los pagos CONFIRMADOS.
enum EstadoCobro {
  noAplica('Sin total aprobado'),
  sinPagar('Pendiente de pago'),
  porVerificar('Pago por verificar'),
  parcial('Pago parcial'),
  pagado('Pagado');

  const EstadoCobro(this.etiqueta);
  final String etiqueta;

  static EstadoCobro calcular({required double total, required List<Pago> pagos}) {
    if (total <= 0) return EstadoCobro.noAplica;
    final pagado = totalConfirmado(pagos);
    if (pagado >= total - 0.005) return EstadoCobro.pagado;
    if (pagos.any((p) => p.estado == EstadoPago.pendiente)) return EstadoCobro.porVerificar;
    if (pagado > 0) return EstadoCobro.parcial;
    return EstadoCobro.sinPagar;
  }

  static double totalConfirmado(List<Pago> pagos) =>
      pagos.where((p) => p.estado == EstadoPago.confirmado).fold(0.0, (a, p) => a + p.monto);
}

/// Datos bancarios del negocio que el cliente copia para pagar por transferencia SPEI.
class DatosTransferencia {
  const DatosTransferencia({this.banco = '', this.clabe = '', this.titular = ''});
  final String banco;
  final String clabe;
  final String titular;

  bool get completos => banco.trim().isNotEmpty && clabe.trim().length == 18 && titular.trim().isNotEmpty;

  factory DatosTransferencia.desdeMapa(Map<String, dynamic>? m) => DatosTransferencia(
        banco: Json.texto(m?['banco']),
        clabe: Json.texto(m?['clabe']),
        titular: Json.texto(m?['titular']),
      );

  Map<String, dynamic> aMapa() => {'banco': banco.trim(), 'clabe': clabe.trim(), 'titular': titular.trim()};
}
