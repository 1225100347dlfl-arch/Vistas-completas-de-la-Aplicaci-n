import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/formato.dart';
import '../../dominio/entidades/pedido.dart';
import '../../dominio/entidades/varios.dart';
import '../../dominio/reglas/borrador_pedido.dart';
import '../../dominio/reglas/estados_pedido.dart';
import '../../dominio/repositorios/repositorios.dart';
import 'auth_y_perfiles_supabase.dart';

/// Implementación de [PedidosRepositorio]: crear, listar, filtrar y cambiar el estado de los pedidos.
class PedidosRepositorioSupabase implements PedidosRepositorio {
  /// Crea una instancia de [PedidosRepositorioSupabase].
  PedidosRepositorioSupabase(this._db);
  final SupabaseClient _db;

  static const _seleccionLista = '*, '
      'cliente:perfiles!pedidos_cliente_id_fkey(nombre, apellidos, telefono), '
      'empleado:perfiles!pedidos_empleado_asignado_id_fkey(nombre, apellidos), '
      'repartidor:perfiles!pedidos_repartidor_id_fkey(nombre, apellidos), '
      'detalles:detalles_pedido(id, servicio_id, cantidad, tamano, material, acabado, especificaciones, '
      'precio_unitario_aprobado, subtotal, servicio:servicios(nombre, unidad, estado_activo)), '
      'pagos(id, pedido_id, monto, estado, metodo, referencia, fecha_creacion, fecha_confirmacion, motivo_rechazo, comprobante_ruta)';

  @override
  Future<List<Pedido>> listar(FiltroPedidos f) => intentar(() async {
        var q = _db.from('pedidos').select(_seleccionLista);
        if (f.estados != null && f.estados!.isNotEmpty) {
          q = q.inFilter('estado', f.estados!.map((e) => e.valor).toList());
        }
        if (f.soloMios) q = q.eq('cliente_id', _db.auth.currentUser!.id);
        if (f.clienteId != null) q = q.eq('cliente_id', f.clienteId!);
        if (f.asignadosA != null) q = q.eq('empleado_asignado_id', f.asignadosA!);
        if (f.sinAsignar) q = q.isFilter('empleado_asignado_id', null);
        if (f.desde != null) q = q.gte('fecha_creacion', f.desde!.toUtc().toIso8601String());
        if (f.hasta != null) {
          final fin = DateTime(f.hasta!.year, f.hasta!.month, f.hasta!.day).add(const Duration(days: 1));
          q = q.lt('fecha_creacion', fin.toUtc().toIso8601String());
        }
        final filas = await q.order('fecha_creacion', ascending: false).limit(f.limite);
        return filas.map(Pedido.desdeMapa).toList();
      });

  @override
  Future<Pedido> obtener(String id) => intentar(() async {
        final fila = await _db.from('pedidos').select(_seleccionLista).eq('id', id).single();
        return Pedido.desdeMapa(fila);
      });

  @override
  Future<String> crearBorrador({
    String? comentarios,
    DateTime? fechaDeseada,
    bool requiereEntrega = false,
    String? direccionId,
    String metodoPago = 'efectivo',
    DateTime? fechaRecoleccion,
    String? notasRepartidor,
  }) =>
      intentar(() async {
        final fila = await _db
            .from('pedidos')
            .insert({
              'comentarios': _limpio(comentarios),
              'fecha_entrega_deseada': fechaDeseada == null ? null : Formato.fechaIso(fechaDeseada),
              'requiere_entrega': requiereEntrega,
              'direccion_id': requiereEntrega ? direccionId : null,
              'metodo_pago': metodoPago,
              'fecha_recoleccion': requiereEntrega ? fechaRecoleccion?.toUtc().toIso8601String() : null,
              'notas_repartidor': requiereEntrega ? _limpio(notasRepartidor) : null,
            })
            .select('id')
            .single();
        return fila['id'].toString();
      });

  @override
  Future<void> actualizarBorrador(
    String id, {
    String? comentarios,
    DateTime? fechaDeseada,
    required bool requiereEntrega,
    String? direccionId,
    String metodoPago = 'efectivo',
    DateTime? fechaRecoleccion,
    String? notasRepartidor,
  }) =>
      intentar(() => _db.from('pedidos').update({
            'comentarios': _limpio(comentarios),
            'fecha_entrega_deseada': fechaDeseada == null ? null : Formato.fechaIso(fechaDeseada),
            'requiere_entrega': requiereEntrega,
            'direccion_id': requiereEntrega ? direccionId : null,
            'metodo_pago': metodoPago,
            'fecha_recoleccion': requiereEntrega ? fechaRecoleccion?.toUtc().toIso8601String() : null,
            'notas_repartidor': requiereEntrega ? _limpio(notasRepartidor) : null,
          }).eq('id', id));

  @override
  Future<List<LineaBorrador>> sincronizarDetalles(String pedidoId, List<LineaBorrador> lineas) => intentar(() async {
        final existentes = await _db.from('detalles_pedido').select('id').eq('pedido_id', pedidoId);
        final idsActuales = existentes.map((e) => e['id'].toString()).toSet();
        final idsQueQuedan = lineas.map((l) => l.idServidor).whereType<String>().toSet();

        final aBorrar = idsActuales.difference(idsQueQuedan).toList();
        if (aBorrar.isNotEmpty) {
          await _db.from('detalles_pedido').delete().inFilter('id', aBorrar);
        }

        final resultado = <LineaBorrador>[];
        for (final l in lineas) {
          final datos = l.aMapa(pedidoId);
          if (l.idServidor != null && idsActuales.contains(l.idServidor)) {
            datos.remove('pedido_id');
            await _db.from('detalles_pedido').update(datos).eq('id', l.idServidor!);
            resultado.add(l);
          } else {
            final fila = await _db.from('detalles_pedido').insert(datos).select('id').single();
            resultado.add(l.copiarCon(idServidor: fila['id'].toString()));
          }
        }
        return resultado;
      });

  @override
  Future<void> eliminarBorrador(String id) => intentar(() async {
        final archivos = await _db.from('archivos').select('ruta_storage').eq('pedido_id', id);
        final rutas = archivos.map((a) => a['ruta_storage'].toString()).toList();
        if (rutas.isNotEmpty) await _db.storage.from('archivos-pedidos').remove(rutas);
        await _db.from('pedidos').delete().eq('id', id).eq('estado', 'borrador');
      });

  @override
  Future<void> enviar(String id) => intentar(() => _db.rpc('enviar_pedido', params: {'p_pedido': id}));

  @override
  Future<void> cambiarEstado(String id, EstadoPedido nuevo, {String? comentario}) => intentar(() => _db.rpc(
      'cambiar_estado_pedido',
      params: {'p_pedido': id, 'p_nuevo': nuevo.valor, 'p_comentario': _limpio(comentario)}));

  @override
  Future<void> cancelar(String id, String motivo) =>
      intentar(() => _db.rpc('cancelar_pedido', params: {'p_pedido': id, 'p_motivo': motivo.trim()}));

  @override
  Future<void> asignarPrioridad(String id, Prioridad prioridad) =>
      intentar(() => _db.rpc('asignar_prioridad', params: {'p_pedido': id, 'p_prioridad': prioridad.valor}));

  @override
  Future<void> asignarEmpleado(String id, String? empleadoId) =>
      intentar(() => _db.rpc('asignar_empleado', params: {'p_pedido': id, 'p_empleado': empleadoId}));

  @override
  Future<void> confirmarFecha(String id, DateTime fecha) => intentar(
      () => _db.rpc('confirmar_fecha_entrega', params: {'p_pedido': id, 'p_fecha': Formato.fechaIso(fecha)}));

  @override
  Future<({String pedidoId, List<String> omitidos})> repetir(String id) => intentar(() async {
        final r = Json.mapa(await _db.rpc('repetir_pedido', params: {'p_pedido': id})) ?? {};
        final omitidos = (r['omitidos'] is List) ? (r['omitidos'] as List).map((e) => e.toString()).toList() : <String>[];
        return (pedidoId: r['pedido_id'].toString(), omitidos: omitidos);
      });

  @override
  Future<void> calificar(String id, int estrellas, String? comentario) => intentar(() => _db.rpc('calificar_pedido',
      params: {'p_pedido': id, 'p_estrellas': estrellas, 'p_comentario': _limpio(comentario)}));

  @override
  Future<Calificacion?> calificacion(String id) => intentar(() async {
        final fila = await _db.from('calificaciones').select().eq('pedido_id', id).maybeSingle();
        return fila == null ? null : Calificacion.desdeMapa(fila);
      });

  @override
  Future<List<CambioHistorial>> historial(String id) => intentar(() async {
        final filas = await _db
            .from('historial_pedidos')
            .select('*, usuario:perfiles(nombre, apellidos)')
            .eq('pedido_id', id)
            .order('fecha_cambio');
        return filas.map(CambioHistorial.desdeMapa).toList();
      });

  @override
  Future<List<ComentarioPedido>> comentarios(String id) => intentar(() async {
        final filas = await _db
            .from('comentarios_pedido')
            .select('*, usuario:perfiles(nombre, apellidos)')
            .eq('pedido_id', id)
            .order('fecha_creacion');
        return filas.map(ComentarioPedido.desdeMapa).toList();
      });

  @override
  Future<void> comentar(String id, String mensaje, {bool importante = false}) => intentar(() => _db
      .from('comentarios_pedido')
      .insert({'pedido_id': id, 'mensaje': mensaje.trim(), 'importante': importante}));

  @override
  Future<EstimacionEntrega> estimar(List<LineaBorrador> lineas) => intentar(() async {
        if (lineas.isEmpty) return EstimacionEntrega.pendiente;
        final r = await _db.rpc('estimar_entrega',
            params: {'p_lineas': lineas.map((l) => l.aMapaEstimador()).toList(), 'p_excluir_pedido': null});
        return EstimacionEntrega.desdeMapa(Json.mapa(r) ?? {});
      });

  @override
  Future<EstimacionEntrega> estimarPedido(String id) => intentar(() async {
        final r = await _db.rpc('estimar_entrega_pedido', params: {'p_pedido': id});
        return EstimacionEntrega.desdeMapa(Json.mapa(r) ?? {});
      });

  static String? _limpio(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
}
