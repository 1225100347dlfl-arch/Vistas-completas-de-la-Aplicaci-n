-- =====================================================================
-- LavaYa · Sistema de gestión de pedidos
-- Migración 1: tablas, relaciones, restricciones e índices.
--
-- Notas de nombres: en las columnas se usa "tamano" (sin ñ) para que los
-- identificadores funcionen sin comillas en SQL, en Dart y en JSON.
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;

-- Esquema privado (no expuesto por la API) para ajustes del servidor.
create schema if not exists privado;
revoke all on schema privado from public;

-- ---------------------------------------------------------------------
-- ROLES
-- nivel = qué permisos tiene el rol. Los roles personalizados (por ejemplo
-- "Repartidor") heredan los permisos de uno de los tres niveles base.
-- ---------------------------------------------------------------------
create table public.roles (
  id              smallint generated always as identity primary key,
  nombre          text not null,
  descripcion     text,
  nivel           text not null check (nivel in ('administrador', 'empleado', 'cliente')),
  es_sistema      boolean not null default false,
  activo          boolean not null default true,
  fecha_creacion  timestamptz not null default now(),
  constraint roles_nombre_valido check (char_length(btrim(nombre)) between 3 and 40)
);
create unique index roles_nombre_unico on public.roles (lower(nombre));

-- ---------------------------------------------------------------------
-- PERFILES (usuarios). El id es el mismo de auth.users.
-- Las contraseñas las guarda Supabase Auth (hash bcrypt); aquí no hay
-- ninguna columna de contraseña.
-- ---------------------------------------------------------------------
create table public.perfiles (
  id                   uuid primary key references auth.users (id) on delete cascade,
  nombre               text not null default '',
  apellidos            text not null default '',
  correo               text not null,
  telefono             text,
  rol_id               smallint not null references public.roles (id),
  estado               text not null default 'activo' check (estado in ('activo', 'inactivo')),
  acepto_terminos_en   timestamptz,
  fecha_registro       timestamptz not null default now(),
  fecha_actualizacion  timestamptz not null default now(),
  constraint perfiles_telefono_valido check (telefono is null or telefono ~ '^[0-9]{10}$'),
  constraint perfiles_nombre_largo check (char_length(nombre) <= 80 and char_length(apellidos) <= 120)
);
create unique index perfiles_correo_unico on public.perfiles (lower(correo));
create index perfiles_rol_idx on public.perfiles (rol_id);

-- ---------------------------------------------------------------------
-- SERVICIOS
-- horas_base / horas_por_unidad alimentan el estimador de entrega. Si están
-- vacías, el estimador responde "pendiente de confirmación".
-- ---------------------------------------------------------------------
create table public.servicios (
  id                  uuid primary key default gen_random_uuid(),
  nombre              text not null,
  descripcion         text not null default '',
  unidad              text not null,
  precio_referencia   numeric(10, 2) check (precio_referencia is null or precio_referencia >= 0),
  horas_base          numeric(6, 2) check (horas_base is null or horas_base >= 0),
  horas_por_unidad    numeric(6, 3) check (horas_por_unidad is null or horas_por_unidad >= 0),
  estado_activo       boolean not null default true,
  fecha_creacion      timestamptz not null default now(),
  fecha_actualizacion timestamptz not null default now(),
  constraint servicios_nombre_valido check (char_length(btrim(nombre)) between 3 and 80),
  constraint servicios_unidad_valida check (char_length(btrim(unidad)) between 1 and 20)
);
create unique index servicios_nombre_unico on public.servicios (lower(nombre));
create index servicios_activos_idx on public.servicios (estado_activo);

-- ---------------------------------------------------------------------
-- DIRECCIONES
-- ---------------------------------------------------------------------
create table public.direcciones (
  id              uuid primary key default gen_random_uuid(),
  usuario_id      uuid not null default auth.uid() references public.perfiles (id) on delete cascade,
  alias           text not null default 'Casa',
  direccion       text not null,
  ciudad          text not null,
  estado          text not null,
  codigo_postal   text not null,
  referencias     text,
  predeterminada  boolean not null default false,
  activa          boolean not null default true,
  fecha_creacion  timestamptz not null default now(),
  constraint direcciones_cp_valido check (codigo_postal ~ '^[0-9]{5}$'),
  constraint direcciones_texto_valido check (char_length(btrim(direccion)) between 5 and 200)
);
create index direcciones_usuario_idx on public.direcciones (usuario_id);
create unique index direcciones_una_predeterminada
  on public.direcciones (usuario_id) where predeterminada and activa;

-- ---------------------------------------------------------------------
-- PEDIDOS
-- Estados y transiciones (ver docs/ESTADOS.md):
--   borrador → recibido → en_revision → cotizado → confirmado
--            → en_produccion → listo → entregado
--   cotizado → en_revision (cotización rechazada)
--   borrador/recibido/en_revision/cotizado → cancelado (cliente)
--   cualquier estado no final → cancelado (administrador)
-- ---------------------------------------------------------------------
create sequence public.pedidos_numero_seq start 1001;

create table public.pedidos (
  id                        uuid primary key default gen_random_uuid(),
  numero_pedido             bigint not null unique default nextval('public.pedidos_numero_seq'),
  cliente_id                uuid not null default auth.uid() references public.perfiles (id),
  empleado_asignado_id      uuid references public.perfiles (id),
  direccion_id              uuid references public.direcciones (id) on delete set null,
  direccion_entrega         text,
  requiere_entrega          boolean not null default false,
  pedido_origen_id          uuid references public.pedidos (id) on delete set null,
  fecha_creacion            timestamptz not null default now(),
  fecha_envio               timestamptz,
  fecha_entrega_deseada     date,
  fecha_entrega_confirmada  date,
  estado                    text not null default 'borrador' check (estado in (
                              'borrador', 'recibido', 'en_revision', 'cotizado', 'confirmado',
                              'en_produccion', 'listo', 'entregado', 'cancelado')),
  prioridad                 text not null default 'normal'
                              check (prioridad in ('normal', 'media', 'alta', 'urgente')),
  comentarios               text,
  motivo_cancelacion        text,
  subtotal                  numeric(12, 2) not null default 0 check (subtotal >= 0),
  total                     numeric(12, 2) not null default 0 check (total >= 0),
  fecha_actualizacion       timestamptz not null default now(),
  constraint pedidos_comentarios_largo check (comentarios is null or char_length(comentarios) <= 2000)
);
alter sequence public.pedidos_numero_seq owned by public.pedidos.numero_pedido;
create index pedidos_cliente_idx on public.pedidos (cliente_id, fecha_creacion desc);
create index pedidos_estado_idx on public.pedidos (estado);
create index pedidos_empleado_idx on public.pedidos (empleado_asignado_id) where empleado_asignado_id is not null;
create index pedidos_entrega_idx on public.pedidos (fecha_entrega_confirmada) where fecha_entrega_confirmada is not null;
create index pedidos_fecha_idx on public.pedidos (fecha_creacion desc);

-- ---------------------------------------------------------------------
-- DETALLES_PEDIDO
-- ---------------------------------------------------------------------
create table public.detalles_pedido (
  id                        uuid primary key default gen_random_uuid(),
  pedido_id                 uuid not null references public.pedidos (id) on delete cascade,
  servicio_id               uuid not null references public.servicios (id),
  cantidad                  numeric(10, 2) not null check (cantidad > 0 and cantidad <= 10000),
  tamano                    text,
  material                  text,
  acabado                   text,
  especificaciones          text,
  precio_unitario_aprobado  numeric(10, 2) check (precio_unitario_aprobado is null or precio_unitario_aprobado >= 0),
  subtotal                  numeric(12, 2) not null default 0 check (subtotal >= 0),
  fecha_creacion            timestamptz not null default now(),
  constraint detalles_especificaciones_largo check (especificaciones is null or char_length(especificaciones) <= 1000)
);
create index detalles_pedido_idx on public.detalles_pedido (pedido_id);
create index detalles_servicio_idx on public.detalles_pedido (servicio_id);

-- ---------------------------------------------------------------------
-- ARCHIVOS (metadatos; el archivo vive en Storage, bucket privado)
-- ---------------------------------------------------------------------
create table public.archivos (
  id                 uuid primary key default gen_random_uuid(),
  pedido_id          uuid not null references public.pedidos (id) on delete cascade,
  detalle_pedido_id  uuid references public.detalles_pedido (id) on delete set null,
  nombre_original    text not null check (char_length(nombre_original) between 1 and 200),
  ruta_storage       text not null unique,
  tipo_archivo       text not null,
  tamano_bytes       bigint not null check (tamano_bytes > 0),
  fecha_carga        timestamptz not null default now(),
  usuario_cargador   uuid not null default auth.uid() references public.perfiles (id)
);
create index archivos_pedido_idx on public.archivos (pedido_id);

-- ---------------------------------------------------------------------
-- COTIZACIONES (con versiones) y su desglose por detalle
-- ---------------------------------------------------------------------
create table public.cotizaciones (
  id                    uuid primary key default gen_random_uuid(),
  pedido_id             uuid not null references public.pedidos (id),
  version               integer not null check (version >= 1),
  precio_estimado       numeric(12, 2) not null check (precio_estimado >= 0),
  observaciones         text,
  estado                text not null default 'enviada'
                          check (estado in ('enviada', 'aceptada', 'rechazada', 'reemplazada', 'anulada')),
  fecha_creacion        timestamptz not null default now(),
  fecha_respuesta       timestamptz,
  usuario_responsable   uuid not null references public.perfiles (id),
  usuario_respuesta     uuid references public.perfiles (id),
  comentario_respuesta  text,
  unique (pedido_id, version)
);
create index cotizaciones_pedido_idx on public.cotizaciones (pedido_id, version desc);
create index cotizaciones_estado_idx on public.cotizaciones (estado);
create unique index cotizaciones_una_aceptada on public.cotizaciones (pedido_id) where estado = 'aceptada';
create unique index cotizaciones_una_vigente on public.cotizaciones (pedido_id) where estado = 'enviada';

create table public.cotizacion_detalles (
  id                 uuid primary key default gen_random_uuid(),
  cotizacion_id      uuid not null references public.cotizaciones (id) on delete cascade,
  detalle_pedido_id  uuid not null references public.detalles_pedido (id),
  precio_unitario    numeric(10, 2) not null check (precio_unitario >= 0),
  subtotal           numeric(12, 2) not null check (subtotal >= 0),
  unique (cotizacion_id, detalle_pedido_id)
);

-- ---------------------------------------------------------------------
-- NOTIFICACIONES
-- clave_unica evita duplicados (mismo evento para el mismo usuario).
-- push_estado sigue el envío por FCM.
-- ---------------------------------------------------------------------
create table public.notificaciones (
  id              uuid primary key default gen_random_uuid(),
  usuario_id      uuid not null references public.perfiles (id) on delete cascade,
  pedido_id       uuid references public.pedidos (id) on delete set null,
  cotizacion_id   uuid references public.cotizaciones (id) on delete set null,
  titulo          text not null,
  mensaje         text not null,
  tipo            text not null,
  leida           boolean not null default false,
  fecha_creacion  timestamptz not null default now(),
  fecha_lectura   timestamptz,
  clave_unica     text not null,
  push_estado     text not null default 'pendiente'
                    check (push_estado in ('pendiente', 'enviando', 'enviada', 'sin_dispositivos', 'error', 'omitida')),
  push_intentos   smallint not null default 0,
  push_enviada_en timestamptz,
  unique (usuario_id, clave_unica)
);
create index notificaciones_usuario_idx on public.notificaciones (usuario_id, fecha_creacion desc);
create index notificaciones_no_leidas_idx on public.notificaciones (usuario_id) where not leida;
create index notificaciones_push_pendiente_idx on public.notificaciones (fecha_creacion) where push_estado = 'pendiente';

-- ---------------------------------------------------------------------
-- HISTORIAL_PEDIDOS (solo se inserta desde triggers; nunca se edita)
-- ---------------------------------------------------------------------
create table public.historial_pedidos (
  id               bigint generated always as identity primary key,
  pedido_id        uuid not null references public.pedidos (id) on delete cascade,
  usuario_id       uuid references public.perfiles (id),
  estado_anterior  text,
  estado_nuevo     text not null,
  comentario       text,
  fecha_cambio     timestamptz not null default now()
);
create index historial_pedido_idx on public.historial_pedidos (pedido_id, fecha_cambio);

-- ---------------------------------------------------------------------
-- DISPOSITIVOS (tokens FCM)
-- ---------------------------------------------------------------------
create table public.dispositivos (
  id                   uuid primary key default gen_random_uuid(),
  usuario_id           uuid not null references public.perfiles (id) on delete cascade,
  token_fcm            text not null unique check (char_length(token_fcm) between 20 and 4096),
  plataforma           text not null check (plataforma in ('android', 'ios', 'web')),
  activo               boolean not null default true,
  ultimo_error         text,
  fecha_registro       timestamptz not null default now(),
  fecha_actualizacion  timestamptz not null default now()
);
create index dispositivos_usuario_idx on public.dispositivos (usuario_id) where activo;

-- ---------------------------------------------------------------------
-- COMENTARIOS / MENSAJES del pedido
-- ---------------------------------------------------------------------
create table public.comentarios_pedido (
  id              uuid primary key default gen_random_uuid(),
  pedido_id       uuid not null references public.pedidos (id) on delete cascade,
  usuario_id      uuid not null default auth.uid() references public.perfiles (id),
  mensaje         text not null check (char_length(btrim(mensaje)) between 1 and 1000),
  importante      boolean not null default false,
  fecha_creacion  timestamptz not null default now()
);
create index comentarios_pedido_idx on public.comentarios_pedido (pedido_id, fecha_creacion);

-- ---------------------------------------------------------------------
-- CALIFICACIONES (se conserva de LavaYa: el cliente califica al entregarse)
-- ---------------------------------------------------------------------
create table public.calificaciones (
  pedido_id   uuid primary key references public.pedidos (id) on delete cascade,
  cliente_id  uuid not null references public.perfiles (id),
  estrellas   smallint not null check (estrellas between 1 and 5),
  comentario  text check (comentario is null or char_length(comentario) <= 500),
  fecha       timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- ACTIVIDAD (Centro de actividad). cliente_id permite que el cliente vea
-- solo la actividad de sus pedidos; el personal ve todo.
-- ---------------------------------------------------------------------
create table public.actividad (
  id          bigint generated always as identity primary key,
  tipo        text not null,
  descripcion text not null,
  pedido_id   uuid references public.pedidos (id) on delete cascade,
  actor_id    uuid references public.perfiles (id) on delete set null,
  cliente_id  uuid references public.perfiles (id) on delete cascade,
  fecha       timestamptz not null default now()
);
create index actividad_fecha_idx on public.actividad (fecha desc);
create index actividad_cliente_idx on public.actividad (cliente_id, fecha desc);

-- ---------------------------------------------------------------------
-- PAGOS (estructura preparada para el futuro).
-- La app NO crea pagos ni marca pedidos como pagados: solo un proceso del
-- servidor con confirmación real del proveedor podrá insertar aquí.
-- ---------------------------------------------------------------------
create table public.pagos (
  id                  uuid primary key default gen_random_uuid(),
  pedido_id           uuid not null references public.pedidos (id),
  monto               numeric(12, 2) not null check (monto > 0),
  moneda              text not null default 'MXN',
  metodo              text,
  proveedor           text,
  referencia_externa  text unique,
  estado              text not null default 'pendiente'
                        check (estado in ('pendiente', 'confirmado', 'fallido', 'reembolsado')),
  datos               jsonb,
  fecha_creacion      timestamptz not null default now(),
  fecha_confirmacion  timestamptz
);
create index pagos_pedido_idx on public.pagos (pedido_id);

-- ---------------------------------------------------------------------
-- CONFIGURACIÓN (capacidad de producción, días laborales, límites de archivos)
-- ---------------------------------------------------------------------
create table public.configuracion (
  clave               text primary key,
  valor               jsonb not null,
  descripcion         text,
  fecha_actualizacion timestamptz not null default now()
);

-- Ajustes privados del servidor (URL y secreto del webhook de push).
create table privado.ajustes (
  clave text primary key,
  valor text not null
);
