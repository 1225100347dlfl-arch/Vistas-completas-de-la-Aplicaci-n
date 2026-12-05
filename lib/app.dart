import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/router/app_router.dart';
import 'core/tema/tema.dart';
import 'presentacion/proveedores/base.dart';
import 'presentacion/proveedores/sesion.dart';

/// Widget raíz de LavaYa: aplica el tema claro/oscuro, el idioma español y el router según la sesión.
class LavaYaApp extends ConsumerStatefulWidget {
  /// Crea una instancia de [LavaYaApp].
  const LavaYaApp({super.key});

  @override
  ConsumerState<LavaYaApp> createState() => _LavaYaAppState();
}

class _LavaYaAppState extends ConsumerState<LavaYaApp> {
  String? _rutaPendiente;
  late final SesionControlador _sesion;

  @override
  void initState() {
    super.initState();
    _sesion = ref.read(sesionProvider);
    final push = ref.read(servicioPushProvider);
    // Al tocar una notificación push se abre la pantalla relacionada.
    push.alAbrir = (ruta, notificacionId) {
      if (notificacionId != null) {
        ref.read(notificacionesRepoProvider).marcarLeidas([notificacionId]).catchError((_) {});
      }
      if (ref.read(sesionProvider).estado == EstadoSesion.autenticado) {
        ref.read(routerProvider).push(ruta);
      } else {
        _rutaPendiente = ruta;
      }
    };
    _sesion.addListener(_alCambiarSesion);
    WidgetsBinding.instance.addPostFrameCallback((_) => push.routerListo());
  }

  void _alCambiarSesion() {
    final ruta = _rutaPendiente;
    if (ruta != null && _sesion.estado == EstadoSesion.autenticado) {
      _rutaPendiente = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(routerProvider).push(ruta));
    }
  }

  @override
  void dispose() {
    _sesion.removeListener(_alCambiarSesion);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'LavaYa',
      debugShowCheckedModeBanner: false,
      routerConfig: ref.watch(routerProvider),
      theme: TemaLava.claro(),
      darkTheme: TemaLava.oscuro(),
      themeMode: ref.watch(modoTemaProvider),
      locale: const Locale('es', 'MX'),
      supportedLocales: const [Locale('es', 'MX'), Locale('es')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
