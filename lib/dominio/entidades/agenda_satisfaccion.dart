import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Pedido dentro de un día de la agenda de entregas.
class PedidoAgenda {
  /// Crea una instancia de [PedidoAgenda].
  const PedidoAgenda({
    required this.id,
    required this.numero,
    required this.estado,
    required this.prioridad,
    required this.cliente,
    required this.horas,
    this.empleado,
    this.empleadoId,
  });

  /// Identificador.
  final String id;
  /// Número.
  final int numero;
  /// Estado.
  final EstadoPedido estado;
  /// Prioridad.
  final Prioridad prioridad;
  /// Cliente.
  final String cliente;
  /// Empleado.
  final String? empleado;
  /// Identificador de empleado.
  final String? empleadoId;
  /// Horas.
  final double horas;

  /// Crea una instancia de [PedidoAgenda] a partir de un mapa (fila de Supabase).
  factory PedidoAgenda.desdeMapa(Map<String, dynamic> m) => PedidoAgenda(
        id: Json.texto(m['id']),
        numero: Json.entero(m['numero']),
        estado: EstadoPedido.desde(m['estado'] as String?),
        prioridad: Prioridad.desde(m['prioridad'] as String?),
        cliente: Json.texto(m['cliente']),
        empleado: Json.textoN(Json.texto(m['empleado']).trim()),
        horas: Json.dbl(m['horas']),
        empleadoId: Json.textoN(m['empleado_id']),
      );
}

/// Qué tan ocupado está un día de la agenda frente a la capacidad de la lavandería.
enum NivelCarga {
  /// Sin pedidos programados ese día.
  libre,
  /// Carga dentro de la capacidad diaria.
  normal,
  /// Cerca del límite de capacidad.
  alta,
  /// Más pedidos que la capacidad diaria.
  excedida,
  /// No hay capacidad configurada para comparar.
  desconocida,
}

/// Un día de la agenda de entregas con su carga estimada y los pedidos que vencen.
class DiaAgenda {
  /// Crea una instancia de [DiaAgenda].
  const DiaAgenda({required this.fecha, required this.horas, required this.pedidos, this.horasSinDato = 0});
  /// Fecha.
  final DateTime fecha;
  /// Horas.
  final double horas;
  /// Horas sin dato.
  final int horasSinDato;
  /// Pedidos.
  final List<PedidoAgenda> pedidos;

  /// Proporción de la capacidad diaria ocupada (null si no hay capacidad configurada).
  double? ocupacion(double? capacidad) => (capacidad == null || capacidad <= 0) ? null : horas / capacidad;

  /// Nivel de carga del día comparado con la [capacidad] diaria.
  NivelCarga carga(double? capacidad) {
    final o = ocupacion(capacidad);
    if (o == null) return NivelCarga.desconocida;
    if (pedidos.isEmpty) return NivelCarga.libre;
    if (o <= 0.8) return NivelCarga.normal;
    if (o <= 1.0) return NivelCarga.alta;
    return NivelCarga.excedida;
  }

  /// Crea una instancia de [DiaAgenda] a partir de un mapa (fila de Supabase).
  factory DiaAgenda.desdeMapa(Map<String, dynamic> m) => DiaAgenda(
        fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
        horas: Json.dbl(m['horas']),
        horasSinDato: Json.entero(m['horas_sin_dato']),
        pedidos: Json.lista(m['pedidos']).map(PedidoAgenda.desdeMapa).toList(),
      );
}

/// Agenda de entregas de los próximos días para el personal.
class Agenda {
  /// Crea una instancia de [Agenda].
  const Agenda({required this.dias, this.capacidadDiaria});
  /// Capacidad diaria.
  final double? capacidadDiaria;
  /// Días.
  final List<DiaAgenda> dias;

  /// Crea una instancia de [Agenda] a partir de un mapa (fila de Supabase).
  factory Agenda.desdeMapa(Map<String, dynamic> m) => Agenda(
        capacidadDiaria: Json.dblN(m['capacidad_diaria']),
        dias: Json.lista(m['dias']).map(DiaAgenda.desdeMapa).toList(),
      );
}

/// Comentario que dejó un cliente al calificar un pedido.
class ComentarioCliente {
  /// Crea una instancia de [ComentarioCliente].
  const ComentarioCliente({required this.numero, required this.cliente, required this.estrellas, required this.comentario, required this.fecha});
  /// Número.
  final int numero;
  /// Cliente.
  final String cliente;
  /// Estrellas.
  final int estrellas;
  /// Comentario.
  final String comentario;
  /// Fecha.
  final DateTime fecha;
}

/// Resumen de satisfacción: promedio de estrellas, distribución y comentarios recientes.
class Satisfaccion {
  /// Crea una instancia de [Satisfaccion].
  const Satisfaccion({
    required this.total,
    required this.distribucion,
    this.promedio,
    this.sinCalificar = 0,
    this.comentarios = const [],
  });

  /// Total.
  final int total;
  /// Promedio.
  final double? promedio;

  /// estrellas (1..5) → cantidad
  final Map<int, int> distribucion;
  /// Sin calificar.
  final int sinCalificar;
  /// Comentarios.
  final List<ComentarioCliente> comentarios;

  /// Porcentaje de calificaciones de 4 y 5 estrellas.
  double? get porcentajeSatisfechos =>
      total == 0 ? null : ((distribucion[4] ?? 0) + (distribucion[5] ?? 0)) / total;

  /// Crea una instancia de [Satisfaccion] a partir de un mapa (fila de Supabase).
  factory Satisfaccion.desdeMapa(Map<String, dynamic> m) {
    final d = Json.mapa(m['distribucion']) ?? const {};
    return Satisfaccion(
      total: Json.entero(m['total']),
      promedio: Json.dblN(m['promedio']),
      distribucion: {for (var i = 1; i <= 5; i++) i: Json.entero(d['$i'])},
      sinCalificar: Json.entero(m['entregados_sin_calificar']),
      comentarios: [
        for (final c in Json.lista(m['comentarios']))
          ComentarioCliente(
            numero: Json.entero(c['numero']),
            cliente: Json.texto(c['cliente']),
            estrellas: Json.entero(c['estrellas']),
            comentario: Json.texto(c['comentario']),
            fecha: Json.fecha(c['fecha']) ?? DateTime.now(),
          ),
      ],
    );
  }
}
