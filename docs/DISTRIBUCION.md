# Distribución de LavaYa — Unidad IV

**Asignatura:** Desarrollo de Aplicaciones Móviles · **Institución:** UTNG
**Aplicación:** LavaYa 2.1.0 (compilación 3) · **Ruta de distribución:** GitHub Releases (APK firmado)
**Repositorio:** https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n

Cada paso dice qué hacer, qué debe salir y qué evidencia guardar (📸). Todos los comandos se escriben en
**PowerShell** dentro de la carpeta del proyecto, salvo que se indique otra.

---

## Paso 1. Abrir el proyecto y descargar dependencias

```powershell
cd "C:\Users\Diana Laura\Documents\LavaYa-v8"
flutter pub get
```

**Resultado esperado:** termina con `Got dependencies!` sin errores.

## Paso 2. Probar la app antes de compilar

Conecta el celular (depuración USB activada) o abre un emulador:

```powershell
flutter run --dart-define-from-file=env/dev.json
```

Recorre: abrir la app (lavadora) → crear cuenta de cliente → pedir recolección → seguimiento → perfil.
Corrige cualquier error antes de seguir.

**Resultado esperado:** la app abre y funciona en el dispositivo.

## Paso 3. Revisar nombre, identificador y versión

Ya están configurados; solo confirma:

| Dato | Dónde | Valor |
|---|---|---|
| Nombre visible | `android/app/src/main/AndroidManifest.xml` | `LavaYa` |
| applicationId | `android/app/build.gradle.kts` | `io.lavaya.app` |
| Versión | `pubspec.yaml` | `version: 2.1.0+3` |
| Ícono | `assets/icon/app_icon.png` | Lavadora sobre fondo azul |

> El número después de `+` debe aumentar en cada nueva entrega (2.1.1+4, 2.2.0+5…).

## Paso 4. Crear la clave de firma (una sola vez)

```powershell
mkdir $HOME\claves
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkey -v `
  -keystore $HOME\claves\lavaya-upload-keystore.jks `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Te pedirá una contraseña (escríbela dos veces) y datos como nombre, organización (UTNG), ciudad (Dolores
Hidalgo), estado (Guanajuato) y país (MX). Al final escribe `sí` o `yes`.

**Resultado esperado:** existe el archivo `C:\Users\Diana Laura\claves\lavaya-upload-keystore.jks`.

> ⚠️ Guarda una copia del `.jks` y la contraseña en un lugar seguro. Sin ellos no se pueden publicar
> actualizaciones. **Nunca** los subas a GitHub ni los adjuntes al release.

## Paso 5. Configurar la firma en el proyecto

1. Copia `android\key.properties.example` y renómbralo como `android\key.properties`.
2. Ábrelo y escribe tus datos:

```properties
storePassword=TU_CONTRASEÑA
keyPassword=TU_CONTRASEÑA
keyAlias=upload
storeFile=C:/Users/Diana Laura/claves/lavaya-upload-keystore.jks
```

3. Comprueba que Git lo ignora (no debe aparecer en la lista):

```powershell
git status --short | Select-String key.properties
```

## Paso 6. Compilar el APK de publicación 📸

```powershell
flutter clean
flutter pub get
flutter build apk --release --dart-define-from-file=env/dev.json
```

**Resultado esperado:** `√ Built build\app\outputs\flutter-apk\app-release.apk`.

📸 **Evidencia 1:** captura de la terminal con el comando y el mensaje `Built`.

Copia el APK con el nombre de la versión:

```powershell
Copy-Item build\app\outputs\flutter-apk\app-release.apk LavaYa-2.1.0.apk
```

📸 **Evidencia 2:** captura del archivo `LavaYa-2.1.0.apk` en la carpeta (con su tamaño).

## Paso 7. Instalar y probar el APK 📸

1. Pasa `LavaYa-2.1.0.apk` al celular (cable, Drive o correo).
2. Ábrelo; si Android lo pide, permite instalar desde esa app y luego vuelve a desactivar el permiso.
3. Si ya tenías LavaYa instalada desde el cable (otra firma), desinstálala primero.
4. Abre la app y realiza la función principal: pedir una recolección.

📸 **Evidencia 3:** captura del celular con LavaYa instalada y abierta.

## Paso 8. Subir el código a GitHub

```powershell
cd "C:\Users\Diana Laura\Documents\Vistas-completas-de-la-Aplicaci-n"
git fetch "C:\Users\Diana Laura\Documents\LavaYa-2.1.0.bundle" main
git reset --hard FETCH_HEAD
git push --force origin main
```

Revisión de seguridad (las dos líneas **no deben mostrar nada**):

```powershell
git ls-files | Select-String -Pattern "key.properties$|\.jks|\.keystore|env/dev.json|google-services.json"
git log --all --name-only --format="" | Select-String -Pattern "key.properties$|\.jks|\.keystore|env/dev.json"
```

📸 **Evidencia 6:** captura de la revisión sin resultados y del `.gitignore`.

## Paso 9. Crear el release en GitHub

1. Abre el repositorio → **Releases** → **Draft a new release**.
2. **Choose a tag:** escribe `v2.1.0` → *Create new tag: v2.1.0 on publish*.
3. **Release title:** `LavaYa 2.1.0`.
4. **Descripción:** pega el contenido de `docs/NOTAS_VERSION.md`.
5. Arrastra **`LavaYa-2.1.0.apk`** a *Attach binaries*. No adjuntes el `.jks`, `key.properties` ni `env`.
6. Clic en **Publish release**.

## Paso 10. Probar el enlace de descarga 📸

Abre en una **ventana privada** (sin sesión) y en el celular:

`https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest`

**Resultado esperado:** se ve el release y el APK se descarga sin iniciar sesión.

📸 **Evidencia 4:** captura del release abierto en la ventana privada.

## Paso 11. Capturas de la app y ficha de distribución 📸

1. Toma las 10 capturas de la lista de `docs/FICHA_DISTRIBUCION.md` con cuentas de prueba y direcciones
   ficticias (sin datos personales reales).
2. Guárdalas en `docs\capturas\` y súbelas al repositorio:

```powershell
git add docs/capturas
git commit -m "Capturas de la version 2.1.0"
git push origin main
```

📸 **Evidencias 7 y 8:** ficha de distribución y capturas.

## Paso 12. Pruebas con 3 usuarios (reto) 📸

Con el guion de `docs/PRUEBAS_USUARIOS.md`, pide a 3 compañeros (A, B, C) que instalen el APK desde el enlace
y realicen las tareas. Anota en la plantilla si las completaron, qué problema tuvieron y qué mejorarías.

📸 **Evidencia 9:** tabla de las 3 pruebas llena.

## Paso 13. Pruebas con 20 usuarios (actividad)

1. Crea un Google Form con las preguntas C1–C10 y las 2 abiertas de `docs/PRUEBAS_USUARIOS.md`.
2. Aplica las 5 tareas a 20 personas (U01–U20), de 10 a 15 minutos cada una, con consentimiento.
3. Llena la hoja de resultados, calcula porcentajes y promedios, y escribe el plan de mejora.

## Paso 14. Si corriges algo: nueva versión

1. Corrige y prueba.
2. Sube la versión en `pubspec.yaml` (ejemplo `2.1.1+4`) y agrega la sección en `NOTAS_VERSION.md`.
3. Repite los pasos 6 a 10 con la **misma clave** y el tag `v2.1.1`.

---

## Documentos que se entregan en Classroom

### Entrega 1 — Reto de publicación (10 puntos)
**Archivo:** `ApellidoPaternoMaternoNombre-EvidenciasPublicacion-U4.pdf` (plantilla: `EVIDENCIAS_PUBLICACION`)

| N.º | Evidencia | Paso |
|---|---|---|
| 1 | Compilación exitosa | 6 |
| 2 | APK generado | 6 |
| 3 | Instalación en el celular | 7 |
| 4 | Enlace probado sin sesión | 10 |
| 5 | README del repositorio | 8 |
| 6 | `.gitignore` y revisión de seguridad | 8 |
| 7 | Ficha de distribución | 11 |
| 8 | Capturas de la app | 11 |
| 9 | Pruebas con 3 usuarios | 12 |
| — | Bitácora de problemas, reflexión final y declaración de seguridad | — |

### Entrega 2 — Pruebas con 20 usuarios (10 puntos)
**Archivo:** `ApellidoPaternoMaternoNombre-Pruebas20-U4.pdf` (2 a 3 páginas; plantilla: `PLANTILLA_PRUEBAS_20_USUARIOS`)

- Enlace al Google Form o a las hojas de evidencia.
- Hoja de resultados de U01 a U20 (anónima).
- Análisis: % de tareas sin ayuda, promedio por criterio, comparación por experiencia, 3 problemas más frecuentes.
- Plan de mejora y reflexión breve.

### Lista de cotejo antes de entregar

- [ ] La app compila e instala; la función principal funciona.
- [ ] El enlace del release descarga el APK sin iniciar sesión.
- [ ] README con instrucciones de instalación y distribución.
- [ ] Sin `key.properties`, `.jks`, `env/dev.json` ni datos personales en el repositorio.
- [ ] Ficha con título, descripciones, categoría, capturas y privacidad.
- [ ] Pruebas con 3 usuarios (reto) y con 20 usuarios (actividad), anónimas y con consentimiento.
- [ ] Reflexión final escrita.
