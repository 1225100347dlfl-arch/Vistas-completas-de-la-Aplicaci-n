# Estados, transiciones y reglas de negocio

## Estados del pedido

```
borrador ──enviar──▶ recibido ──revisar──▶ en_revision ──cotizar──▶ cotizado
                                              ▲                        │
                                              └──── rechaza (cliente) ─┤
                                                                       │ acepta (cliente)
                                                                       ▼
entregado ◀──entregar── listo ◀──terminar── en_produccion ◀──iniciar── confirmado

cancelado ◀── cliente: borrador / recibido / en_revision / cotizado
          ◀── administración: cualquier estado excepto entregado
```

| Transición | Quién | Cómo |
|---|---|---|
| borrador → recibido | Cliente dueño | `enviar_pedido()` (valida detalles, servicios activos, fecha, dirección) |
| recibido → en_revision | Empleado (lo toma si no tiene responsable) o administración | `cambiar_estado_pedido()` |
| en_revision → cotizado | Empleado asignado o administración | `crear_cotizacion()` |
| cotizado → confirmado | Cliente dueño | `responder_cotizacion(aceptar = true)` |
| cotizado → en_revision | Cliente dueño | `responder_cotizacion(aceptar = false)` |
| confirmado → en_produccion → listo → entregado | Empleado asignado o administración | `cambiar_estado_pedido()` |
| → cancelado | Ver tabla de arriba | `cancelar_pedido()` (motivo obligatorio) |

La regla está en PostgreSQL (`public.transicion_valida` + trigger `pedidos_validar`), así que ni
siquiera un `UPDATE` directo con permisos de superusuario puede saltarse una etapa. La app replica
la misma tabla en `lib/dominio/reglas/estados_pedido.dart` solo para mostrar los botones correctos.

## Recolección y entrega a domicilio (migración 8)

```
recibido ──recoger──▶ en_recoleccion ──llega a sucursal──▶ en_revision → cotizado → confirmado → en_produccion
confirmado ──recoger──▶ en_recoleccion ──llega a sucursal──▶ en_produccion   (si ya se cotizó antes)
listo ──salir a entregar──▶ en_camino ──confirmar entrega──▶ entregado
```

| Regla | Dónde |
|---|---|
| Solo pedidos a domicilio usan los estados de ruta; se necesita repartidor asignado para iniciar la ruta | `cambiar_estado_pedido()` |
| El repartidor solo cambia estados de ruta y solo en pedidos asignados a él | `cambiar_estado_pedido()` |
| Un pedido a domicilio con repartidor no pasa de "listo" a "entregado" sin "en camino" | `cambiar_estado_pedido()` |
| Al llegar a sucursal: sin cotización aceptada pasa a revisión; con cotización aceptada, a producción | `cambiar_estado_pedido()` |
| La recolección es obligatoria a domicilio, al menos 30 min después de ahora, máximo 60 días, y no después de la entrega deseada | `privado.preparar_envio()` + asistente |
| Al enviar se copian el precio estimado (cantidad × precio de referencia), la dirección y sus coordenadas; el precio estimado no cambia después | `privado.preparar_envio()` |
| El repartidor ve solo sus pedidos asignados; del cliente solo nombre, teléfono (mientras el pedido está activo) y dirección | RLS `pedidos_leer`, `mis_servicios()` |
| La ubicación solo se registra con el pedido en ruta, por el repartidor asignado, máx. una cada 5 s | `registrar_ubicacion()` |
| El cliente ve la ubicación y el teléfono del repartidor solo mientras su pedido está en ruta | RLS `ubicaciones_leer`, `seguimiento_pedido()` |
| Las posiciones se borran a los 7 días | `purgar_ubicaciones()` + pg_cron |
| El repartidor cobra en efectivo o terminal solo durante la recolección o la entrega | `registrar_pago()` |
| Solo se asignan repartidores activos y disponibles; en ruta solo administración puede reasignar | `asignar_repartidor()` |
| El cliente no cancela cuando el repartidor ya va por la ropa | `cliente_puede_cancelar()` |

## Evidencias de reparto, código de entrega y comprobantes (migración 12)

| Regla | Dónde se aplica |
|---|---|
| El repartidor no deja la ropa en sucursal (en recolección → revisión/producción) sin evidencia de recolección | `cambiar_estado_pedido()` |
| El repartidor no confirma la entrega (en camino → entregado) sin evidencia de entrega con el nombre de quien recibió | `cambiar_estado_pedido()`, `registrar_evidencia()` |
| Solo el repartidor asignado sube fotos de recolección (pedido "en recolección") o de entrega (pedido "en camino") | Política `evidencias_subir` en Storage, `registrar_evidencia()` |
| La foto debe existir en Storage y pertenecer al mismo pedido y tipo | `registrar_evidencia()` |
| Las fotos de evidencia y comprobantes no se modifican ni se borran desde la app | Sin políticas de update/delete en el bucket `evidencias` |
| El cliente y el personal ven las evidencias del pedido; nadie más | RLS `evidencias_leer` |
| El código de entrega (4 dígitos) solo lo lee el cliente dueño, con el pedido listo o en camino | `codigo_entrega()`, tabla en esquema `privado` |
| Si el repartidor captura el código y coincide, la entrega queda "verificada con código"; si no coincide, se rechaza | `registrar_evidencia()` |
| El comprobante de transferencia solo lo sube el cliente dueño y debe existir antes de informar el pago | Política `evidencias_subir`, `informar_pago()` |
| Administración puede cerrar tramos sin evidencia (casos excepcionales) | `cambiar_estado_pedido()` |

## Reglas de negocio y dónde se aplican

| Regla | Base de datos |
|---|---|
| Registro público siempre como Cliente | trigger `al_crear_usuario` ignora cualquier rol en los metadatos |
| Nadie cambia su propio rol/estado; siempre queda un administrador | trigger `perfiles_proteger` + privilegios por columna |
| No pedidos sin detalles | `enviar_pedido()` |
| No cantidades inválidas | `CHECK (cantidad > 0 and cantidad <= 10000)` |
| No servicios inactivos | trigger `detalles_validar` y `enviar_pedido()` |
| No cotizaciones sin pedido | FK `NOT NULL` + `crear_cotizacion()` |
| No aceptar dos veces / no editar aceptadas | `SELECT … FOR UPDATE`, índice único "una aceptada por pedido", trigger `cotizaciones_proteger` |
| Versiones de cotización | `version` incremental; la anterior pasa a `reemplazada` |
| No cancelar en estados que lo impiden | `cancelar_pedido()` |
| Cliente no ve pedidos ajenos | RLS `pedidos_leer` y `puede_ver_pedido()` (también en Storage) |
| Personal no ve borradores de clientes | RLS `pedidos_leer` |
| Totales consistentes | trigger `detalles_totales` recalcula subtotal/total; precios solo vía cotización aceptada |
| Historial automático e inmutable | triggers `pedidos_insertado` / `pedidos_actualizado`; `historial_proteger` |
| No borrar registros históricos | solo se borran borradores; servicios/direcciones se desactivan |
| Operaciones de varios registros en transacción | todas las RPC son funciones SQL (una transacción) |
| Prioridad solo por administración | `asignar_prioridad()`; la columna no es escribible por la app |
| Pagos no simulados | `pagos` solo tiene `SELECT` para la app |

## Estimador de entrega

`estimar_entrega(lineas)` = días laborales necesarios para producir
`(horas en cola de pedidos activos + horas del pedido) / horas de producción por día`, donde las horas
de cada línea son `horas_base + horas_por_unidad × cantidad` del servicio. Si falta cualquier dato
(capacidad, días laborales, tiempos de un servicio), responde **"pendiente de confirmación"** y lista lo que falta.
No usa IA ni inventa fechas.

## Notificaciones

Se generan en triggers (una fila en `notificaciones` por destinatario, con `clave_unica` para no duplicar):
nuevo pedido (personal), en revisión, confirmado, en producción, listo, entregado, cancelado, nueva cotización,
cotización aceptada/rechazada (personal), cambio de fecha de entrega, pedido asignado (empleado) y mensajes.
Nunca se notifica a quien hizo la acción. Cada inserción dispara el push (sección 3 de INSTALACION.md).

## Métodos de pago

| Método | Quién lo marca como pagado | Flujo |
|---|---|---|
| Efectivo al entregar | Empleado asignado o administración | `registrar_pago()` al recibir el dinero |
| Tarjeta al entregar (terminal) | Empleado asignado o administración | `registrar_pago()` con el folio de la terminal |
| Transferencia SPEI | Empleado asignado o administración | El cliente llama `informar_pago()` (queda **por verificar**); el personal `confirmar_pago()` o `rechazar_pago()` con motivo |
| PayPal | PayPal (servidor) | Se activa solo después de configurar PayPal. El cobro se captura y verifica en el servidor con la API de PayPal; la app y el personal no pueden marcarlo pagado |

Reglas (en PostgreSQL, migración 6):
- Solo se paga un pedido con cotización aceptada y nunca más que el saldo.
- Un pago "por verificar" **no** cuenta como pagado; solo suman los confirmados.
- El cliente elige el método en el asistente y puede cambiarlo mientras no haya pagos en curso.
- Los pagos confirmados o rechazados no se editan y ningún pago se borra.
- Avisos: "Pago por verificar" (administración y empleado asignado), "Pago recibido / Pedido pagado" y "Pago no confirmado" (cliente).
- Reportes: "Cobrado" = pagos confirmados, desglosado por método; "Por verificar" se muestra aparte.
