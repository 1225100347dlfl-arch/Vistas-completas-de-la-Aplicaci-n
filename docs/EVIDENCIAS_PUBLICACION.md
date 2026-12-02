# Evidencias del reto de publicación — Unidad IV

> Plantilla del manual (secc. 15). Llénala y entrégala como PDF en Classroom:
> `ApellidoPaternoMaternoNombre-EvidenciasPublicacion-U4.pdf`

## Datos generales

| Campo | Valor |
|---|---|
| Nombre completo | |
| Matrícula | |
| Grupo | |
| Compañero o compañera | |
| Nombre de la aplicación | LavaYa |
| URL del repositorio | https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n |
| Ruta de distribución | GitHub Releases |
| Enlace de descarga | https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/releases/latest |
| Fecha | |
| Versión distribuida | 2.1.0 (compilación 3) |

## Registro de evidencias

| N.º | Evidencia | Qué debe mostrar | Enlace o archivo | Listo |
|---|---|---|---|---|
| 1 | Compilación exitosa | Captura de la terminal con `flutter build apk --release …` terminado | | ☐ |
| 2 | Paquete generado | `LavaYa-2.1.0.apk` en la carpeta del proyecto | | ☐ |
| 3 | Prueba de instalación | La app instalada y abierta en un teléfono | | ☐ |
| 4 | Enlace probado | Release abierto en ventana privada (sin sesión) | | ☐ |
| 5 | README | `README.md` con instalación y distribución | README.md | ☐ |
| 6 | .gitignore y seguridad | `.gitignore` con `key.properties`, `*.jks`, `env/*.json`; revisión de secretos (abajo) | .gitignore | ☐ |
| 7 | Ficha de distribución | Título, descripciones, categoría, capturas y privacidad | docs/FICHA_DISTRIBUCION.md | ☐ |
| 8 | Capturas de la app | Pantallas actuales en uso | docs/capturas/ | ☐ |
| 9 | Pruebas con usuarios | Al menos 3 usuarios | docs/PRUEBAS_USUARIOS.md | ☐ |

## Revisión de seguridad del repositorio

Comandos para comprobarlo antes de entregar (en la carpeta del repositorio):

```powershell
git ls-files | Select-String -Pattern "key.properties|\.jks|\.keystore|env/dev.json|google-services.json"
git log --all --name-only --format="" | Select-String -Pattern "key.properties|\.jks|\.keystore|env/dev.json"
```

Ambos deben **no mostrar nada**. Resultado: ☐ sin coincidencias

## Registro de pruebas con usuarios (mínimo 3)

Tareas usadas (de [PRUEBAS_USUARIOS.md](PRUEBAS_USUARIOS.md)): T1 instalar y crear cuenta · T2 pedir recolección ·
T3 seguir el pedido · T4 pagar por transferencia · T5 calificar.

| Usuario | Tarea probada | ¿La completó? (Sí/No) | Problema observado | Mejora propuesta |
|---|---|---|---|---|
| A | | | | |
| B | | | | |
| C | | | | |

## Bitácora de problemas y soluciones

| Problema | Cómo lo detecté | Solución aplicada | Resultado |
|---|---|---|---|
| Al abrir la app se veía una pantalla azul vacía antes de la animación | Al probar en el teléfono | La lavadora se dibuja en el primer cuadro y Android muestra la misma lavadora mientras arranca | Ya no se ve la pantalla vacía |
| Al calificar, las estrellas no cambiaban | Prueba del flujo de cliente | Estrellas dibujadas que se rellenan con animación | Se ve la calificación elegida |
| La app usaba el ícono de Flutter y el identificador `com.example` | Revisión de la lista previa del manual | Ícono propio y namespace `io.lavaya.app` | Listo para distribuir |
| | | | |

## Reflexión final

1. ¿Qué falló durante el proceso?
2. ¿Qué corregiste?
3. ¿Qué harías antes de una publicación comercial?

## Declaración de seguridad

- ☐ Confirmo que no hay credenciales, keystore ni datos personales en el repositorio ni en las capturas.
- ☐ Confirmo que las capturas no contienen información sensible.
- ☐ Confirmo que el trabajo es propio y que ambos integrantes pueden explicarlo.
