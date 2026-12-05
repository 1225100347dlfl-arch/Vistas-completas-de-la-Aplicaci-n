import 'nivel_rol.dart';

/// Estados de un pedido. Son los mismos valores de la columna pedidos.estado
/// y las transiciones replican public.transicion_valida() de la base de datos.
///
///   borrador → recibido → en_revision → cotizado → confirmado
///            → en_produccion → listo → entregado
///   cotizado → en_revision            (el cliente rechaza la cotización)
///   (no final) → cancelado            (cliente hasta "cotizado"; administración siempre)
///
/// A domicilio se agregan los tramos de ruta:
///   recibido   → en_recoleccion → en_revision   (se pesa en sucursal y se cotiza)
///   confirmado → en_recoleccion → en_produccion (ya se había cotizado)
///   listo      → en_camino      → entregado
enum EstadoPedido {
  borrador('borrador', 'Borrador'),
  recibido('recibido', 'Pedido recibido'),
  enRevision('en_revision', 'En revisión'),
  cotizado('cotizado', 'Cotización enviada'),
  confirmado('confirmado', 'Cotización aceptada'),
  enRecoleccion('en_recoleccion', 'Recolección en curso'),
  enProduccion('en_produccion', 'En producción'),
  listo('listo', 'Listo para entregar'),
  enCamino('en_camino', 'En camino'),
  entregado('entregado', 'Entregado'),
  cancelado('cancelado', 'Cancelado');

  const EstadoPedido(this.valor, this.etiqueta);

  final String valor;
  final String etiqueta;

  static EstadoPedido desde(String? valor) =>
      EstadoPedido.values.firstWhere((e) => e.valor == valor, orElse: () => EstadoPedido.borrador);

  bool get esFinal => this == entregado || this == cancelado;

  /// Activo = enviado y todavía no terminado.
  bool get activo => !esFinal && this != borrador;

  /// El repartidor va en camino (recoger o entregar): se comparte ubicación.
  bool get enRuta => this == enRecoleccion || this == enCamino;

  /// Etapas que muestra la línea de progreso en sucursal.
  static const List<EstadoPedido> etapas = [
    recibido,
    enRevision,
    cotizado,
    confirmado,
    enProduccion,
    listo,
    entregado,
  ];

  /// A domicilio, recogiendo antes de cotizar (el caso normal: se pesa la ropa).
  static const List<EstadoPedido> etapasDomicilio = [
    recibido,
    enRecoleccion,
    enRevision,
    cotizado,
    confirmado,
    enProduccion,
    listo,
    enCamino,
    entregado,
  ];

  /// A domicilio, cuando la cotización se aceptó antes de recoger.
  static const List<EstadoPedido> etapasDomicilioCotizado = [
    recibido,
    enRevision,
    cotizado,
    confirmado,
    enRecoleccion,
    enProduccion,
    listo,
    enCamino,
    entregado,
  ];

  static List<EstadoPedido> etapasPara({required bool aDomicilio, bool cotizadoAntesDeRecoger = false}) {
    if (!aDomicilio) return etapas;
    return cotizadoAntesDeRecoger ? etapasDomicilioCotizado : etapasDomicilio;
  }

  /// Posición en la línea de progreso de sucursal; -1 si no aparece.
  int get indiceEtapa => etapas.indexOf(this);

  /// Siguiente etapa del flujo normal, o null.
  EstadoPedido? get siguienteEtapa {
    final i = indiceEtapa;
    if (i < 0 || i + 1 >= etapas.length) return null;
    return etapas[i + 1];
  }

  static final Set<(EstadoPedido, EstadoPedido)> _transiciones = {
    (borrador, recibido),
    (recibido, enRevision),
    (enRevision, cotizado),
    (cotizado, confirmado),
    (cotizado, enRevision),
    (confirmado, enProduccion),
    (enProduccion, listo),
    (listo, entregado),
    (recibido, enRecoleccion),
    (enRecoleccion, enRevision),
    (enRecoleccion, enProduccion),
    (confirmado, enRecoleccion),
    (listo, enCamino),
    (enCamino, entregado),
  };

  bool puedePasarA(EstadoPedido nuevo) =>
      _transiciones.contains((this, nuevo)) || (nuevo == cancelado && !esFinal);

  /// El cliente solo cancela antes de aceptar la cotización.
  bool get clientePuedeCancelar =>
      this == borrador || this == recibido || this == enRevision || this == cotizado;

  /// Cambio manual que puede hacer el personal desde el detalle
  /// (los demás cambios los provocan las cotizaciones o el cliente).
  EstadoPedido? get avanceManual => switch (this) {
        recibido => enRevision,
        confirmado => enProduccion,
        enProduccion => listo,
        listo => entregado,
        _ => null,
      };

  String get textoAvance => switch (this) {
        recibido => 'Iniciar revisión',
        confirmado => 'Iniciar producción',
        enProduccion => 'Marcar como listo',
        listo => 'Marcar como entregado',
        _ => '',
      };

  /// Cambios que se ofrecen en la interfaz según quién mira. Replica las
  /// reglas de public.cambiar_estado_pedido(); la base valida de nuevo.
  List<EstadoPedido> avancesPara(
    NivelRol nivel, {
    required bool aDomicilio,
    required bool tieneRepartidor,
    required bool cotizacionAceptada,
  }) {
    final ruta = <EstadoPedido>[
      if (aDomicilio && tieneRepartidor && (this == recibido || this == confirmado)) enRecoleccion,
      if (this == enRecoleccion) cotizacionAceptada ? enProduccion : enRevision,
      if (aDomicilio && tieneRepartidor && this == listo) enCamino,
      if (this == enCamino) entregado,
    ];
    if (nivel == NivelRol.repartidor) return ruta;
    if (!nivel.esPersonal) return const [];
    final sucursal = <EstadoPedido>[
      if (this == recibido) enRevision,
      if (this == confirmado) enProduccion,
      if (this == enProduccion) listo,
      if (this == listo && !(aDomicilio && tieneRepartidor)) entregado,
    ];
    return [...sucursal, ...ruta.where((e) => !sucursal.contains(e))];
  }

  /// Texto del botón para pasar de este estado a [destino].
  String textoHacia(EstadoPedido destino) => switch ((this, destino)) {
        (_, enRecoleccion) => 'Iniciar recolección',
        (enRecoleccion, enRevision) => 'Entregué la ropa en sucursal',
        (enRecoleccion, enProduccion) => 'Entregué la ropa en sucursal',
        (_, enCamino) => 'Salir a entregar',
        (enCamino, entregado) => 'Confirmar entrega',
        (recibido, enRevision) => 'Iniciar revisión',
        (_, enProduccion) => 'Iniciar producción',
        (_, listo) => 'Marcar como listo',
        (_, entregado) => 'Marcar como entregado',
        _ => destino.etiqueta,
      };

  /// ¿Quién puede cancelar en este estado?
  bool puedeCancelar(NivelRol nivel, {required bool esDueno}) {
    if (esFinal) return false;
    if (nivel == NivelRol.administrador) return true;
    return nivel == NivelRol.cliente && esDueno && clientePuedeCancelar;
  }
}

/// Estado de una cotización: pendiente, aceptada o rechazada.
enum EstadoCotizacion {
  enviada('enviada', 'Pendiente de respuesta'),
  aceptada('aceptada', 'Aceptada'),
  rechazada('rechazada', 'Rechazada'),
  reemplazada('reemplazada', 'Reemplazada por otra versión'),
  anulada('anulada', 'Anulada');

  const EstadoCotizacion(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static EstadoCotizacion desde(String? v) =>
      EstadoCotizacion.values.firstWhere((e) => e.valor == v, orElse: () => EstadoCotizacion.enviada);

  bool get vigente => this == enviada;
}

/// Prioridad de un pedido para producción: normal, alta o urgente.
enum Prioridad {
  normal('normal', 'Normal'),
  media('media', 'Media'),
  alta('alta', 'Alta'),
  urgente('urgente', 'Urgente');

  const Prioridad(this.valor, this.etiqueta);
  final String valor;
  final String etiqueta;

  static Prioridad desde(String? v) =>
      Prioridad.values.firstWhere((e) => e.valor == v, orElse: () => Prioridad.normal);
}
