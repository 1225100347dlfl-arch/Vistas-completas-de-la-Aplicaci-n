# LavaYa · Lavandería a domicilio

[![Versión](https://img.shields.io/badge/versión-2.1.0-1B55A0)](https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest)
![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter)
![Supabase](https://img.shields.io/badge/Supabase-PostgreSQL-3ECF8E?logo=supabase)
![Android](https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android)

**LavaYa** es una aplicación móvil para una lavandería con recolección y entrega a domicilio en Dolores Hidalgo,
Guanajuato. El cliente pide que pasen por su ropa, sigue al repartidor en el mapa, paga en efectivo o por
transferencia y califica el servicio. Todo desde el teléfono, sin llamadas ni mensajes sueltos.

La app tiene tres tipos de usuario con pantallas distintas. El **cliente** solicita recolecciones y da seguimiento
a sus pedidos. El **repartidor** atiende su ruta del día, comparte su ubicación solo mientras va en camino y toma
una foto como evidencia al recoger y al entregar. La **administración** gestiona usuarios, repartidores, servicios,
pagos y reportes. Las cuentas de repartidor y administrador solo las crea la administración.

Está hecha con **Flutter** y un backend real en **Supabase** (PostgreSQL, Auth, Storage, Realtime y Edge Functions),
con notificaciones push por **Firebase Cloud Messaging**. Las reglas importantes (quién ve qué pedido, cuándo puede
avanzar un estado, cuándo un pago se da por confirmado) se validan también en la base de datos con RLS y funciones
SQL, no solo en la interfaz.

> **Descarga:** [Releases → LavaYa-2.1.0.apk](https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest) ·
> Instalación técnica: [docs/INSTALACION.md](docs/INSTALACION.md) ·
> Estados y reglas: [docs/ESTADOS_Y_REGLAS.md](docs/ESTADOS_Y_REGLAS.md) ·
> Privacidad: [docs/POLITICA_PRIVACIDAD.md](docs/POLITICA_PRIVACIDAD.md)

## Características principales

1. **Recolección y entrega a domicilio.** Un asistente de 4 pasos para pedir servicio con fecha, hora, dirección guardada y notas para el repartidor. Muestra el precio estimado y después el precio final, cuando se pesa la ropa.
2. **Seguimiento en tiempo real.** Línea de tiempo del pedido y posición del repartidor en el mapa (OpenStreetMap), visible solo mientras el pedido va en ruta.
3. **Evidencias de reparto.** Al recoger y al entregar, el repartidor toma una foto con ubicación, hora, número de prendas y quién recibió. Sin evidencia no puede cerrar el tramo. El cliente dicta un **código de entrega** de 4 dígitos.
4. **Pagos claros.** Efectivo o tarjeta al entregar, con cálculo de cambio. Transferencia SPEI con datos para copiar y comprobante adjunto. Un pago solo cuenta cuando el personal lo confirma.
5. **Tres roles y cambio rápido de usuario.** Paneles distintos para cliente, repartidor y administrador. En **Perfil → Cambiar de usuario** se pasa entre las cuentas guardadas en el teléfono con un toque, cada una con sus propios permisos.
6. **Notificaciones push.** Avisos cuando el pedido cambia de estado, también con la app cerrada. Al tocarlos se abre el pedido.
7. **Calificación con estrellas.** Estrellas animadas (tocar o deslizar), etiquetas rápidas y comentario. La administración ve el promedio y los comentarios.
8. **Reportes y agenda.** Ventas por periodo, servicio y método de pago con gráficas, exportación a PDF y CSV, y una agenda de entregas de 14 días.

## Capturas de pantalla

| Pantalla de carga | Inicio del cliente | Nuevo pedido | Detalle del pedido |
|:---:|:---:|:---:|:---:|
| <img src="docs/screenshots/01-pantalla-de-carga.jpg" width="190" alt="Pantalla de carga con la lavadora animada"> | <img src="docs/screenshots/02-inicio-cliente.jpg" width="190" alt="Inicio del cliente con accesos rápidos"> | <img src="docs/screenshots/03-nuevo-pedido.jpg" width="190" alt="Confirmación de un nuevo pedido"> | <img src="docs/screenshots/04-detalle-pedido.jpg" width="190" alt="Detalle de un pedido con su seguimiento"> |

Las imágenes están en [`docs/screenshots/`](docs/screenshots). Las de `screenshots/` corresponden a la versión 1.

## Tecnologías

| Capa | Tecnología | Uso en LavaYa |
|---|---|---|
| Lenguaje y framework | **Dart 3** · **Flutter 3** (Material 3) | Interfaz para Android (también compila para iOS y web) |
| Estado | **flutter_riverpod 2.6** | Proveedores de datos, sesión y tema |
| Navegación | **go_router 18** | Rutas por rol y redirección según la sesión |
| Backend | **Supabase** (`supabase_flutter 2.12`) | PostgreSQL con RLS, Auth, Storage privado, Realtime y Edge Functions (Deno) |
| Notificaciones | **Firebase Cloud Messaging** (`firebase_messaging 17`) · `flutter_local_notifications` | Push en primer plano, en segundo plano y con la app cerrada |
| Mapas y GPS | `flutter_map 8` · `latlong2` · `geolocator 14` | Mapa de OpenStreetMap y ubicación del repartidor |
| Cámara y archivos | `image_picker` · `file_picker` | Fotos de evidencia y comprobantes |
| Seguridad local | `flutter_secure_storage 11` | Sesión cifrada con Android Keystore |
| Reportes | `pdf` · `printing` | Comprobantes y reportes en PDF |
| Pruebas | `flutter_test` · `integration_test` · SQL (PostgreSQL 16) | Pruebas unitarias, de widgets, de integración y 290 pruebas de RLS |
| Distribución | APK firmado · **GitHub Releases** | Plataforma de distribución elegida: gratis, sin revisión y en el mismo repositorio ([docs/DISTRIBUCION.md](docs/DISTRIBUCION.md)) |

## Instalación

### Opción A: instalar el APK (usuarios)

1. Abre **[Releases](https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest)** desde el teléfono.
2. Descarga el archivo **`LavaYa-<versión>.apk`** de la versión más reciente.
3. Ábrelo. Si Android lo pide, permite instalar apps **solo para el navegador o el administrador de archivos que usaste**, instala y vuelve a desactivar ese permiso.
4. Abre LavaYa y crea tu cuenta (siempre se crea como **cliente**).

Requisitos: Android 7.0 o superior y conexión a internet. Es una versión de prueba escolar; no está en Google Play.
Las cuentas de **repartidor** y **administración** las crea el administrador desde la app (ver [Tipos de usuario](#tipos-de-usuario)).


**Cambiar de tipo de usuario en el mismo teléfono:** en **Perfil → Cambiar de usuario** aparecen las cuentas en las que
ya se entró (cliente, repartidor, administrador) y se cambia con un toque, sin volver a escribir la contraseña.
Con **Agregar otra cuenta** se entra con otra sin perder la actual. No se guarda ninguna contraseña: solo la sesión
de Supabase, cifrada en el Keystore del teléfono. Cambiar de cuenta no da permisos: cada cuenta conserva el rol que
le asignó administración y PostgreSQL lo sigue validando. **Cerrar sesión** quita la cuenta del teléfono.

### Opción B: compilar el proyecto (desarrolladores)

Requisitos: Flutter 3.x estable, Android Studio o el SDK de Android, y un proyecto de Supabase.

```bash
# 1. Clonar el repositorio
git clone https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n.git
cd Vistas-completas-de-la-Aplicaci-n

# 2. Instalar dependencias
flutter pub get

# 3. Configurar las claves públicas de Supabase (no se suben al repositorio)
cp env/dev.example.json env/dev.json      # y edita SUPABASE_URL y SUPABASE_ANON_KEY

# 4. Crear la base de datos: ejecuta supabase/reinicio/2_todas_las_migraciones.sql en el SQL Editor

# 5. Ejecutar en un teléfono o emulador
flutter run --dart-define-from-file=env/dev.json

# 6. Generar el APK de publicación (requiere android/key.properties con tu clave de firma)
flutter build apk --release --dart-define-from-file=env/dev.json
```

Para las notificaciones push, coloca tu `android/app/google-services.json` de Firebase. La guía completa, con
Firebase, Edge Functions y la clave de firma, está en [docs/INSTALACION.md](docs/INSTALACION.md).

## Estructura

```
lib/
├── core/            configuración (entorno), tema claro/oscuro, router, validaciones, formatos, errores
├── dominio/         entidades, reglas (estados, permisos, asistente) e interfaces de repositorio
├── datos/           repositorios Supabase, sesión cifrada, Realtime
├── servicios/       push (FCM + notificaciones locales), archivos, exportación de reportes
└── presentacion/    proveedores Riverpod, componentes reutilizables y pantallas por módulo
supabase/
├── migrations/      12 migraciones SQL reproducibles
├── functions/       enviar-push (FCM HTTP v1), admin-usuarios, crear-pago y webhook-pago (PayPal)
└── tests/           pruebas SQL de RLS y reglas de negocio
test/                pruebas unitarias y de widgets (repositorios en memoria)
integration_test/    flujo completo contra un proyecto Supabase de pruebas
docs/                guías (instalación, publicación, distribución), política de privacidad y notas de versión
└── screenshots/     capturas de la versión 2.1.0 que se muestran en este README
android/             configuración de Android: identificador io.lavaya.app, ícono, splash y firma
env/                 plantillas de configuración (los archivos reales no se suben al repositorio)
```

Estado: **Riverpod** · Navegación: **GoRouter** · Backend: **supabase_flutter 2.x**.

## Documentación del código (dartdoc)

**Todo el código público de `lib/` está documentado** con comentarios `///` en formato dartdoc: clases,
constructores, campos, getters, métodos, valores de enum y proveedores. Cada comentario explica qué hace el
elemento, nombra sus parámetros entre corchetes (`[actual]`) y, en las funciones clave, incluye ejemplos de uso.

- La regla `public_member_api_docs` está activa en `analysis_options.yaml`, así que `flutter analyze` avisa si
  algo público queda sin documentar. Hoy marca **0** pendientes.
- Para generar la documentación en HTML ejecuta `dart doc` en la raíz del proyecto; el resultado queda en
  `doc/api/index.html` (esa carpeta no se sube al repositorio).

**Ejemplo 1: regla de evidencias** (`lib/dominio/entidades/evidencia.dart`)

~~~dart
/// Qué evidencia hace falta para que el repartidor pase de [actual] a
/// [destino]. Devuelve `null` si ese cambio no necesita foto.
///
/// La base de datos aplica la misma regla en `cambiar_estado_pedido`, así que
/// aunque alguien salte la interfaz, el pedido no avanza sin evidencia.
///
/// ```dart
/// evidenciaRequerida('en_recoleccion', 'en_revision'); // TipoEvidencia.recoleccion
/// evidenciaRequerida('en_camino', 'entregado');        // TipoEvidencia.entrega
/// evidenciaRequerida('listo', 'en_camino');            // null
/// ```
TipoEvidencia? evidenciaRequerida(String actual, String destino) {
  if (actual == 'en_recoleccion' && (destino == 'en_revision' || destino == 'en_produccion')) {
    return TipoEvidencia.recoleccion;
  }
  if (actual == 'en_camino' && destino == 'entregado') return TipoEvidencia.entrega;
  return null;
}
~~~

**Ejemplo 2: redirección por rol** (`lib/core/router/app_router.dart`)

~~~dart
/// Decide a dónde ir según el [estado] de la sesión, el [nivel] del rol y la
/// [ubicacion] actual. Devuelve `null` si puede quedarse donde está. Es una
/// función pura, así que se prueba sin levantar la app.
///
/// ```dart
/// redirigir(EstadoSesion.sinSesion, null, '/pedidos');              // '/login'
/// redirigir(EstadoSesion.autenticado, NivelRol.cliente, '/login');  // '/inicio'
/// redirigir(EstadoSesion.autenticado, NivelRol.cliente, '/usuarios'); // '/inicio'
/// ```
String? redirigir(EstadoSesion estado, NivelRol? nivel, String ubicacion,
    {bool bienvenidaPendiente = false}) { ... }
~~~

**Ejemplo 3: comentario de la calificación** (`lib/presentacion/componentes/estrellas.dart`)

~~~dart
/// Une las [etiquetas] elegidas y el [texto] escrito en un solo comentario de
/// máximo 500 caracteres (lo que permite la base de datos). Devuelve `null`
/// si no hay nada que guardar.
///
/// ```dart
/// componerComentario(['Puntual', 'Ropa impecable'], 'Muy amables');
/// // 'Puntual · Ropa impecable\nMuy amables'
///
/// componerComentario([], '   '); // null
/// ```
String? componerComentario(Iterable<String> etiquetas, String texto) { ... }
~~~

## Tipos de usuario

| Tipo de usuario | Cómo entra |
|---|---|
| Cliente | Se registra en **Crear cuenta** y confirma su correo |
| Repartidor | El administrador lo da de alta en **Repartidores → Nuevo repartidor** y le comparte su correo y contraseña |
| Administrador | Una cuenta registrada que se promueve en Supabase con `select privado.promover_a_administrador('correo');` |

## Detalle de funciones

| Área | Implementación |
|---|---|
| Autenticación | Supabase Auth (registro con confirmación por correo, inicio de sesión, recuperar y cambiar contraseña por deep link). Sesión cifrada con `flutter_secure_storage`. Registro siempre como Cliente |
| Roles y permisos | Administrador, Empleado, **Repartidor** y Cliente, más roles personalizados que heredan un nivel. RLS en las 18 tablas, privilegios por columna, operaciones sensibles solo por funciones SQL. El repartidor solo ve sus pedidos asignados y, del cliente, solo nombre, teléfono y dirección |
| Cambio de usuario | Botón en Perfil para pasar entre las cuentas guardadas en el teléfono (cliente, repartidor, administrador) sin contraseña, y accesos rápidos en el inicio de sesión. Solo guarda el token de sesión cifrado; los permisos siguen siendo los de cada cuenta |
| Registro | El registro público siempre crea una cuenta de cliente; las cuentas de repartidor y administración las da de alta el administrador (nadie puede darse permisos a sí mismo) |
| Evidencias de reparto | Al recoger y al entregar, el repartidor toma una foto (con ubicación, hora, prendas y quién recibió); sin evidencia no puede cerrar el tramo. El cliente dicta un **código de entrega** de 4 dígitos que solo él ve |
| Recolección a domicilio | Fecha y hora de recolección (un solo dato), notas para el repartidor, precio estimado copiado al solicitar y precio final tras revisar la ropa, estados "Recolección en curso" y "En camino" |
| Repartidores | Panel propio (por recoger, por entregar, en ruta, entregados hoy), disponibilidad, botones de ruta, cómo llegar, llamar al cliente, cobro en efectivo o terminal. Administración: lista con estado operativo, alta, disponibilidad y asignación a pedidos |
| Seguimiento con mapa | El cliente ve la posición reciente del repartidor (OpenStreetMap) solo mientras su pedido está en ruta, más la línea de tiempo. Las posiciones se guardan con fecha y hora y se borran a los 7 días |
| Direcciones | Alias, calle y número, colonia, referencias y ubicación en el mapa (tocar el mapa o "usar mi ubicación"); baja lógica |
| Catálogo | Servicios con descripción y precio estimado para el cliente; formulario de administración |
| Usuarios | Lista con búsqueda y filtros; alta (Edge Function con `service_role`), edición, activar/desactivar |
| Servicios | Crear, editar, desactivar; precio de referencia y tiempos de producción |
| Pedidos | Asistente de 4 pasos con validaciones contextuales, borradores, varios detalles (cantidad, tamaño, material, acabado, especificaciones), dirección de entrega, filtros por estado y fecha |
| Archivos | Bucket privado, validación de extensión, MIME, firma del contenido y tamaño configurable; descarga con URL firmada de 10 min |
| Cotizaciones | Versiones, desglose por servicio, aceptar/rechazar con fecha y usuario; una aceptada no se modifica |
| Métodos de pago | Efectivo y tarjeta al entregar (los registra el personal), transferencia SPEI (datos con botón de copiar; el cliente informa la referencia y adjunta la captura, y el personal la verifica) y **PayPal** (cuenta PayPal o tarjeta; el servidor captura el cobro y lo verifica con la API de PayPal antes de marcarlo pagado). Saldo, estado de cobro y reportes por método |
| Notificaciones | Centro de notificaciones en tiempo real (sincronizado entre dispositivos), contador de no leídas, push FCM en primer plano, segundo plano y app cerrada; al tocar abre el pedido |
| Centro inteligente | Línea de progreso animada con fechas reales, estimador de entrega con datos reales (o "pendiente de confirmación"), repetir pedido revalidando servicios, centro de actividad, prioridad, asistente |
| Dashboards | Distintos por rol, con datos en tiempo real. Cliente: pedido activo destacado con estado y tiempo estimado, accesos rápidos (solicitar recolección, mis pedidos, direcciones, precios). Administración: pedidos en ruta, repartidores disponibles, pedidos sin repartidor, satisfacción y pagos por verificar |
| Calificaciones | Una por pedido entregado: estrellas animadas (tocar o deslizar), etiquetas rápidas y comentario; lista y promedio para el personal |
| Agenda de entregas | Calendario de 14 días para el personal con la carga estimada de cada día frente a la capacidad, filtro "solo míos" |
| Recordatorios automáticos | Cada hora (pg_cron): cotización sin responder (48 h), pedido listo sin recoger (24 h), transferencia sin verificar (24 h) y entregas de mañana; nunca se repiten |
| Comprobante PDF | Servicios, total aprobado, pagos confirmados y saldo; se comparte desde el detalle (no es factura fiscal) |
| Bienvenida | Tres pantallas la primera vez que se abre la app |
| Reportes | Por periodo, estado, cliente, servicio y método de pago, con satisfacción de clientes; gráficas y tablas; exportar PDF y copiar CSV para Excel. Distingue ventas aprobadas, cobrado y cotizaciones pendientes |
| UX/UI | Íconos de línea sencillos (Lucide) en toda la app, Material 3, modo claro/oscuro/sistema, navegación inferior en teléfono y riel lateral en tableta, estados de carga/vacío/error, confirmaciones, prevención de envíos duplicados, mensajes de error en español |
| Conservado de LavaYa 1 | Direcciones guardadas, calificación del servicio, repartidores, cancelación con motivo, historial |

## Verificación realizada

- **SQL**: las 12 migraciones se aplicaron sobre PostgreSQL 16 local (con un sustituto mínimo de `auth`/`storage`)
  y la batería `supabase/tests/01_pruebas_rls_y_reglas.sql` pasó **290/290** pruebas (accesos cruzados entre
  clientes, escalamiento de rol, transiciones inválidas, doble aceptación, archivos, notificaciones sin duplicados,
  pagos sin confirmación, recordatorios sin duplicados, y la ruta completa del repartidor: solo ve lo asignado,
  la ubicación solo se comparte y se ve en ruta, otro cliente u otro repartidor no la ven, retención de 7 días,
  cobro contra entrega, precio estimado y precio final por separado, evidencias de recolección y entrega, código de entrega y comprobantes).
- **Dart/Flutter**: `dart analyze` contra el código fuente real de Flutter estable y de todos los paquetes:
  **0 errores, 0 advertencias** en `lib/`, `test/` e `integration_test/` (incluye `flutter_map`, `latlong2` y `geolocator`).
- **Pruebas de dominio**: 39/39 ejecutadas.
- **Edge Functions**: verificadas con `deno check`.
- **Pendiente de ejecutar en tu equipo**: `flutter test`, compilación de Android y la integración real con
  Supabase y Firebase (ver docs/INSTALACION.md). Las pruebas de widgets y de integración están escritas y
  tipadas, pero no se pudieron ejecutar en el entorno donde se desarrolló (sin motor de Flutter ni cuentas).

## Publicación y versiones

- Ruta de distribución: **GitHub Releases** (APK firmado). Paso a paso en [docs/DISTRIBUCION.md](docs/DISTRIBUCION.md) (detalle técnico en [docs/PUBLICACION.md](docs/PUBLICACION.md)).
- Notas de cada versión: [docs/NOTAS_VERSION.md](docs/NOTAS_VERSION.md).
- Evidencias y pruebas con usuarios: [docs/EVIDENCIAS_PUBLICACION.md](docs/EVIDENCIAS_PUBLICACION.md) y [docs/PRUEBAS_USUARIOS.md](docs/PRUEBAS_USUARIOS.md).
- Seguridad: el repositorio no incluye `key.properties`, keystores (`.jks`), `env/*.json` ni `google-services.json`
  (`.gitignore`). La clave `anon` de Supabase es pública por diseño; la `service_role` nunca va en la app.

## Autoría

Proyecto de la asignatura **Desarrollo de Aplicaciones Móviles** (Unidad IV, publicación de aplicaciones móviles),
Universidad Tecnológica del Norte de Guanajuato, grupo GTID244.

- Diana Laura Flores López
