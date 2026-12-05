# LavaYa 2.1 · Lavandería a domicilio

App móvil (Flutter) para una lavandería con recolección y entrega a domicilio: **clientes** solicitan la
recolección, siguen al repartidor en el mapa y aceptan el precio final; **repartidores** atienden sus
recolecciones y entregas compartiendo su ubicación solo mientras van en ruta; **empleados** revisan, cotizan y
producen, y **administración** gestiona usuarios, repartidores, roles, servicios, prioridades y reportes. Backend real en **Supabase** (PostgreSQL, Auth, Storage, Realtime,
Edge Functions) y notificaciones push con **Firebase Cloud Messaging**.

> Instalación paso a paso: **[docs/INSTALACION.md](docs/INSTALACION.md)** ·
> Estados y reglas: **[docs/ESTADOS_Y_REGLAS.md](docs/ESTADOS_Y_REGLAS.md)** ·
> Publicación: **[docs/PUBLICACION.md](docs/PUBLICACION.md)** ·
> Privacidad: **[docs/POLITICA_PRIVACIDAD.md](docs/POLITICA_PRIVACIDAD.md)**

## Descargar e instalar (Android)

1. Abre **[Releases](https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest)** desde el teléfono.
2. Descarga el archivo **`LavaYa-<versión>.apk`** de la versión más reciente.
3. Ábrelo. Si Android lo pide, permite instalar apps **solo para el navegador o el administrador de archivos que usaste**, instala y vuelve a desactivar ese permiso.
4. Abre LavaYa y crea tu cuenta (siempre se crea como **cliente**).

Requisitos: Android 6.0 o superior y conexión a internet. Es una versión de prueba escolar; no está en Google Play.
Las cuentas de **repartidor** y **administración** las crea el administrador desde la app (ver tabla de abajo).

| Tipo de usuario | Cómo entra |
|---|---|
| Cliente | Se registra en **Crear cuenta** y confirma su correo |
| Repartidor | El administrador lo da de alta en **Repartidores → Nuevo repartidor** y le comparte su correo y contraseña |
| Administrador | Una cuenta registrada que se promueve en Supabase con `select privado.promover_a_administrador('correo');` |

**Cambiar de tipo de usuario en el mismo teléfono:** en **Perfil → Cambiar de usuario** aparecen las cuentas en las que
ya se entró (cliente, repartidor, administrador) y se cambia con un toque, sin volver a escribir la contraseña.
Con **Agregar otra cuenta** se entra con otra sin perder la actual. No se guarda ninguna contraseña: solo la sesión
de Supabase, cifrada en el Keystore del teléfono. Cambiar de cuenta no da permisos: cada cuenta conserva el rol que
le asignó administración y PostgreSQL lo sigue validando. **Cerrar sesión** quita la cuenta del teléfono.

## Qué incluye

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
```

Estado: **Riverpod** · Navegación: **GoRouter** · Backend: **supabase_flutter 2.x**.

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

## Capturas

Las imágenes de `screenshots/` corresponden a la versión 1 (almacenamiento local). Las capturas de la
versión 2.1 para la ficha de distribución se guardan en `docs/capturas/` (ver [docs/FICHA_DISTRIBUCION.md](docs/FICHA_DISTRIBUCION.md)).

## Publicación y versiones

- Ruta de distribución: **GitHub Releases** (APK firmado). Paso a paso en [docs/DISTRIBUCION.md](docs/DISTRIBUCION.md) (detalle técnico en [docs/PUBLICACION.md](docs/PUBLICACION.md)).
- Notas de cada versión: [docs/NOTAS_VERSION.md](docs/NOTAS_VERSION.md).
- Evidencias y pruebas con usuarios: [docs/EVIDENCIAS_PUBLICACION.md](docs/EVIDENCIAS_PUBLICACION.md) y [docs/PRUEBAS_USUARIOS.md](docs/PRUEBAS_USUARIOS.md).
- Seguridad: el repositorio no incluye `key.properties`, keystores (`.jks`), `env/*.json` ni `google-services.json`
  (`.gitignore`). La clave `anon` de Supabase es pública por diseño; la `service_role` nunca va en la app.
