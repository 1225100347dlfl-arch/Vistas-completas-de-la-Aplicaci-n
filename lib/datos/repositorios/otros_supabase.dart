import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/entorno.dart';
import '../../core/errores.dart';
import '../../core/formato.dart';
import '../../dominio/entidades/agenda_satisfaccion.dart';
import '../../dominio/entidades/cotizacion.dart';
import '../../dominio/entidades/direccion.dart';
import '../../dominio/entidades/evidencia.dart';
import '../../dominio/entidades/pago.dart';
import '../../dominio/entidades/pedido.dart';
import '../../dominio/entidades/reparto.dart';
import '../../dominio/entidades/servicio.dart';
import '../../dominio/entidades/varios.dart';
import '../../dominio/reglas/estados_pedido.dart';
import '../../dominio/repositorios/repositorios.dart';
import 'auth_y_perfiles_supabase.dart';

/// Implementación de [ServiciosRepositorio]: catálogo de servicios de lavandería.
class ServiciosRepositorioSupabase implements ServiciosRepositorio {
  /// Crea una instancia de [ServiciosRepositorioSupabase].
  ServiciosRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<List<Servicio>> listar({bool soloActivos = false}) => intentar(() async {
        var q = _db.from('servicios').select();
        if (soloActivos) q = q.eq('estado_activo', true);
        final filas = await q.order('nombre');
        return filas.map(Servicio.desdeMapa).toList();
      });

  @override
  Future<void> guardar(Servicio s, {String? id}) => intentar(() async {
        if (id == null) {
          await _db.from('servicios').insert(s.aMapa());
        } else {
          await _db.from('servicios').update(s.aMapa()).eq('id', id);
        }
      });
}

/// Implementación de [DireccionesRepositorio]: direcciones guardadas del cliente con baja lógica.
class DireccionesRepositorioSupabase implements DireccionesRepositorio {
  /// Crea una instancia de [DireccionesRepositorioSupabase].
  DireccionesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<List<Direccion>> mias() => intentar(() async {
        final filas = await _db
            .from('direcciones')
            .select()
            .eq('usuario_id', _db.auth.currentUser!.id)
            .eq('activa', true)
            .order('predeterminada', ascending: false)
            .order('fecha_creacion');
        return filas.map(Direccion.desdeMapa).toList();
      });

  @override
  Future<Direccion> guardar(Direccion d, {String? id}) => intentar(() async {
        // Solo puede haber una predeterminada: se quita la anterior primero.
        if (d.predeterminada) {
          await _db
              .from('direcciones')
              .update({'predeterminada': false})
              .eq('usuario_id', _db.auth.currentUser!.id)
              .eq('predeterminada', true);
        }
        final fila = id == null
            ? await _db.from('direcciones').insert(d.aMapa()).select().single()
            : await _db.from('direcciones').update(d.aMapa()).eq('id', id).select().single();
        return Direccion.desdeMapa(fila);
      });

  @override
  Future<void> desactivar(String id) =>
      intentar(() => _db.from('direcciones').update({'activa': false, 'predeterminada': false}).eq('id', id));
}

/// Implementación de [CotizacionesRepositorio]: versiones de cotización y su aceptación o rechazo.
class CotizacionesRepositorioSupabase implements CotizacionesRepositorio {
  /// Crea una instancia de [CotizacionesRepositorioSupabase].
  CotizacionesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  static const _seleccion = '*, pedido:pedidos(numero_pedido), '
      'responsable:perfiles!cotizaciones_usuario_responsable_fkey(nombre, apellidos), '
      'lineas:cotizacion_detalles(detalle_pedido_id, precio_unitario, subtotal)';

  @override
  Future<List<Cotizacion>> listar({EstadoCotizacion? estado}) => intentar(() async {
        var q = _db.from('cotizaciones').select(_seleccion);
        if (estado != null) q = q.eq('estado', estado.valor);
        final filas = await q.order('fecha_creacion', ascending: false).limit(300);
        return filas.map(Cotizacion.desdeMapa).toList();
      });

  @override
  Future<List<Cotizacion>> dePedido(String pedidoId) => intentar(() async {
        final filas =
            await _db.from('cotizaciones').select(_seleccion).eq('pedido_id', pedidoId).order('version', ascending: false);
        return filas.map(Cotizacion.desdeMapa).toList();
      });

  @override
  Future<void> crear(String pedidoId, Map<String, double> precios, String? observaciones) =>
      intentar(() => _db.rpc('crear_cotizacion', params: {
            'p_pedido': pedidoId,
            'p_lineas': precios.entries.map((e) => {'detalle_id': e.key, 'precio_unitario': e.value}).toList(),
            'p_observaciones': observaciones,
          }));

  @override
  Future<void> responder(String cotizacionId, {required bool aceptar, String? comentario}) =>
      intentar(() => _db.rpc('responder_cotizacion', params: {
            'p_cotizacion': cotizacionId,
            'p_aceptar': aceptar,
            'p_comentario': comentario,
          }));
}

/// Implementación de [PagosRepositorio]: registro, aviso y confirmación de pagos mediante funciones SQL.
class PagosRepositorioSupabase implements PagosRepositorio {
  /// Crea una instancia de [PagosRepositorioSupabase].
  PagosRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<List<MetodoPago>> metodos({bool soloActivos = true}) => intentar(() async {
        var q = _db.from('metodos_pago').select();
        if (soloActivos) q = q.eq('activo', true);
        final filas = await q.order('orden');
        return filas.map(MetodoPago.desdeMapa).toList();
      });

  @override
  Future<void> actualizarMetodo(String clave, {required String nombre, required String descripcion, required bool activo}) =>
      intentar(() => _db
          .from('metodos_pago')
          .update({'nombre': nombre.trim(), 'descripcion': descripcion.trim(), 'activo': activo}).eq('clave', clave));

  @override
  Future<void> cambiarMetodo(String pedidoId, String clave) =>
      intentar(() => _db.rpc('cambiar_metodo_pago', params: {'p_pedido': pedidoId, 'p_metodo': clave}));

  @override
  Future<Uri> iniciarPagoEnLinea(String pedidoId) => intentar(() async {
        final r = await _db.functions.invoke('crear-pago', body: {'pedido_id': pedidoId});
        final datos = r.data;
        if (r.status >= 300 || datos is! Map || datos['url'] == null) {
          throw ErrorApp(datos is Map && datos['error'] != null
              ? datos['error'].toString()
              : 'No se pudo iniciar el pago en línea. Inténtalo más tarde.');
        }
        return Uri.parse(datos['url'].toString());
      });

  @override
  Future<void> informar(String pedidoId, {required String referencia, required double monto, String? comprobante}) =>
      intentar(() => _db.rpc('informar_pago', params: {
            'p_pedido': pedidoId,
            'p_referencia': referencia.trim(),
            'p_monto': monto,
            'p_comprobante': comprobante,
          }));

  @override
  Future<void> registrar(String pedidoId, {required String metodo, required double monto, String? referencia}) =>
      intentar(() => _db.rpc('registrar_pago', params: {
            'p_pedido': pedidoId,
            'p_metodo': metodo,
            'p_monto': monto,
            'p_referencia': (referencia ?? '').trim().isEmpty ? null : referencia!.trim(),
          }));

  @override
  Future<void> confirmar(String pagoId) => intentar(() => _db.rpc('confirmar_pago', params: {'p_pago': pagoId}));

  @override
  Future<void> rechazar(String pagoId, String motivo) =>
      intentar(() => _db.rpc('rechazar_pago', params: {'p_pago': pagoId, 'p_motivo': motivo.trim()}));

  @override
  Future<List<Pago>> porVerificar() => intentar(() async {
        final filas = await _db
            .from('pagos')
            .select('*, pedido:pedidos(numero_pedido)')
            .eq('estado', 'pendiente')
            .isFilter('proveedor', null) // los pagos con PayPal los confirma PayPal
            .order('fecha_creacion')
            .limit(100);
        return filas.map(Pago.desdeMapa).toList();
      });

  @override
  Future<List<Map<String, dynamic>>> reportePorMetodo(DateTime desde, DateTime hasta) => intentar(() async {
        final r = await _db.rpc('reporte_pagos', params: {'p_desde': Formato.fechaIso(desde), 'p_hasta': Formato.fechaIso(hasta)});
        return Json.lista(r);
      });
}

/// Implementación de [EvidenciasRepositorio]: fotos de recolección y entrega en un bucket privado con URLs firmadas.
class EvidenciasRepositorioSupabase implements EvidenciasRepositorio {
  /// Crea una instancia de [EvidenciasRepositorioSupabase].
  EvidenciasRepositorioSupabase(this._db);
  final SupabaseClient _db;

  StorageFileApi get _bucket => _db.storage.from(Entorno.bucketEvidencias);

  @override
  Future<List<EvidenciaReparto>> dePedido(String pedidoId) => intentar(() async {
        final filas = await _db.from('evidencias_reparto').select().eq('pedido_id', pedidoId).order('fecha');
        return filas.map(EvidenciaReparto.desdeMapa).toList();
      });

  @override
  Future<String> subirFoto(String pedidoId, String tipo, Uint8List bytes, {String extension = 'jpg'}) =>
      intentar(() async {
        final ext = switch (extension.toLowerCase()) { 'png' => 'png', 'webp' => 'webp', _ => 'jpg' };
        final mime = switch (ext) { 'png' => 'image/png', 'webp' => 'image/webp', _ => 'image/jpeg' };
        // El nombre lo valida la base: <pedido>/<tipo>-<uuid>.<ext>
        final ruta = '$pedidoId/$tipo-${_uuid()}.$ext';
        await _bucket.uploadBinary(ruta, bytes, fileOptions: FileOptions(contentType: mime, upsert: false));
        return ruta;
      });

  @override
  Future<void> registrar({
    required String pedidoId,
    required TipoEvidencia tipo,
    required String fotoRuta,
    String? recibio,
    int? prendas,
    String? nota,
    double? latitud,
    double? longitud,
    double? precision,
    String? codigo,
  }) =>
      intentar(() => _db.rpc('registrar_evidencia', params: {
            'p_pedido': pedidoId,
            'p_tipo': tipo.valor,
            'p_foto': fotoRuta,
            'p_recibio': _limpio(recibio),
            'p_prendas': prendas,
            'p_nota': _limpio(nota),
            'p_latitud': latitud,
            'p_longitud': longitud,
            'p_precision': precision,
            'p_codigo': _limpio(codigo),
          }));

  @override
  Future<String> urlFoto(String ruta) => intentar(() => _bucket.createSignedUrl(ruta, Entorno.vigenciaUrlFirmada.inSeconds));

  @override
  Future<String?> codigoEntrega(String pedidoId) => intentar(() async {
        final r = await _db.rpc('codigo_entrega', params: {'p_pedido': pedidoId});
        return r == null ? null : r.toString();
      });

  static String? _limpio(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();

  static final _rnd = Random.secure();

  /// UUID v4 (formato 8-4-4-4-12 en hexadecimal).
  static String _uuid() {
    final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
  }
}

/// Implementación de [ArchivosRepositorio]: archivos adjuntos a un pedido en Storage privado.
class ArchivosRepositorioSupabase implements ArchivosRepositorio {
  /// Crea una instancia de [ArchivosRepositorioSupabase].
  ArchivosRepositorioSupabase(this._db);
  final SupabaseClient _db;

  StorageFileApi get _bucket => _db.storage.from(Entorno.bucketArchivos);

  @override
  Future<List<ArchivoPedido>> dePedido(String pedidoId) => intentar(() async {
        final filas = await _db.from('archivos').select().eq('pedido_id', pedidoId).order('fecha_carga');
        return filas.map(ArchivoPedido.desdeMapa).toList();
      });

  @override
  Future<ArchivoPedido> subir({
    required String pedidoId,
    required String nombre,
    required Uint8List bytes,
    required String mime,
  }) =>
      intentar(() async {
        final ext = nombre.contains('.') ? nombre.split('.').last.toLowerCase() : 'bin';
        final ruta = '$pedidoId/${DateTime.now().microsecondsSinceEpoch}-${_aleatorio()}.$ext';
        await _bucket.uploadBinary(ruta, bytes, fileOptions: FileOptions(contentType: mime, upsert: false));
        try {
          final fila = await _db
              .from('archivos')
              .insert({
                'pedido_id': pedidoId,
                'nombre_original': nombre,
                'ruta_storage': ruta,
                'tipo_archivo': mime,
                'tamano_bytes': bytes.length,
              })
              .select()
              .single();
          return ArchivoPedido.desdeMapa(fila);
        } catch (_) {
          // Si la base rechaza los metadatos, no se deja el archivo huérfano.
          await _bucket.remove([ruta]);
          rethrow;
        }
      });

  @override
  Future<String> urlDescarga(String ruta) =>
      intentar(() => _bucket.createSignedUrl(ruta, Entorno.vigenciaUrlFirmada.inSeconds));

  @override
  Future<void> eliminar(ArchivoPedido archivo) => intentar(() async {
        await _bucket.remove([archivo.rutaStorage]);
        await _db.from('archivos').delete().eq('id', archivo.id);
      });

  static final Random _rnd = Random.secure();
  static String _aleatorio() => _rnd.nextInt(0x7fffffff).toRadixString(36);
}

/// Implementación de [NotificacionesRepositorio]: avisos dentro de la app y dispositivos para push.
class NotificacionesRepositorioSupabase implements NotificacionesRepositorio {
  /// Crea una instancia de [NotificacionesRepositorioSupabase].
  NotificacionesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Stream<List<Notificacion>> observar(String usuarioId) => _db
      .from('notificaciones')
      .stream(primaryKey: ['id'])
      .eq('usuario_id', usuarioId)
      .order('fecha_creacion', ascending: false)
      .limit(150)
      .map((filas) => filas.map(Notificacion.desdeMapa).toList());

  @override
  Future<void> marcarLeidas([List<String>? ids]) =>
      intentar(() => _db.rpc('marcar_notificaciones_leidas', params: {'p_ids': ids}));

  @override
  Future<void> registrarDispositivo(String token, String plataforma) =>
      intentar(() => _db.rpc('registrar_dispositivo', params: {'p_token': token, 'p_plataforma': plataforma}));

  @override
  Future<void> desactivarDispositivo(String token) =>
      intentar(() => _db.rpc('desactivar_dispositivo', params: {'p_token': token}));
}

/// Implementación de [ReportesRepositorio]: resúmenes por periodo, estado, cliente, servicio y método de pago.
class ReportesRepositorioSupabase implements ReportesRepositorio {
  /// Crea una instancia de [ReportesRepositorioSupabase].
  ReportesRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<ResumenDashboard> resumenDashboard() => intentar(() async {
        final r = await _db.rpc('resumen_dashboard');
        return ResumenDashboard(Json.mapa(r) ?? {});
      });

  @override
  Future<Map<String, dynamic>> reporte(FiltroReporte f) => intentar(() async {
        final r = await _db.rpc('reporte_pedidos', params: {
          'p_desde': Formato.fechaIso(f.desde),
          'p_hasta': Formato.fechaIso(f.hasta),
          'p_estado': f.estado?.valor,
          'p_cliente': f.clienteId,
          'p_servicio': f.servicioId,
        });
        return Json.mapa(r) ?? {};
      });

  @override
  Future<List<Actividad>> actividad({int limite = 60, String? tipo}) => intentar(() async {
        var q = _db.from('actividad').select('*, actor:perfiles!actividad_actor_id_fkey(nombre, apellidos)');
        if (tipo != null) q = q.eq('tipo', tipo);
        final filas = await q.order('fecha', ascending: false).limit(limite);
        return filas.map(Actividad.desdeMapa).toList();
      });

  @override
  Future<ConfiguracionSistema> configuracion() => intentar(() async {
        final filas = await _db.from('configuracion').select('clave, valor');
        return ConfiguracionSistema.desdeFilas(filas);
      });

  @override
  Future<void> guardarConfiguracion(String clave, Object valor) =>
      intentar(() => _db.from('configuracion').update({'valor': valor}).eq('clave', clave));

  @override
  Future<Agenda> agenda(DateTime desde, {int dias = 14}) => intentar(() async {
        final r = await _db.rpc('agenda_entregas', params: {'p_desde': Formato.fechaIso(desde), 'p_dias': dias});
        return Agenda.desdeMapa(Json.mapa(r) ?? {});
      });

  @override
  Future<Satisfaccion> satisfaccion(DateTime desde, DateTime hasta) => intentar(() async {
        final r = await _db.rpc('resumen_satisfaccion',
            params: {'p_desde': Formato.fechaIso(desde), 'p_hasta': Formato.fechaIso(hasta)});
        return Satisfaccion.desdeMapa(Json.mapa(r) ?? {});
      });

  @override
  Future<List<CalificacionListada>> calificaciones({int limite = 100}) => intentar(() async {
        final filas = await _db
            .from('calificaciones')
            .select('pedido_id, estrellas, comentario, fecha, '
                'pedido:pedidos(numero_pedido, cliente:perfiles!pedidos_cliente_id_fkey(nombre, apellidos))')
            .order('fecha', ascending: false)
            .limit(limite);
        return filas.map(CalificacionListada.desdeMapa).toList();
      });
}

/// Implementación de [RepartoRepositorio]: ruta del repartidor, disponibilidad y ubicación en ruta.
class RepartoRepositorioSupabase implements RepartoRepositorio {
  /// Crea una instancia de [RepartoRepositorioSupabase].
  RepartoRepositorioSupabase(this._db);
  final SupabaseClient _db;

  @override
  Future<List<ServicioRuta>> misServicios({bool incluirTerminados = false}) => intentar(() async {
        final r = await _db.rpc('mis_servicios', params: {'p_incluir_terminados': incluirTerminados});
        return Json.lista(r).map(ServicioRuta.desdeMapa).toList();
      });

  @override
  Future<Seguimiento> seguimiento(String pedidoId) => intentar(() async {
        final r = await _db.rpc('seguimiento_pedido', params: {'p_pedido': pedidoId});
        return Seguimiento.desdeMapa(Json.mapa(r) ?? {});
      });

  @override
  Future<void> registrarUbicacion(String pedidoId, double latitud, double longitud, {double? precision}) =>
      intentar(() => _db.rpc('registrar_ubicacion', params: {
            'p_pedido': pedidoId,
            'p_latitud': latitud,
            'p_longitud': longitud,
            'p_precision': precision,
          }));

  @override
  Future<void> cambiarDisponibilidad(bool disponible, {String? usuarioId}) =>
      intentar(() => _db.rpc('cambiar_disponibilidad', params: {
            'p_disponibilidad': disponible ? 'disponible' : 'no_disponible',
            'p_usuario': usuarioId,
          }));

  @override
  Future<List<ResumenRepartidor>> repartidores() => intentar(() async {
        final r = await _db.rpc('repartidores_resumen');
        return Json.lista(r).map(ResumenRepartidor.desdeMapa).toList();
      });

  @override
  Future<void> asignarRepartidor(String pedidoId, String? repartidorId) =>
      intentar(() => _db.rpc('asignar_repartidor', params: {'p_pedido': pedidoId, 'p_repartidor': repartidorId}));

  @override
  Future<void> tomarPedido(String pedidoId) => intentar(() => _db.rpc('tomar_pedido', params: {'p_pedido': pedidoId}));

  @override
  Future<void> reprogramarRecoleccion(String pedidoId, DateTime fecha) => intentar(() => _db.rpc(
      'reprogramar_recoleccion',
      params: {'p_pedido': pedidoId, 'p_fecha': fecha.toUtc().toIso8601String()}));
}

/// Realtime: escucha cambios en una tabla (respetando RLS) y emite un aviso.
class TiempoRealSupabase implements TiempoReal {
  /// Crea una instancia de [TiempoRealSupabase].
  TiempoRealSupabase(this._db);
  final SupabaseClient _db;
  int _contador = 0;

  @override
  Stream<void> cambios(String tabla, {String? columna, String? valor}) {
    late final StreamController<void> controlador;
    RealtimeChannel? canal;
    controlador = StreamController<void>(
      onListen: () {
        canal = _db
            .channel('rt-$tabla-${columna ?? 'todo'}-${valor ?? ''}-${_contador++}')
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: tabla,
              filter: (columna != null && valor != null)
                  ? PostgresChangeFilter(type: PostgresChangeFilterType.eq, column: columna, value: valor)
                  : null,
              callback: (_) {
                if (!controlador.isClosed) controlador.add(null);
              },
            )
            .subscribe();
      },
      onCancel: () async {
        final c = canal;
        if (c != null) await _db.removeChannel(c);
      },
    );
    return controlador.stream;
  }
}
