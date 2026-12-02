# Ficha de distribución — LavaYa

> Sirve para GitHub Releases y como práctica de ficha de tienda (Google Play, AppGallery, etc.).
> Describe solo funciones que la versión 2.1.0 ya tiene.

## Título
**LavaYa: lavandería a domicilio**

## Descripción corta (máx. 80 caracteres)
Pide que recojan tu ropa, síguela en el mapa y recíbela limpia en casa.

## Descripción completa

LavaYa conecta a los clientes de una lavandería de Dolores Hidalgo con su equipo de trabajo y sus repartidores.

**Para clientes**
- Pide la recolección a domicilio: elige servicios, fecha, hora y dirección marcada en el mapa.
- Recibe el precio final cuando revisan tu ropa y acéptalo antes de que se cobre nada.
- Sigue al repartidor en el mapa mientras va por tu ropa o te la lleva.
- Paga en efectivo o con tarjeta al recibir, o por transferencia: copias los datos con un toque y adjuntas tu comprobante.
- Recibe tu ropa con un **código de entrega** de 4 dígitos que solo tú ves.
- Califica el servicio con estrellas y comentarios.
- Calculadora de carga y consejos de lavado.

**Para repartidores**
- Ruta del día ordenada por cercanía, siguiente parada, llamada y WhatsApp con un toque.
- Evidencia con foto, ubicación y nombre de quien recibe al recoger y al entregar.
- Cobro en efectivo con cálculo de cambio o con terminal.

**Para la administración**
- Panel con pedidos en curso, tendencia semanal, pagos por verificar y acciones pendientes.
- Usuarios, repartidores, servicios, capacidad de producción, reportes y agenda de entregas.

Requiere conexión a internet y Android 6.0 o superior. Versión de prueba de un proyecto escolar (UTNG).

## Categoría
**Estilo de vida** (alternativa: Casa y hogar).

## Clasificación de contenido
Apta para todo público: no contiene violencia, contenido sexual, lenguaje ofensivo, apuestas ni compras dentro
de la app. Comparte la ubicación del repartidor con el cliente durante la ruta y permite comunicación entre
usuarios por mensajes del pedido.

## Privacidad (resumen para la ficha)
- **Datos que recopila**: nombre, correo, teléfono, direcciones, datos de pedidos y pagos, ubicación (solo con
  la app abierta), fotos de evidencia de entrega, comprobantes de transferencia e identificador de notificaciones.
- **Para qué**: prestar el servicio, avisar del estado del pedido y comprobar recolecciones y entregas.
- **No se venden** ni se usan para publicidad. Se guardan en Supabase con reglas de acceso por usuario.
- Aviso completo: [POLITICA_PRIVACIDAD.md](POLITICA_PRIVACIDAD.md) (también dentro de la app, en Perfil).

## Contacto
Issues del repositorio: https://github.com/1225100347dlfl-arch/Vistas-completas-de-la-Aplicaci-n/issues
(sustitúyelo por un correo institucional del proyecto si lo tienen).

## Recursos gráficos
| Recurso | Archivo |
|---|---|
| Ícono 1024 × 1024 | `assets/icon/app_icon.png` |
| Ícono 512 × 512 (tiendas) | `docs/icono-512.png` |

## Capturas a tomar (versión 2.1.0, sin datos personales reales)
Guárdalas en `docs/capturas/` con estos nombres. Usa cuentas de prueba y direcciones ficticias.

| Archivo | Pantalla |
|---|---|
| `01-inicio.png` | Pantalla de carga con la lavadora |
| `02-cliente-inicio.png` | Inicio del cliente con su pedido activo |
| `03-nuevo-pedido.png` | Asistente para pedir recolección |
| `04-seguimiento.png` | Seguimiento con el mapa y la línea de tiempo |
| `05-pago-transferencia.png` | Datos para transferir con botones de copiar |
| `06-codigo-entrega.png` | Código de entrega del cliente |
| `07-repartidor-ruta.png` | Ruta del día del repartidor |
| `08-evidencia.png` | Captura de evidencia (foto, quién recibe, código) |
| `09-calificacion.png` | Calificación con estrellas |
| `10-admin-panel.png` | Panel del administrador |
