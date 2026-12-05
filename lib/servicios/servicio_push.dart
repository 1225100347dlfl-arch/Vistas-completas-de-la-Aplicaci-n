import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../dominio/repositorios/repositorios.dart';

/// Se ejecuta en un isolate aparte cuando llega un push con la app en segundo
/// plano o cerrada. El propio sistema muestra la notificación (el mensaje trae
/// "notification"), así que aquí no hace falta nada más.
@pragma('vm:entry-point')
Future<void> manejadorPushSegundoPlano(RemoteMessage mensaje) async {
  await Firebase.initializeApp();
}

/// Estado del permiso de notificaciones en el teléfono.
enum EstadoPermisoPush {
  /// La persona permitió las notificaciones.
  concedido,
  /// La persona rechazó las notificaciones.
  denegado,
  /// Todavía no se ha pedido el permiso.
  sinDecidir,
  /// El dispositivo no admite notificaciones push.
  noDisponible,
}

/// Notificaciones push con Firebase Cloud Messaging.
///
///  - Registra el token del dispositivo en Supabase (tabla dispositivos) al
///    iniciar sesión y lo desactiva al cerrarla.
///  - En primer plano muestra una notificación local (Android).
///  - Al tocar una notificación (primer plano, segundo plano o app cerrada)
///    abre la pantalla correspondiente.
///
/// Si Firebase no está configurado (falta google-services.json) la app sigue
/// funcionando: las notificaciones internas y en tiempo real no dependen de FCM.
class ServicioPush {
  /// Crea una instancia de [ServicioPush].
  ServicioPush(this._repo);

  final NotificacionesRepositorio _repo;
  final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();

  /// Canal de notificaciones de Android para los avisos de pedidos.
  static const AndroidNotificationChannel canal = AndroidNotificationChannel(
    'lavaya_pedidos',
    'Pedidos y cotizaciones',
    description: 'Cambios de estado, cotizaciones, entregas y mensajes.',
    importance: Importance.high,
  );

  bool _disponible = false;
  /// Indica si está disponible.
  bool get disponible => _disponible;

  String? _token;
  StreamSubscription<String>? _subToken;

  /// Quien navega (lo conecta el router). Recibe la ruta y el id de la notificación.
  void Function(String ruta, String? notificacionId)? alAbrir;

  /// Notificación tocada antes de que el router estuviera listo.
  ({String ruta, String? id})? _pendiente;

  /// Configura FCM y las notificaciones locales al abrir la app.
  Future<void> inicializar() async {
    if (kIsWeb) return;
    try {
      await Firebase.initializeApp();
      _disponible = true;
    } catch (e) {
      debugPrint('Push desactivado: Firebase no está configurado ($e)');
      _disponible = false;
      return;
    }

    FirebaseMessaging.onBackgroundMessage(manejadorPushSegundoPlano);

    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notificacion'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (respuesta) => _abrirDesdePayload(respuesta.payload),
    );
    await _local
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(canal);

    // En iOS el sistema muestra el aviso aunque la app esté abierta.
    await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    FirebaseMessaging.onMessage.listen(_enPrimerPlano);
    FirebaseMessaging.onMessageOpenedApp.listen((m) => _abrirDesdeDatos(m.data));

    final inicial = await FirebaseMessaging.instance.getInitialMessage();
    if (inicial != null) _abrirDesdeDatos(inicial.data);

    final lanzamiento = await _local.getNotificationAppLaunchDetails();
    if (lanzamiento?.didNotificationLaunchApp ?? false) {
      _abrirDesdePayload(lanzamiento!.notificationResponse?.payload);
    }
  }

  /// Llamar cuando el router ya puede navegar.
  void routerListo() {
    final p = _pendiente;
    if (p != null && alAbrir != null) {
      _pendiente = null;
      alAbrir!(p.ruta, p.id);
    }
  }

  /// Estado actual del permiso de notificaciones en el teléfono.
  Future<EstadoPermisoPush> estadoPermiso() async {
    if (!_disponible) return EstadoPermisoPush.noDisponible;
    final s = await FirebaseMessaging.instance.getNotificationSettings();
    return _traducir(s.authorizationStatus);
  }

  /// Pide permiso para mostrar notificaciones.
  Future<EstadoPermisoPush> solicitarPermiso() async {
    if (!_disponible) return EstadoPermisoPush.noDisponible;
    final s = await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
    return _traducir(s.authorizationStatus);
  }

  EstadoPermisoPush _traducir(AuthorizationStatus a) => switch (a) {
        AuthorizationStatus.authorized || AuthorizationStatus.provisional => EstadoPermisoPush.concedido,
        AuthorizationStatus.denied => EstadoPermisoPush.denegado,
        _ => EstadoPermisoPush.sinDecidir,
      };

  /// Registra este dispositivo para el usuario que acaba de iniciar sesión.
  Future<void> vincularUsuario() async {
    if (!_disponible) return;
    try {
      final permiso = await solicitarPermiso();
      if (permiso != EstadoPermisoPush.concedido) return;
      _token = await FirebaseMessaging.instance.getToken();
      if (_token != null) await _repo.registrarDispositivo(_token!, _plataforma);
      await _subToken?.cancel();
      _subToken = FirebaseMessaging.instance.onTokenRefresh.listen((nuevo) async {
        _token = nuevo;
        try {
          await _repo.registrarDispositivo(nuevo, _plataforma);
        } catch (e) {
          debugPrint('No se pudo actualizar el token FCM: $e');
        }
      });
    } catch (e) {
      debugPrint('No se pudo registrar el dispositivo para push: $e');
    }
  }

  /// Antes de cerrar sesión: este dispositivo deja de recibir avisos de la cuenta.
  Future<void> desvincularUsuario() async {
    if (!_disponible) return;
    await _subToken?.cancel();
    _subToken = null;
    final t = _token ?? await FirebaseMessaging.instance.getToken();
    if (t != null) {
      try {
        await _repo.desactivarDispositivo(t);
      } catch (e) {
        debugPrint('No se pudo desactivar el dispositivo: $e');
      }
    }
    _token = null;
  }

  String get _plataforma => Platform.isIOS ? 'ios' : 'android';

  Future<void> _enPrimerPlano(RemoteMessage m) async {
    // iOS ya lo muestra el sistema (setForegroundNotificationPresentationOptions).
    if (!Platform.isAndroid) return;
    final n = m.notification;
    if (n == null) return;
    final id = (m.data['notificacion_id'] ?? m.messageId ?? '${DateTime.now().millisecondsSinceEpoch}').hashCode;
    await _local.show(
      id: id, // el mismo id reemplaza en lugar de duplicar
      title: n.title,
      body: n.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          canal.id,
          canal.name,
          channelDescription: canal.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@drawable/ic_notificacion',
        ),
      ),
      payload: jsonEncode(m.data),
    );
  }

  void _abrirDesdePayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final datos = jsonDecode(payload);
      if (datos is Map) _abrirDesdeDatos(datos.map((k, v) => MapEntry(k.toString(), v)));
    } catch (_) {}
  }

  void _abrirDesdeDatos(Map<String, dynamic> datos) {
    final pedido = (datos['pedido_id'] ?? '').toString();
    final ruta = (datos['ruta'] ?? '').toString().isNotEmpty
        ? datos['ruta'].toString()
        : (pedido.isNotEmpty ? '/pedidos/$pedido' : '/notificaciones');
    final id = (datos['notificacion_id'] ?? '').toString();
    final destino = (ruta: ruta, id: id.isEmpty ? null : id);
    if (alAbrir != null) {
      alAbrir!(destino.ruta, destino.id);
    } else {
      _pendiente = destino;
    }
  }
}
