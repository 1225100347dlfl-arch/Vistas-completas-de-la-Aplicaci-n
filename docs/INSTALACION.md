# Instalación y configuración

Orden recomendado: **1) Supabase → 2) App Flutter → 3) Firebase (push) → 4) Pruebas**.
La app funciona sin el paso 3 (sin notificaciones push; las notificaciones internas y en tiempo real sí funcionan).

---

## 1. Supabase

### 1.1 Crear el proyecto
1. En <https://supabase.com/dashboard> crea un proyecto (región cercana, por ejemplo `us-east-1`).
2. En **Project Settings → API** copia:
   - **Project URL** → `SUPABASE_URL`
   - **anon / publishable key** → `SUPABASE_ANON_KEY` (la única clave que va en la app)
   - **service_role / secret key** → solo para Edge Functions. **Nunca** en Flutter.

### 1.2 Aplicar las migraciones (esquema, RLS, Storage, Realtime, datos iniciales)

Opción A — **Supabase CLI** (recomendada, reproducible):
```bash
npm i -g supabase            # o: brew install supabase/tap/supabase
supabase login
supabase link --project-ref <ref-del-proyecto>
supabase db push             # aplica supabase/migrations/*.sql en orden
```

Opción B — **SQL Editor** del panel: ejecuta, en este orden, el contenido de:

| Archivo | Qué crea |
|---|---|
| `supabase/migrations/20261127000001_esquema.sql` | 17 tablas, claves, restricciones e índices |
| `supabase/migrations/20261127000002_funciones.sql` | permisos, máquina de estados, triggers, RPC, estimador, dashboard, reportes |
| `supabase/migrations/20261127000003_seguridad_rls.sql` | privilegios por columna y políticas RLS |
| `supabase/migrations/20261127000004_storage_realtime_push.sql` | bucket privado, políticas de Storage, Realtime, disparo de push |
| `supabase/migrations/20261127000005_datos_iniciales.sql` | roles, servicios de ejemplo y configuración |
| `supabase/migrations/20261127000006_metodos_pago.sql` | métodos de pago, registro y verificación de pagos |
| `supabase/migrations/20261127000007_recordatorios_agenda_satisfaccion.sql` | recordatorios automáticos (pg_cron cada hora), agenda de entregas y satisfacción |
| `supabase/migrations/20261127000008_repartidor_ruta_ubicacion.sql` | tipo de usuario Repartidor, recolección a domicilio, estados de ruta, ubicación del repartidor (borrado a los 7 días), direcciones con mapa |

| `supabase/migrations/20261127000010_pago_en_linea_paypal.sql` | pago con PayPal: datos del cobro, registro idempotente del resultado (solo servidor), avisos |
| `supabase/migrations/20261127000009_solicitudes_rol.sql` | en el registro se elige Cliente, Repartidor o Administrador; los dos últimos quedan como solicitud que aprueba administración |

> **¿Ya tenías aplicadas las anteriores?** Ejecuta solo las que te falten, en orden y una sola vez.

> `supabase/tests/00_stub_supabase_local.sql` es **solo** para PostgreSQL local. No lo ejecutes en Supabase.

### 1.2.0 Recordatorios automáticos
La migración 7 programa `public.enviar_recordatorios()` cada hora con **pg_cron**. Si tu proyecto no tiene la extensión activa, actívala en **Database → Extensions → pg_cron** y vuelve a ejecutar la migración 7. Para probarlo a mano: `select public.enviar_recordatorios();` (devuelve cuántos avisos creó; nunca repite uno).

La migración 8 también programa `public.purgar_ubicaciones()` a diario (3:17) para borrar las posiciones
del repartidor con más de 7 días.

### 1.2.0.1 Repartidores
Como administrador: **Repartidores → Nuevo repartidor** (abre el alta de usuario con el rol *Repartidor*).
El repartidor entra con su correo y ve solo los servicios que le asignes desde el detalle del pedido
(**Asignar repartidor**). Para compartir su ubicación necesita dar permiso de ubicación y tener la app abierta
durante el trayecto (no se usa ubicación en segundo plano).

> Los mapas usan mosaicos públicos de OpenStreetMap, adecuados para pruebas y poco tráfico. Para producción
> con muchos usuarios conviene un proveedor de mosaicos (MapTiler, Stadia, etc.) cambiando `urlTemplate`
> en `lib/presentacion/componentes/mapa.dart`.

### 1.2.0.2 Evidencias y comprobantes (migración 12)
La migración 12 crea el bucket privado `evidencias` (fotos de recolección y entrega, y capturas de transferencias), la tabla `evidencias_reparto` y el código de entrega. Si tu base ya tenía las migraciones 1 a 11, ejecuta solo `supabase/migrations/20261130000012_evidencias_y_comprobantes.sql` en el **SQL Editor**. La app necesita esta migración para avisar transferencias.

### 1.2.1 Cuenta para transferencias
Entra a la app como administrador → **Configuración** → *Cuenta para transferencias (SPEI)* y captura banco, titular y CLABE (18 dígitos). Sin esos datos, los clientes que elijan transferencia verán un aviso para escribirte.

### 1.3 Autenticación
**Authentication → URL Configuration**:
- *Site URL*: `io.lavaya.app://login-callback`
- *Redirect URLs*: agrega `io.lavaya.app://login-callback` y `io.lavaya.app://reset-password`

**Authentication → Providers → Email**: habilitado. Recomendado: *Confirm email* activado y
contraseña mínima de 8 caracteres. Para producción configura tu propio SMTP (el de Supabase tiene límite de envíos).

### 1.4 Primer administrador
El registro público **siempre** crea clientes. Para tener el primer administrador:
1. Regístrate desde la app con tu correo.
2. En el **SQL Editor** ejecuta:
   ```sql
   select privado.promover_a_administrador('tu-correo@ejemplo.com');
   ```
   (Esta función no es accesible desde la app.) Después, ese administrador crea empleados desde **Usuarios**.

### 1.5 Edge Functions
```bash
supabase functions deploy admin-usuarios --no-verify-jwt   # valida es_admin() dentro de la función
supabase functions deploy enviar-push --no-verify-jwt
```
Secretos (Project Settings → Edge Functions → Secrets, o CLI):
```bash
supabase secrets set PUSH_WEBHOOK_SECRET="$(openssl rand -hex 32)"
supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(base64 -w0 cuenta-servicio.json)"   # ver sección 3
```
`SUPABASE_URL`, `SUPABASE_ANON_KEY` y `SUPABASE_SERVICE_ROLE_KEY` ya existen dentro de las Edge Functions.

### 1.6 Conectar la base con la función de push
En el SQL Editor (usa el **mismo** valor que `PUSH_WEBHOOK_SECRET`):
```sql
insert into privado.ajustes (clave, valor) values
  ('push_url', 'https://<ref>.supabase.co/functions/v1/enviar-push'),
  ('push_secret', '<PUSH_WEBHOOK_SECRET>')
on conflict (clave) do update set valor = excluded.valor;
```
Opcional (reintentos): crea un *Cron job* (Integrations → Cron) cada 5 minutos que haga
`POST` a `enviar-push` con el encabezado `x-push-secret` y el cuerpo `{"procesar_pendientes": true}`.

### 1.7 Verificar
- **Advisors → Security**: no debe haber tablas sin RLS.
- Las pruebas de `supabase/tests/01_pruebas_rls_y_reglas.sql` pueden ejecutarse en una **rama** o proyecto de pruebas (crean usuarios ficticios).

---

## 1.8 Pago con PayPal (opcional)

El cliente toca **Pagar con PayPal**, aprueba el pago en la página de PayPal (con su cuenta o con tarjeta) y
vuelve a la app. La función `webhook-pago` **captura el cobro en PayPal y revisa la respuesta de PayPal**
(estado, monto, moneda y pedido) antes de registrarlo; la app no puede marcar nada como pagado.

1. Entra a <https://developer.paypal.com> con tu cuenta PayPal → **Apps & Credentials**.
2. Deja seleccionado **Sandbox** (pruebas) → **Create App** → nombre `LavaYa`, tipo *Merchant* → **Create App**.
3. Copia el **Client ID** y el **Secret**.
4. Supabase → **Edge Functions → Secrets** → agrega:
   - `PAYPAL_CLIENT_ID` = Client ID
   - `PAYPAL_CLIENT_SECRET` = Secret
   - `PAYPAL_ENTORNO` = `sandbox` (cuando cobres de verdad: `live` con las credenciales de **Live**)
5. Sube las funciones `crear-pago` y `webhook-pago` (código en `supabase/functions/`) igual que las otras, y en
   **Settings** de cada una apaga **Verify JWT with legacy secret**.
6. En el **SQL Editor**:
   ```sql
   insert into privado.ajustes (clave, valor) values ('pago_en_linea', 'paypal')
   on conflict (clave) do update set valor = excluded.valor;
   ```
7. En la app, como administrador → **Configuración → Métodos de pago** → activa **PayPal**.
8. (Opcional) En developer.paypal.com → tu app → **Webhooks → Add Webhook**: URL
   `https://<ref>.supabase.co/functions/v1/webhook-pago`, eventos *Payment capture completed / denied / refunded /
   pending*. Sirve para que los reembolsos y cobros pendientes se actualicen solos.

**Probar sin dinero real:** en developer.paypal.com → **Testing Tools → Sandbox Accounts** hay una cuenta
*Personal* (comprador) de prueba. Al pagar en la app inicia sesión en PayPal con ese correo y su contraseña
(la ves en *View/Edit Account*). No se mueve dinero real. Si el pedido no se marca pagado, revisa
**Edge Functions → webhook-pago → Logs**.

## 2. App Flutter

Requisitos: Flutter estable reciente (probado contra el código fuente de Flutter de noviembre de 2026, Dart 3.14) y Android SDK.

```bash
cp env/dev.example.json env/dev.json     # y pon tus valores reales
flutter pub get
flutter run --dart-define-from-file=env/dev.json
```

| Variable | Dónde | Descripción |
|---|---|---|
| `SUPABASE_URL` | `env/dev.json` | URL del proyecto |
| `SUPABASE_ANON_KEY` | `env/dev.json` | Clave pública (anon/publishable). La app se niega a arrancar si detecta una clave `service_role` |
| `PUSH_WEBHOOK_SECRET` | Secretos de Edge Functions + `privado.ajustes` | Protege la función `enviar-push` |
| `FIREBASE_SERVICE_ACCOUNT` | Secretos de Edge Functions | JSON (o base64) de la cuenta de servicio de Firebase |

`env/*.json` y `google-services.json` están en `.gitignore`.

Si `flutter pub get` reporta conflictos de versiones con tu versión de Flutter, ejecuta
`flutter pub upgrade --major-versions` y vuelve a compilar.

---

## 3. Firebase Cloud Messaging (push en Android)

1. En <https://console.firebase.google.com> crea un proyecto (Analytics opcional).
2. **Agregar app → Android** con el paquete **`io.lavaya.app`** (es el `applicationId` de `android/app/build.gradle.kts`).
3. Descarga `google-services.json` y colócalo en **`android/app/google-services.json`**.
   El plugin de Google Services se aplica automáticamente cuando el archivo existe.
4. **Project settings → Cloud Messaging**: verifica que la *Firebase Cloud Messaging API (V1)* esté habilitada.
5. **Project settings → Service accounts → Generate new private key**: descarga el JSON y guárdalo
   como secreto `FIREBASE_SERVICE_ACCOUNT` (paso 1.5). **Este archivo nunca va en la app ni en git.**
6. Instala la app en un teléfono o emulador **con Google Play**, inicia sesión y acepta el permiso de notificaciones.
   El token se guarda en la tabla `dispositivos`.

Cómo funciona: un cambio (p. ej. nueva cotización) → trigger inserta en `notificaciones` → `pg_net` llama
a `enviar-push` → la función firma un token OAuth con la cuenta de servicio y envía por la API HTTP v1 de FCM
a cada dispositivo activo del usuario. Tokens vencidos (`UNREGISTERED`) se desactivan solos.
Al tocar el aviso se abre el pedido (primer plano, segundo plano o app cerrada).

---

## 4. Pruebas

```bash
flutter test                                  # unitarias y de widgets (sin red)
flutter test integration_test --dart-define-from-file=env/pruebas.json   # contra Supabase de pruebas
```
Pruebas SQL de seguridad (PostgreSQL local, sin Supabase):
```bash
createdb lavaya_pruebas
psql -d lavaya_pruebas -f supabase/tests/00_stub_supabase_local.sql
for f in supabase/migrations/*.sql; do psql -v ON_ERROR_STOP=1 -d lavaya_pruebas -f "$f"; done
psql -d lavaya_pruebas -f supabase/tests/01_pruebas_rls_y_reglas.sql
```
