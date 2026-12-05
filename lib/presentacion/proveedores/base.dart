import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../datos/repositorios/auth_y_perfiles_supabase.dart';
import '../../datos/repositorios/cuentas_supabase.dart';
import '../../datos/repositorios/otros_supabase.dart';
import '../../datos/repositorios/pedidos_supabase.dart';
import '../../dominio/repositorios/repositorios.dart';
import '../../servicios/servicio_archivos.dart';
import '../../servicios/servicio_push.dart';

/// Inyección de dependencias. En las pruebas se sustituyen con overrides
/// por implementaciones en memoria; la app real usa Supabase.

/// Cliente de Supabase ya inicializado en `main()`.
final supabaseProvider = Provider<SupabaseClient>((ref) => Supabase.instance.client);

/// Repositorio de autenticación.
final authRepoProvider = Provider<AuthRepositorio>((ref) => AuthRepositorioSupabase(ref.watch(supabaseProvider)));
/// Cuentas guardadas para cambiar de usuario (null en pruebas).
final cuentasRepoProvider =
    Provider<CuentasRepositorio?>((ref) => CuentasRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de perfiles.
final perfilesRepoProvider =
    Provider<PerfilesRepositorio>((ref) => PerfilesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de roles.
final rolesRepoProvider = Provider<RolesRepositorio>((ref) => RolesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio del catálogo de servicios.
final serviciosRepoProvider =
    Provider<ServiciosRepositorio>((ref) => ServiciosRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de direcciones.
final direccionesRepoProvider =
    Provider<DireccionesRepositorio>((ref) => DireccionesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de pedidos.
final pedidosRepoProvider =
    Provider<PedidosRepositorio>((ref) => PedidosRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de cotizaciones.
final cotizacionesRepoProvider =
    Provider<CotizacionesRepositorio>((ref) => CotizacionesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de archivos de pedidos.
final archivosRepoProvider =
    Provider<ArchivosRepositorio>((ref) => ArchivosRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de notificaciones.
final notificacionesRepoProvider =
    Provider<NotificacionesRepositorio>((ref) => NotificacionesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de reportes.
final reportesRepoProvider =
    Provider<ReportesRepositorio>((ref) => ReportesRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de pagos.
final pagosRepoProvider = Provider<PagosRepositorio>((ref) => PagosRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de reparto.
final repartoRepoProvider =
    Provider<RepartoRepositorio>((ref) => RepartoRepositorioSupabase(ref.watch(supabaseProvider)));
/// Repositorio de evidencias de recolección y entrega.
final evidenciasRepoProvider =
    Provider<EvidenciasRepositorio>((ref) => EvidenciasRepositorioSupabase(ref.watch(supabaseProvider)));
/// Suscripciones en tiempo real (Supabase Realtime).
final tiempoRealProvider = Provider<TiempoReal>((ref) => TiempoRealSupabase(ref.watch(supabaseProvider)));

/// Servicio de notificaciones push (FCM).
final servicioPushProvider = Provider<ServicioPush>((ref) => ServicioPush(ref.watch(notificacionesRepoProvider)));
/// Selección y validación de archivos del dispositivo.
final servicioArchivosProvider = Provider<ServicioArchivos>((ref) => const ServicioArchivos());

/// Hace que un proveedor se recalcule cuando cambian las tablas indicadas
/// (Supabase Realtime). Agrupa ráfagas de cambios en un solo refresco.
void refrescarConCambios(Ref ref, List<String> tablas, {String? columna, String? valor}) {
  final tiempoReal = ref.read(tiempoRealProvider);
  Timer? espera;
  final subs = <StreamSubscription<void>>[
    for (final t in tablas)
      tiempoReal.cambios(t, columna: columna, valor: valor).listen((_) {
        espera?.cancel();
        espera = Timer(const Duration(milliseconds: 350), ref.invalidateSelf);
      }),
  ];
  ref.onDispose(() {
    espera?.cancel();
    for (final s in subs) {
      s.cancel();
    }
  });
}
