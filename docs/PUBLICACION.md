# Publicación de LavaYa (Unidad IV)

Ruta elegida: **GitHub Releases** con un **APK firmado** para Android. Es gratuita, deja un enlace verificable y
no requiere cuenta de tienda. Como alternativa para testers se describe Firebase App Distribution al final.

| Dato | Valor |
|---|---|
| Nombre visible | LavaYa |
| applicationId (Android) | `io.lavaya.app` (no cambiarlo: Firebase y las actualizaciones dependen de él) |
| Versión | `2.1.0+3` en `pubspec.yaml` (2.1.0 = versión visible, 3 = número de compilación) |
| Ícono | `assets/icon/app_icon.png` (1024 × 1024) ya aplicado en Android, iOS y Web |
| Pantalla de inicio | Lavadora nativa (Android 6-12+) que continúa en la animación de Flutter |
| Repositorio | https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n |

## 1. Lista previa (manual, secc. 2)

- [x] Nombre e identificador propios (se quitó `com.example`).
- [x] Versión y número de compilación incrementados para esta entrega.
- [x] Ícono propio en todas las plataformas (el ícono de notificaciones es una silueta blanca, como pide Android).
- [x] Pantalla de inicio sencilla y sin pantalla vacía.
- [x] Permisos revisados: solo internet, notificaciones y ubicación **con la app abierta**. La cámara no requiere
      permiso propio en Android (se usa la app de cámara del sistema); iOS muestra la razón al pedirla.
- [x] Aviso de privacidad dentro de la app (**Perfil → Términos y aviso de privacidad** y en el registro) y en
      [POLITICA_PRIVACIDAD.md](POLITICA_PRIVACIDAD.md).
- [x] Sin contraseñas, tokens ni claves privadas en el código: `env/*.json`, `google-services.json`,
      `key.properties`, `*.jks` y `*.keystore` están en `.gitignore`.

## 2. Crear la clave de firma (una sola vez)

En **PowerShell** (necesitas Java; Android Studio ya trae `keytool`):

```powershell
mkdir $HOME\claves
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
  -keystore $HOME\claves\lavaya-upload-keystore.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Te pedirá una contraseña y tus datos. **Escribe la contraseña tú y guárdala en un lugar seguro**: si pierdes el
archivo `.jks` o la contraseña no podrás publicar actualizaciones de la misma app.

> El keystore va en `C:\Users\<tú>\claves`, **fuera** del proyecto, y nunca se sube a GitHub.

## 3. Decirle a Gradle dónde está la clave

1. Copia `android/key.properties.example` como `android/key.properties`.
2. Escribe ahí tus datos reales:

```properties
storePassword=la-contraseña-que-elegiste
keyPassword=la-contraseña-que-elegiste
keyAlias=upload
storeFile=C:/Users/Diana Laura/claves/lavaya-upload-keystore.jks
```

`android/app/build.gradle.kts` lee ese archivo. Si no existe, la compilación avisa y firma con la clave de
depuración (sirve para probar, no para distribuir).

## 4. Compilar

```powershell
cd "C:\Users\Diana Laura\Documents\LavaYa-v8"
flutter clean
flutter pub get
flutter test
flutter build apk --release --dart-define-from-file=env/dev.json
```

El APK queda en `build\app\outputs\flutter-apk\app-release.apk`. Cópialo con el nombre de la versión:

```powershell
Copy-Item build\app\outputs\flutter-apk\app-release.apk LavaYa-2.1.0.apk
```

Para una tienda que pida **AAB**: `flutter build appbundle --release --dart-define-from-file=env/dev.json`.

> `--dart-define-from-file=env/dev.json` mete en el APK la URL y la clave **pública** (anon) de Supabase.
> La clave `service_role` nunca va ahí.

## 5. Probar antes de publicar

1. Instala `LavaYa-2.1.0.apk` en un teléfono real (cópialo por cable o desde Drive) y ábrelo.
2. Recorre: crear cuenta de cliente → pedir recolección → (administrador) asignar repartidor →
   (repartidor) evidencia de recolección → … → evidencia de entrega con código → calificar.
3. Revisa que la pantalla de inicio muestre la lavadora y que lleguen notificaciones.

## 6. Publicar en GitHub Releases

1. Sube el código (ver comandos de git en el README) para que el release apunte a la versión correcta.
2. En GitHub: **Releases → Draft a new release**.
3. **Choose a tag** → escribe `v2.1.0` → *Create new tag*.
4. Título: `LavaYa 2.1.0`.
5. Descripción: copia la sección 2.1.0 de [NOTAS_VERSION.md](NOTAS_VERSION.md) e incluye las instrucciones de
   instalación del README.
6. Arrastra **`LavaYa-2.1.0.apk`**. **No** adjuntes el `.jks`, `key.properties`, `env/dev.json` ni capturas con datos personales.
7. **Publish release**.
8. Abre el enlace en una ventana privada (sin sesión) y en el teléfono para comprobar que descarga.

Enlace para compartir: `https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest`

### Opcional: que GitHub compile el APK solo

El archivo `.github/workflows/publicar-apk.yml` compila y adjunta el APK cada vez que subes una etiqueta `v*`
(`git tag v2.1.0` y `git push origin v2.1.0`). Para usarlo, en **Settings → Secrets and variables → Actions**
crea estos secretos (nunca los escribas en archivos del repositorio):

| Secreto | Contenido |
|---|---|
| `ENV_DEV_JSON` | El contenido completo de `env/dev.json` |
| `GOOGLE_SERVICES_JSON` | El contenido de `android/app/google-services.json` (opcional: sin él no hay push) |
| `KEYSTORE_BASE64` | El `.jks` en base64: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$HOME\claves\lavaya-upload-keystore.jks"))` |
| `KEYSTORE_PASSWORD` | Contraseña del keystore |
| `KEY_ALIAS` | `upload` |

## 7. Actualizar la app después

1. Corrige y prueba.
2. Sube la versión en `pubspec.yaml` (por ejemplo `2.1.1+4`): el número después de `+` **siempre aumenta**.
3. Agrega la nueva sección a `NOTAS_VERSION.md`.
4. Compila **con la misma clave** y publica un nuevo release (`v2.1.1`). Así Android lo instala como
   actualización y no como otra app.

## Alternativa: Firebase App Distribution (testers)

El proyecto ya usa Firebase para las notificaciones. En la consola de Firebase: **App Distribution → Comenzar**,
sube el mismo APK, crea un grupo de testers e invítalos por correo. No es una tienda pública; sirve para que los
probadores reciban cada versión.

## Errores comunes

| Problema | Solución |
|---|---|
| `keytool` no se reconoce | Usa la ruta completa de la sección 2 o agrega `jbr\bin` de Android Studio al PATH |
| "App no instalada" al actualizar | El APK se firmó con otra clave. Desinstala la versión anterior o usa siempre la misma clave |
| La app abre con "Configuración incompleta" | Faltó `--dart-define-from-file=env/dev.json` al compilar |
| No llegan notificaciones | Falta `android/app/google-services.json` en la compilación |
| El enlace de descarga pide iniciar sesión | El repositorio es privado o el APK no se adjuntó al release |
