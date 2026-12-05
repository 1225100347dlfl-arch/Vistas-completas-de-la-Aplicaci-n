import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/config/entorno.dart';
import 'datos/supabase/almacenamiento_sesion_seguro.dart';
import 'presentacion/proveedores/base.dart';
import 'core/tema/iconos.dart';
import 'presentacion/pantallas/splash_pantalla.dart';

/// Arranque: lo primero que se dibuja es la lavadora (igual que la pantalla
/// nativa de Android, así que no se ve ninguna pantalla azul vacía). Mientras
/// gira, se preparan Supabase, las notificaciones y los formatos de fecha;
/// al terminar se cambia a la app sin que se note el paso.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  _instalarRedDeSeguridad();
  runApp(const _Arranque());
}

class _Arranque extends StatefulWidget {
  const _Arranque();

  @override
  State<_Arranque> createState() => _ArranqueState();
}

class _ArranqueState extends State<_Arranque> {
  Widget? _app;

  @override
  void initState() {
    super.initState();
    _preparar();
  }

  Future<void> _preparar() async {
    final Widget app;
    if (!Entorno.configurado) {
      app = const ErrorConfiguracionApp(
        'Faltan SUPABASE_URL y SUPABASE_ANON_KEY.\n\n'
        'Ejecuta la app con:\nflutter run --dart-define-from-file=env/dev.json',
      );
    } else if (Entorno.pareceClaveDeServicio) {
      app = const ErrorConfiguracionApp(
        'La clave configurada es una clave secreta (service_role). Nunca debe ir en la app.\n\n'
        'Usa la clave pública "anon" o "publishable" del proyecto.',
      );
    } else {
      try {
        await initializeDateFormatting('es_MX');
        await Supabase.initialize(
          url: Entorno.supabaseUrl,
          anonKey: Entorno.supabaseAnonKey,
          authOptions: FlutterAuthClientOptions(
            authFlowType: AuthFlowType.pkce,
            localStorage: AlmacenamientoSesionSeguro(),
          ),
        );
      } catch (e) {
        debugPrint('LavaYa · no se pudo iniciar Supabase: $e');
        if (mounted) {
          setState(() => _app = const ErrorConfiguracionApp(
              'No se pudo preparar la app. Cierra LavaYa y vuelve a abrirla.'));
        }
        return;
      }
      final contenedor = ProviderContainer();
      try {
        // Las notificaciones no deben detener el arranque (p. ej. sin internet).
        await contenedor.read(servicioPushProvider).inicializar().timeout(const Duration(seconds: 8));
      } catch (e) {
        debugPrint('LavaYa · notificaciones no disponibles al iniciar: $e');
      }
      app = UncontrolledProviderScope(container: contenedor, child: const LavaYaApp());
    }
    if (mounted) setState(() => _app = app);
  }

  @override
  Widget build(BuildContext context) {
    return _app ??
        const MaterialApp(
          debugShowCheckedModeBanner: false,
          home: VistaCargaLavadora(),
        );
  }
}

/// Si alguna parte de una pantalla falla al dibujarse, en lugar de la
/// pantalla roja (o gris en la versión instalada) se muestra un aviso
/// pequeño en esa parte y el resto de la app sigue funcionando. El detalle
/// técnico se escribe en la consola para poder corregirlo.
void _instalarRedDeSeguridad() {
  final anterior = FlutterError.onError;
  FlutterError.onError = (detalles) {
    debugPrint('LavaYa · error de interfaz: ${detalles.exceptionAsString()}');
    anterior?.call(detalles);
  };
  ErrorWidget.builder = (detalles) => _ErrorDeSeccion(detalles.exceptionAsString());
}

class _ErrorDeSeccion extends StatelessWidget {
  const _ErrorDeSeccion(this.detalle);
  final String detalle;

  @override
  Widget build(BuildContext context) {
    // Puede dibujarse fuera de MaterialApp: no depende del tema.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF4E5),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFF0B45B)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('No se pudo mostrar esta sección',
              style: TextStyle(color: Color(0xFF8A4B00), fontWeight: FontWeight.w800, fontSize: 15)),
          const SizedBox(height: 4),
          const Text('Desliza hacia abajo para recargar o vuelve a abrir la pantalla.',
              style: TextStyle(color: Color(0xFF8A4B00), fontSize: 13)),
          if (kDebugMode) ...[
            const SizedBox(height: 6),
            Text(detalle, maxLines: 4, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF6B5B45), fontSize: 11)),
          ],
        ]),
      ),
    );
  }
}

/// Pantalla que explica un error de configuración en lugar de fallar en silencio.
class ErrorConfiguracionApp extends StatelessWidget {
  /// Crea una instancia de [ErrorConfiguracionApp].
  const ErrorConfiguracionApp(this.mensaje, {super.key});
  /// Mensaje.
  final String mensaje;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              const Icon(Ic.settingsSuggest, size: 64, color: Color(0xFF2362B0)),
              const SizedBox(height: 16),
              const Text('Configuración incompleta', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              Text(mensaje, textAlign: TextAlign.center),
            ]),
          ),
        ),
      ),
    );
  }
}
