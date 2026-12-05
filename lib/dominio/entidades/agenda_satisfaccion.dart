import '../../core/formato.dart';
import '../reglas/estados_pedido.dart';

/// Pedido dentro de un día de la agenda de entregas.
class PedidoAgenda {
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

  final String id;
  final int numero;
  final EstadoPedido estado;
  final Prioridad prioridad;
  final String cliente;
  final String? empleado;
  final String? empleadoId;
  final double horas;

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
enum NivelCarga { libre, normal, alta, excedida, desconocida }

/// Un día de la agenda de entregas con su carga estimada y los pedidos que vencen.
class DiaAgenda {
  const DiaAgenda({required this.fecha, required this.horas, required this.pedidos, this.horasSinDato = 0});
  final DateTime fecha;
  final double horas;
  final int horasSinDato;
  final List<PedidoAgenda> pedidos;

  /// Proporción de la capacidad diaria ocupada (null si no hay capacidad configurada).
  double? ocupacion(double? capacidad) => (capacidad == null || capacidad <= 0) ? null : horas / capacidad;

  NivelCarga carga(double? capacidad) {
    final o = ocupacion(capacidad);
    if (o == null) return NivelCarga.desconocida;
    if (pedidos.isEmpty) return NivelCarga.libre;
    if (o <= 0.8) return NivelCarga.normal;
    if (o <= 1.0) return NivelCarga.alta;
    return NivelCarga.excedida;
  }

  factory DiaAgenda.desdeMapa(Map<String, dynamic> m) => DiaAgenda(
        fecha: Json.fecha(m['fecha']) ?? DateTime.now(),
        horas: Json.dbl(m['horas']),
        horasSinDato: Json.entero(m['horas_sin_dato']),
        pedidos: Json.lista(m['pedidos']).map(PedidoAgenda.desdeMapa).toList(),
      );
}

/// Agenda de entregas de los próximos días para el personal.
class Agenda {
  const Agenda({required this.dias, this.capacidadDiaria});
  final double? capacidadDiaria;
  final List<DiaAgenda> dias;

  factory Agenda.desdeMapa(Map<String, dynamic> m) => Agenda(
        capacidadDiaria: Json.dblN(m['capacidad_diaria']),
        dias: Json.lista(m['dias']).map(DiaAgenda.desdeMapa).toList(),
      );
}

/// Comentario que dejó un cliente al calificar un pedido.
class ComentarioCliente {
  const ComentarioCliente({required this.numero, required this.cliente, required this.estrellas, required this.comentario, required this.fecha});
  final int numero;
  final String cliente;
  final int estrellas;
  final String comentario;
  final DateTime fecha;
}

/// Resumen de satisfacción: promedio de estrellas, distribución y comentarios recientes.
class Satisfaccion {
  const Satisfaccion({
    required this.total,
    required this.distribucion,
    this.promedio,
    this.sinCalificar = 0,
    this.comentarios = const [],
  });

  final int total;
  final double? promedio;

  /// estrellas (1..5) → cantidad
  final Map<int, int> distribucion;
  final int sinCalificar;
  final List<ComentarioCliente> comentarios;

  /// Porcentaje de calificaciones de 4 y 5 estrellas.
  double? get porcentajeSatisfechos =>
      total == 0 ? null : ((distribucion[4] ?? 0) + (distribucion[5] ?? 0)) / total;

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
