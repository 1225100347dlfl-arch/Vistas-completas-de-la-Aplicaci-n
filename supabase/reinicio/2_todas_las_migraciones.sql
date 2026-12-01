-- =====================================================================
-- LavaYa: las 10 migraciones en un solo archivo, en orden.
-- Ejecútalo UNA sola vez sobre una base vacía (después de 1_borrar_todo.sql).
-- =====================================================================

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000001_esquema.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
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

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000002_funciones.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 2: funciones auxiliares, triggers y operaciones (RPC).
--
-- Regla general: toda operación que cambia varios registros o que requiere
-- permisos especiales se hace en una función SECURITY DEFINER que valida
-- quién la llama. La app no puede cambiar estados, precios ni roles con un
-- UPDATE directo (ver migración 3: privilegios por columna).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Auxiliares de identidad y permisos
-- ---------------------------------------------------------------------

-- Nivel del usuario actual: 'administrador' | 'empleado' | 'cliente' | null.
-- Devuelve null si el usuario o su rol están inactivos.
create or replace function public.nivel_actual()
returns text
language sql stable security definer
set search_path = public, pg_temp
as $$
  select r.nivel
  from public.perfiles p
  join public.roles r on r.id = p.rol_id
  where p.id = auth.uid() and p.estado = 'activo' and r.activo
$$;

create or replace function public.es_admin()
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$ select coalesce(public.nivel_actual() = 'administrador', false) $$;

create or replace function public.es_staff()
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$ select coalesce(public.nivel_actual() in ('administrador', 'empleado'), false) $$;

create or replace function public.usuario_activo()
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$ select public.nivel_actual() is not null $$;

create or replace function public.puede_ver_pedido(p_pedido uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.pedidos pe
    where pe.id = p_pedido
      and public.usuario_activo()
      and (pe.cliente_id = auth.uid() or (public.es_staff() and pe.estado <> 'borrador'))
  )
$$;

-- Empleado responsable o administrador.
create or replace function public.puede_operar_pedido(p_pedido uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select public.es_admin() or (
    public.es_staff() and exists (
      select 1 from public.pedidos pe
      where pe.id = p_pedido and pe.empleado_asignado_id = auth.uid()
    )
  )
$$;

-- Toma el id del pedido de una ruta de Storage "<pedido_id>/<archivo>".
create or replace function public.pedido_de_ruta(p_ruta text)
returns uuid language plpgsql immutable
set search_path = public, pg_temp
as $$
begin
  return split_part(p_ruta, '/', 1)::uuid;
exception when others then
  return null;
end $$;

create or replace function public.puede_subir_archivo(p_pedido uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.pedidos pe
    where pe.id = p_pedido
      and pe.estado not in ('entregado', 'cancelado')
      and public.usuario_activo()
      and (pe.cliente_id = auth.uid() or public.puede_operar_pedido(pe.id))
  )
$$;

-- El cliente borra sus archivos solo mientras el pedido es borrador;
-- el administrador puede hacerlo siempre (eliminación controlada).
create or replace function public.puede_borrar_archivo(p_ruta text)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select public.es_admin() or exists (
    select 1
    from public.archivos a
    join public.pedidos pe on pe.id = a.pedido_id
    where a.ruta_storage = p_ruta
      and pe.estado = 'borrador'
      and pe.cliente_id = auth.uid()
      and public.usuario_activo()
  )
$$;

-- ---------------------------------------------------------------------
-- 2. Reglas de estados
-- ---------------------------------------------------------------------
create or replace function public.transicion_valida(p_anterior text, p_nuevo text)
returns boolean language sql immutable
set search_path = public, pg_temp
as $$
  select (p_anterior, p_nuevo) in (
      ('borrador', 'recibido'),
      ('recibido', 'en_revision'),
      ('en_revision', 'cotizado'),
      ('cotizado', 'confirmado'),
      ('cotizado', 'en_revision'),
      ('confirmado', 'en_produccion'),
      ('en_produccion', 'listo'),
      ('listo', 'entregado'))
    or (p_nuevo = 'cancelado'
        and p_anterior in ('borrador', 'recibido', 'en_revision', 'cotizado',
                           'confirmado', 'en_produccion', 'listo'))
$$;

create or replace function public.etiqueta_estado(p_estado text)
returns text language sql immutable
set search_path = public, pg_temp
as $$
  select case p_estado
    when 'borrador' then 'Borrador'
    when 'recibido' then 'Pedido recibido'
    when 'en_revision' then 'En revisión'
    when 'cotizado' then 'Cotización enviada'
    when 'confirmado' then 'Cotización aceptada'
    when 'en_produccion' then 'En producción'
    when 'listo' then 'Listo para entregar'
    when 'entregado' then 'Entregado'
    when 'cancelado' then 'Cancelado'
    else p_estado end
$$;

-- Estados en los que el cliente todavía puede cancelar.
create or replace function public.cliente_puede_cancelar(p_estado text)
returns boolean language sql immutable
set search_path = public, pg_temp
as $$ select p_estado in ('borrador', 'recibido', 'en_revision', 'cotizado') $$;

-- ---------------------------------------------------------------------
-- 3. Notificaciones y actividad (solo las usa el servidor)
-- ---------------------------------------------------------------------
create or replace function privado.notificar(
  p_usuario uuid, p_pedido uuid, p_cotizacion uuid,
  p_titulo text, p_mensaje text, p_tipo text, p_clave text)
returns void language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  -- No se notifica a quien hizo la acción ni a usuarios inexistentes.
  if p_usuario is null or p_usuario is not distinct from auth.uid() then
    return;
  end if;
  insert into public.notificaciones (usuario_id, pedido_id, cotizacion_id, titulo, mensaje, tipo, clave_unica)
  values (p_usuario, p_pedido, p_cotizacion, p_titulo, p_mensaje, p_tipo, p_clave)
  on conflict (usuario_id, clave_unica) do nothing;
end $$;

-- Notifica a todo el personal activo (o solo a administradores).
create or replace function privado.notificar_personal(
  p_pedido uuid, p_cotizacion uuid, p_titulo text, p_mensaje text,
  p_tipo text, p_clave text, p_solo_admin boolean default false)
returns void language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_id uuid;
begin
  for v_id in
    select p.id from public.perfiles p join public.roles r on r.id = p.rol_id
    where p.estado = 'activo' and r.activo
      and (r.nivel = 'administrador' or (not p_solo_admin and r.nivel = 'empleado'))
  loop
    perform privado.notificar(v_id, p_pedido, p_cotizacion, p_titulo, p_mensaje, p_tipo, p_clave);
  end loop;
end $$;

create or replace function privado.registrar_actividad(
  p_tipo text, p_descripcion text, p_pedido uuid, p_cliente uuid)
returns void language sql security definer
set search_path = public, pg_temp
as $$
  insert into public.actividad (tipo, descripcion, pedido_id, actor_id, cliente_id)
  values (p_tipo, p_descripcion, p_pedido, auth.uid(), p_cliente)
$$;

create or replace function privado.config_num(p_clave text)
returns numeric language sql stable security definer
set search_path = public, pg_temp
as $$
  select case when jsonb_typeof(valor) = 'number' then (valor #>> '{}')::numeric end
  from public.configuracion where clave = p_clave
$$;

-- ---------------------------------------------------------------------
-- 4. Triggers genéricos
-- ---------------------------------------------------------------------
create or replace function privado.tocar_fecha_actualizacion()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.fecha_actualizacion := now();
  return new;
end $$;

create trigger perfiles_fecha before update on public.perfiles
  for each row execute function privado.tocar_fecha_actualizacion();
create trigger servicios_fecha before update on public.servicios
  for each row execute function privado.tocar_fecha_actualizacion();
create trigger dispositivos_fecha before update on public.dispositivos
  for each row execute function privado.tocar_fecha_actualizacion();
create trigger configuracion_fecha before update on public.configuracion
  for each row execute function privado.tocar_fecha_actualizacion();

-- ---------------------------------------------------------------------
-- 5. Registro de usuarios: SIEMPRE rol Cliente
-- ---------------------------------------------------------------------
create or replace function privado.crear_perfil_nuevo_usuario()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_rol smallint;
  v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_tel text := nullif(regexp_replace(coalesce(v_meta ->> 'telefono', ''), '\D', '', 'g'), '');
begin
  -- Se ignora cualquier "rol" que venga en los metadatos de la petición.
  select id into v_rol from public.roles
  where es_sistema and nivel = 'cliente' order by id limit 1;
  if v_rol is null then
    raise exception 'No existe el rol Cliente. Ejecuta los datos iniciales.';
  end if;

  insert into public.perfiles (id, nombre, apellidos, correo, telefono, rol_id, acepto_terminos_en)
  values (
    new.id,
    left(btrim(coalesce(v_meta ->> 'nombre', '')), 80),
    left(btrim(coalesce(v_meta ->> 'apellidos', '')), 120),
    lower(coalesce(new.email, new.id::text || '@sin-correo.local')),
    case when v_tel ~ '^[0-9]{10}$' then v_tel end,
    v_rol,
    case when coalesce((v_meta ->> 'acepto_terminos')::boolean, false) then now() end
  );
  return new;
end $$;

create trigger al_crear_usuario
  after insert on auth.users
  for each row execute function privado.crear_perfil_nuevo_usuario();

create or replace function privado.sincronizar_correo()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if new.email is distinct from old.email and new.email is not null then
    update public.perfiles set correo = lower(new.email) where id = new.id;
  end if;
  return new;
end $$;

create trigger al_cambiar_correo
  after update of email on auth.users
  for each row execute function privado.sincronizar_correo();

-- Protección de rol y estado: nadie cambia su propio rol/estado y siempre
-- debe quedar al menos un administrador activo.
create or replace function privado.proteger_perfil()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_era_admin boolean;
  v_sigue_admin boolean;
begin
  if new.id <> old.id then
    raise exception 'No se puede cambiar el identificador del usuario.';
  end if;

  if (new.rol_id is distinct from old.rol_id or new.estado is distinct from old.estado) then
    if auth.uid() is not null and auth.uid() = old.id then
      raise exception using errcode = '42501', message = 'No puedes cambiar tu propio rol ni tu estado.';
    end if;
    if auth.uid() is not null and not public.es_admin() then
      raise exception using errcode = '42501', message = 'Solo un administrador puede cambiar roles o estados.';
    end if;

    select r.nivel = 'administrador' and old.estado = 'activo' into v_era_admin
    from public.roles r where r.id = old.rol_id;
    select r.nivel = 'administrador' and new.estado = 'activo' into v_sigue_admin
    from public.roles r where r.id = new.rol_id;

    if v_era_admin and not v_sigue_admin and not exists (
      select 1 from public.perfiles p join public.roles r on r.id = p.rol_id
      where p.id <> old.id and p.estado = 'activo' and r.activo and r.nivel = 'administrador'
    ) then
      raise exception 'Debe quedar al menos un administrador activo.';
    end if;
  end if;
  return new;
end $$;

create trigger perfiles_proteger before update on public.perfiles
  for each row execute function privado.proteger_perfil();

-- ---------------------------------------------------------------------
-- 6. Roles: no borrar roles asignados ni roles del sistema
-- ---------------------------------------------------------------------
create or replace function privado.proteger_rol()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    if old.es_sistema then
      raise exception 'Los roles del sistema no se pueden eliminar.';
    end if;
    if exists (select 1 from public.perfiles where rol_id = old.id) then
      raise exception 'No se puede eliminar un rol que tiene usuarios asignados. Desactívalo o reasigna a los usuarios.';
    end if;
    return old;
  end if;

  if old.es_sistema and (new.nivel <> old.nivel or not new.activo or new.es_sistema <> old.es_sistema) then
    raise exception 'Los roles del sistema no se pueden desactivar ni cambiar de nivel.';
  end if;
  if not old.es_sistema and new.es_sistema then
    raise exception 'No se puede marcar un rol como rol del sistema.';
  end if;
  return new;
end $$;

create trigger roles_proteger before update or delete on public.roles
  for each row execute function privado.proteger_rol();

-- ---------------------------------------------------------------------
-- 7. Pedidos: transiciones, historial, actividad y notificaciones
-- ---------------------------------------------------------------------
create or replace function privado.validar_pedido()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    if old.estado <> 'borrador' then
      raise exception 'Solo se pueden eliminar pedidos en borrador. Los pedidos enviados forman parte del historial.';
    end if;
    return old;
  end if;

  if new.estado is distinct from old.estado and not public.transicion_valida(old.estado, new.estado) then
    raise exception 'Cambio de estado no permitido: de "%" a "%".',
      public.etiqueta_estado(old.estado), public.etiqueta_estado(new.estado);
  end if;
  if new.cliente_id <> old.cliente_id or new.numero_pedido <> old.numero_pedido then
    raise exception 'El cliente y el número de pedido no se pueden cambiar.';
  end if;
  new.fecha_actualizacion := now();
  return new;
end $$;

create trigger pedidos_validar before update or delete on public.pedidos
  for each row execute function privado.validar_pedido();

create or replace function privado.pedido_insertado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.historial_pedidos (pedido_id, usuario_id, estado_anterior, estado_nuevo, comentario)
  values (new.id, auth.uid(), null, new.estado,
          case when new.pedido_origen_id is not null then 'Creado a partir de un pedido anterior' else 'Pedido creado' end);
  return new;
end $$;

create trigger pedidos_insertado after insert on public.pedidos
  for each row execute function privado.pedido_insertado();

create or replace function privado.pedido_actualizado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_hist bigint;
  v_num text := '#' || new.numero_pedido;
  v_coment text := nullif(current_setting('app.comentario', true), '');
  v_cliente_actuo boolean := auth.uid() is not distinct from new.cliente_id;
begin
  if new.estado is distinct from old.estado then
    insert into public.historial_pedidos (pedido_id, usuario_id, estado_anterior, estado_nuevo, comentario)
    values (new.id, auth.uid(), old.estado, new.estado, v_coment)
    returning id into v_hist;

    perform privado.registrar_actividad(
      case new.estado when 'recibido' then 'pedido_nuevo'
                      when 'entregado' then 'entrega'
                      when 'cancelado' then 'cancelacion'
                      else 'cambio_estado' end,
      'Pedido ' || v_num || ': ' || public.etiqueta_estado(new.estado),
      new.id, new.cliente_id);

    case new.estado
      when 'recibido' then
        perform privado.notificar_personal(new.id, null, 'Nuevo pedido recibido',
          'El pedido ' || v_num || ' está esperando revisión.', 'pedido_nuevo', 'estado:' || v_hist);
      when 'en_revision' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido en revisión',
          case when old.estado = 'cotizado'
               then 'Estamos preparando una nueva cotización para tu pedido ' || v_num || '.'
               else 'Ya estamos revisando tu pedido ' || v_num || '.' end,
          'pedido_revision', 'estado:' || v_hist);
      when 'confirmado' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido confirmado',
          'Tu pedido ' || v_num || ' quedó confirmado.', 'pedido_confirmado', 'estado:' || v_hist);
      when 'en_produccion' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido en producción',
          'Ya estamos trabajando en tu pedido ' || v_num || '.', 'pedido_produccion', 'estado:' || v_hist);
      when 'listo' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido listo para entregar',
          'Tu pedido ' || v_num || ' está listo.', 'pedido_listo', 'estado:' || v_hist);
      when 'entregado' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido entregado',
          'Entregamos tu pedido ' || v_num || '. ¡Gracias! Puedes calificar el servicio.', 'pedido_entregado', 'estado:' || v_hist);
      when 'cancelado' then
        perform privado.notificar(new.cliente_id, new.id, null, 'Pedido cancelado',
          'El pedido ' || v_num || ' fue cancelado.' || coalesce(' Motivo: ' || new.motivo_cancelacion, ''),
          'pedido_cancelado', 'estado:' || v_hist);
        if v_cliente_actuo and old.estado <> 'borrador' then
          perform privado.notificar_personal(new.id, null, 'Pedido cancelado por el cliente',
            'El cliente canceló el pedido ' || v_num || '.', 'pedido_cancelado', 'estado:' || v_hist, true);
          perform privado.notificar(new.empleado_asignado_id, new.id, null, 'Pedido cancelado por el cliente',
            'El cliente canceló el pedido ' || v_num || '.', 'pedido_cancelado', 'estado:' || v_hist);
        end if;
      else
        null;
    end case;
  end if;

  if new.fecha_entrega_confirmada is distinct from old.fecha_entrega_confirmada
     and new.fecha_entrega_confirmada is not null then
    perform privado.notificar(new.cliente_id, new.id, null,
      case when old.fecha_entrega_confirmada is null then 'Fecha de entrega confirmada'
           else 'Cambió la fecha de entrega' end,
      'Pedido ' || v_num || ': entrega el ' || to_char(new.fecha_entrega_confirmada, 'DD/MM/YYYY') || '.',
      'cambio_fecha', 'fecha:' || new.id || ':' || new.fecha_entrega_confirmada || ':' || extract(epoch from now())::bigint);
    perform privado.registrar_actividad('cambio_fecha',
      'Pedido ' || v_num || ': entrega el ' || to_char(new.fecha_entrega_confirmada, 'DD/MM/YYYY'),
      new.id, new.cliente_id);
  end if;

  if new.empleado_asignado_id is distinct from old.empleado_asignado_id and new.empleado_asignado_id is not null then
    perform privado.notificar(new.empleado_asignado_id, new.id, null, 'Pedido asignado',
      'Se te asignó el pedido ' || v_num || '.', 'pedido_asignado',
      'asignado:' || new.id || ':' || new.empleado_asignado_id || ':' || extract(epoch from now())::bigint);
    perform privado.registrar_actividad('administrativa', 'Pedido ' || v_num || ' asignado a un empleado', new.id, new.cliente_id);
  end if;

  if new.prioridad is distinct from old.prioridad then
    perform privado.registrar_actividad('administrativa',
      'Pedido ' || v_num || ': prioridad ' || new.prioridad, new.id, null);
  end if;
  return new;
end $$;

create trigger pedidos_actualizado after update on public.pedidos
  for each row execute function privado.pedido_actualizado();

-- ---------------------------------------------------------------------
-- 8. Detalles: servicio activo, solo en borrador y totales consistentes
-- ---------------------------------------------------------------------
create or replace function privado.validar_detalle()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_estado text;
  v_aprobando boolean := coalesce(current_setting('app.aprobando', true), '') = 'on';
begin
  select estado into v_estado from public.pedidos
  where id = case when tg_op = 'DELETE' then old.pedido_id else new.pedido_id end;

  if tg_op = 'DELETE' then
    -- v_estado es null cuando el borrado viene en cascada desde el pedido.
    if v_estado is not null and v_estado <> 'borrador' then
      raise exception 'Solo se pueden quitar servicios de un pedido en borrador.';
    end if;
    return old;
  end if;

  if not v_aprobando then
    if v_estado is distinct from 'borrador' then
      raise exception 'Solo se pueden modificar los servicios de un pedido en borrador.';
    end if;
    if tg_op = 'UPDATE' and new.pedido_id <> old.pedido_id then
      raise exception 'Un detalle no se puede mover a otro pedido.';
    end if;
    if (tg_op = 'INSERT' or new.servicio_id <> old.servicio_id)
       and not exists (select 1 from public.servicios where id = new.servicio_id and estado_activo) then
      raise exception 'El servicio seleccionado no está disponible.';
    end if;
  end if;

  new.tamano := nullif(btrim(new.tamano), '');
  new.material := nullif(btrim(new.material), '');
  new.acabado := nullif(btrim(new.acabado), '');
  new.especificaciones := nullif(btrim(new.especificaciones), '');
  new.subtotal := round(new.cantidad * coalesce(new.precio_unitario_aprobado, 0), 2);
  return new;
end $$;

create trigger detalles_validar before insert or update or delete on public.detalles_pedido
  for each row execute function privado.validar_detalle();

create or replace function privado.recalcular_totales()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_pedido uuid := case when tg_op = 'DELETE' then old.pedido_id else new.pedido_id end;
  v_subtotal numeric(12, 2);
begin
  select coalesce(sum(subtotal), 0) into v_subtotal from public.detalles_pedido where pedido_id = v_pedido;
  update public.pedidos set subtotal = v_subtotal, total = v_subtotal
  where id = v_pedido and (subtotal <> v_subtotal or total <> v_subtotal);
  return null;
end $$;

create trigger detalles_totales after insert or update or delete on public.detalles_pedido
  for each row execute function privado.recalcular_totales();

-- ---------------------------------------------------------------------
-- 9. Cotizaciones: una aceptada no se modifica; nunca se borran
-- ---------------------------------------------------------------------
create or replace function privado.proteger_cotizacion()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Las cotizaciones no se eliminan: forman parte del historial.';
  end if;
  if old.estado <> 'enviada' then
    raise exception 'Una cotización % no se puede modificar.', old.estado;
  end if;
  if new.precio_estimado <> old.precio_estimado or new.pedido_id <> old.pedido_id
     or new.version <> old.version or new.usuario_responsable <> old.usuario_responsable then
    raise exception 'El precio, el pedido y la versión de una cotización no se pueden modificar. Crea una nueva versión.';
  end if;
  return new;
end $$;

create trigger cotizaciones_proteger before update or delete on public.cotizaciones
  for each row execute function privado.proteger_cotizacion();

create or replace function privado.cotizacion_cambiada()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_num text;
begin
  select * into v_ped from public.pedidos where id = new.pedido_id;
  v_num := '#' || v_ped.numero_pedido;

  if tg_op = 'INSERT' then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, new.id, 'Nueva cotización disponible',
      'Revisa la cotización ' || new.version || ' de tu pedido ' || v_num || ': $' || to_char(new.precio_estimado, 'FM999,999,990.00') || '.',
      'cotizacion_nueva', 'cotizacion:' || new.id);
    perform privado.registrar_actividad('cotizacion',
      'Cotización v' || new.version || ' enviada para el pedido ' || v_num, new.pedido_id, v_ped.cliente_id);
  elsif new.estado <> old.estado and new.estado in ('aceptada', 'rechazada') then
    perform privado.notificar(new.usuario_responsable, new.pedido_id, new.id,
      case new.estado when 'aceptada' then 'Cotización aceptada' else 'Cotización rechazada' end,
      'El cliente ' || case new.estado when 'aceptada' then 'aceptó' else 'rechazó' end ||
      ' la cotización v' || new.version || ' del pedido ' || v_num || '.' ||
      coalesce(' Comentario: ' || new.comentario_respuesta, ''),
      'cotizacion_' || new.estado, 'cotizacion:' || new.id || ':' || new.estado);
    perform privado.notificar_personal(new.pedido_id, new.id,
      case new.estado when 'aceptada' then 'Cotización aceptada' else 'Cotización rechazada' end,
      'Pedido ' || v_num || ': cotización v' || new.version || ' ' || new.estado || '.',
      'cotizacion_' || new.estado, 'cotizacion:' || new.id || ':' || new.estado, true);
    perform privado.registrar_actividad('cotizacion',
      'Cotización v' || new.version || ' ' || new.estado || ' (pedido ' || v_num || ')', new.pedido_id, v_ped.cliente_id);
  end if;
  return null;
end $$;

create trigger cotizaciones_cambiada after insert or update on public.cotizaciones
  for each row execute function privado.cotizacion_cambiada();

-- ---------------------------------------------------------------------
-- 10. Historial: inmutable
-- ---------------------------------------------------------------------
create or replace function privado.proteger_historial()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' and not exists (select 1 from public.pedidos where id = old.pedido_id) then
    return old; -- borrado en cascada de un pedido en borrador
  end if;
  raise exception 'El historial de pedidos no se puede modificar ni eliminar.';
end $$;

create trigger historial_proteger before update or delete on public.historial_pedidos
  for each row execute function privado.proteger_historial();

-- ---------------------------------------------------------------------
-- 11. Archivos: tipo, extensión, tamaño y ruta
-- ---------------------------------------------------------------------
create or replace function privado.validar_archivo()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_max_mb numeric := coalesce(privado.config_num('archivos_tamano_max_mb'), 10);
  v_tipos jsonb;
  v_ext text := lower(substring(new.nombre_original from '\.([A-Za-z0-9]+)$'));
  v_estado text;
begin
  select valor into v_tipos from public.configuracion where clave = 'archivos_tipos_permitidos';
  if v_tipos is null then
    v_tipos := '{"jpg":"image/jpeg","jpeg":"image/jpeg","png":"image/png","webp":"image/webp","pdf":"application/pdf"}'::jsonb;
  end if;

  if v_ext is null or not (v_tipos ? v_ext) then
    raise exception 'Tipo de archivo no permitido (.%).', coalesce(v_ext, 'sin extensión');
  end if;
  if lower(new.tipo_archivo) <> (v_tipos ->> v_ext) then
    raise exception 'El tipo del archivo (%) no coincide con su extensión (.%).', new.tipo_archivo, v_ext;
  end if;
  if new.tamano_bytes > v_max_mb * 1024 * 1024 then
    raise exception 'El archivo supera el límite de % MB.', v_max_mb;
  end if;
  if split_part(new.ruta_storage, '/', 1) <> new.pedido_id::text then
    raise exception 'La ruta del archivo no corresponde al pedido.';
  end if;
  select estado into v_estado from public.pedidos where id = new.pedido_id;
  if v_estado in ('entregado', 'cancelado') then
    raise exception 'No se pueden adjuntar archivos a un pedido %.', v_estado;
  end if;
  if new.detalle_pedido_id is not null and not exists (
    select 1 from public.detalles_pedido where id = new.detalle_pedido_id and pedido_id = new.pedido_id) then
    raise exception 'El detalle indicado no pertenece al pedido.';
  end if;
  return new;
end $$;

create trigger archivos_validar before insert on public.archivos
  for each row execute function privado.validar_archivo();

-- ---------------------------------------------------------------------
-- 12. Comentarios / mensajes: notificar a la otra parte
-- ---------------------------------------------------------------------
create or replace function privado.comentario_creado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_titulo text;
begin
  select * into v_ped from public.pedidos where id = new.pedido_id;
  v_titulo := case when new.importante then 'Mensaje importante' else 'Nuevo mensaje' end
              || ' · Pedido #' || v_ped.numero_pedido;

  if new.usuario_id = v_ped.cliente_id then
    if v_ped.empleado_asignado_id is not null then
      perform privado.notificar(v_ped.empleado_asignado_id, new.pedido_id, null, v_titulo,
        left(new.mensaje, 180), 'mensaje', 'mensaje:' || new.id);
    end if;
    perform privado.notificar_personal(new.pedido_id, null, v_titulo, left(new.mensaje, 180),
      'mensaje', 'mensaje:' || new.id, true);
  else
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null, v_titulo,
      left(new.mensaje, 180), 'mensaje', 'mensaje:' || new.id);
  end if;

  if new.importante then
    perform privado.registrar_actividad('mensaje',
      'Mensaje importante en el pedido #' || v_ped.numero_pedido, new.pedido_id, v_ped.cliente_id);
  end if;
  return null;
end $$;

create trigger comentarios_creado after insert on public.comentarios_pedido
  for each row execute function privado.comentario_creado();

-- =====================================================================
-- 13. OPERACIONES (RPC) que llama la app
-- =====================================================================

create or replace function privado.exigir_activo()
returns void language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.usuario_activo() then
    raise exception using errcode = '42501', message = 'Tu cuenta no está activa.';
  end if;
end $$;

-- Envía un borrador: valida detalles, servicios, fecha y dirección.
create or replace function public.enviar_pedido(p_pedido uuid)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_inactivos text;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if v_ped.estado <> 'borrador' then
    raise exception 'Este pedido ya fue enviado.';
  end if;
  if not exists (select 1 from public.detalles_pedido where pedido_id = p_pedido) then
    raise exception 'Agrega al menos un servicio antes de enviar el pedido.';
  end if;
  select string_agg(s.nombre, ', ') into v_inactivos
  from public.detalles_pedido d join public.servicios s on s.id = d.servicio_id
  where d.pedido_id = p_pedido and not s.estado_activo;
  if v_inactivos is not null then
    raise exception 'Estos servicios ya no están disponibles: %. Quítalos para continuar.', v_inactivos;
  end if;
  if v_ped.fecha_entrega_deseada is not null and v_ped.fecha_entrega_deseada < current_date then
    raise exception 'La fecha de entrega deseada no puede estar en el pasado.';
  end if;
  if v_ped.requiere_entrega then
    if v_ped.direccion_id is null or not exists (
      select 1 from public.direcciones where id = v_ped.direccion_id and usuario_id = auth.uid() and activa) then
      raise exception 'Elige una dirección de entrega válida.';
    end if;
  end if;

  update public.pedidos p
  set estado = 'recibido',
      fecha_envio = now(),
      direccion_entrega = case when p.requiere_entrega then (
        select d.direccion || ', ' || d.ciudad || ', ' || d.estado || ' ' || d.codigo_postal
        from public.direcciones d where d.id = p.direccion_id) end
  where p.id = p_pedido
  returning * into v_ped;
  return v_ped;
end $$;

-- Cambios manuales de estado del personal (revisión, producción, listo, entregado).
create or replace function public.cambiar_estado_pedido(p_pedido uuid, p_nuevo text, p_comentario text default null)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'No tienes permiso para cambiar el estado de pedidos.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found then
    raise exception 'Pedido no encontrado.';
  end if;
  if (v_ped.estado, p_nuevo) not in (
      ('recibido', 'en_revision'), ('confirmado', 'en_produccion'),
      ('en_produccion', 'listo'), ('listo', 'entregado')) then
    raise exception 'No se puede pasar de "%" a "%" con esta acción.',
      public.etiqueta_estado(v_ped.estado), public.etiqueta_estado(p_nuevo);
  end if;

  if not public.es_admin() then
    if v_ped.empleado_asignado_id is null and p_nuevo = 'en_revision' then
      v_ped.empleado_asignado_id := auth.uid(); -- el empleado toma el pedido
    elsif v_ped.empleado_asignado_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Este pedido está asignado a otra persona.';
    end if;
  end if;

  perform set_config('app.comentario', coalesce(p_comentario, ''), true);
  update public.pedidos
  set estado = p_nuevo, empleado_asignado_id = v_ped.empleado_asignado_id
  where id = p_pedido
  returning * into v_ped;
  perform set_config('app.comentario', '', true);
  return v_ped;
end $$;

create or replace function public.cancelar_pedido(p_pedido uuid, p_motivo text)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or not public.puede_ver_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if coalesce(char_length(btrim(p_motivo)), 0) < 3 then
    raise exception 'Escribe el motivo de la cancelación.';
  end if;

  if public.es_admin() then
    if v_ped.estado in ('entregado', 'cancelado') then
      raise exception 'Un pedido % no se puede cancelar.', lower(public.etiqueta_estado(v_ped.estado));
    end if;
  elsif v_ped.cliente_id = auth.uid() then
    if not public.cliente_puede_cancelar(v_ped.estado) then
      raise exception 'El pedido ya está en "%" y no se puede cancelar. Comunícate con nosotros.',
        public.etiqueta_estado(v_ped.estado);
    end if;
  else
    raise exception using errcode = '42501', message = 'No tienes permiso para cancelar este pedido.';
  end if;

  update public.cotizaciones set estado = 'anulada'
  where pedido_id = p_pedido and estado = 'enviada';

  perform set_config('app.comentario', btrim(p_motivo), true);
  update public.pedidos set estado = 'cancelado', motivo_cancelacion = btrim(p_motivo)
  where id = p_pedido returning * into v_ped;
  perform set_config('app.comentario', '', true);
  return v_ped;
end $$;

-- Solo administración clasifica prioridad.
create or replace function public.asignar_prioridad(p_pedido uuid, p_prioridad text)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración puede cambiar la prioridad.';
  end if;
  if p_prioridad not in ('normal', 'media', 'alta', 'urgente') then
    raise exception 'Prioridad no válida.';
  end if;
  update public.pedidos set prioridad = p_prioridad where id = p_pedido returning * into v_ped;
  if not found then raise exception 'Pedido no encontrado.'; end if;
  return v_ped;
end $$;

create or replace function public.asignar_empleado(p_pedido uuid, p_empleado uuid)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración puede asignar pedidos.';
  end if;
  if p_empleado is not null and not exists (
    select 1 from public.perfiles p join public.roles r on r.id = p.rol_id
    where p.id = p_empleado and p.estado = 'activo' and r.activo and r.nivel in ('empleado', 'administrador')) then
    raise exception 'La persona elegida no es un empleado activo.';
  end if;
  update public.pedidos set empleado_asignado_id = p_empleado
  where id = p_pedido and estado not in ('entregado', 'cancelado', 'borrador')
  returning * into v_ped;
  if not found then raise exception 'El pedido no existe o ya está cerrado.'; end if;
  return v_ped;
end $$;

create or replace function public.confirmar_fecha_entrega(p_pedido uuid, p_fecha date)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not public.puede_operar_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'No tienes permiso para confirmar la fecha de este pedido.';
  end if;
  if p_fecha is null or p_fecha < current_date then
    raise exception 'La fecha de entrega debe ser hoy o posterior.';
  end if;
  update public.pedidos set fecha_entrega_confirmada = p_fecha
  where id = p_pedido and estado in ('recibido', 'en_revision', 'cotizado', 'confirmado', 'en_produccion', 'listo')
  returning * into v_ped;
  if not found then raise exception 'El pedido no admite cambios de fecha en su estado actual.'; end if;
  return v_ped;
end $$;

-- Crea y envía una cotización (nueva versión). p_lineas:
--   [{"detalle_id": "...", "precio_unitario": 35.5}, ...]  (todas las líneas del pedido)
create or replace function public.crear_cotizacion(p_pedido uuid, p_lineas jsonb, p_observaciones text default null)
returns public.cotizaciones language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_cot public.cotizaciones;
  v_version integer;
  v_total numeric(12, 2);
  v_faltan integer;
begin
  perform privado.exigir_activo();
  if p_pedido is null then
    raise exception 'Una cotización necesita un pedido asociado.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found then
    raise exception 'Una cotización necesita un pedido existente.';
  end if;
  if not public.es_admin() then
    if not public.es_staff() then
      raise exception using errcode = '42501', message = 'Solo administración y personal autorizado pueden cotizar.';
    end if;
    if v_ped.empleado_asignado_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Solo el empleado asignado puede cotizar este pedido.';
    end if;
  end if;
  if v_ped.estado not in ('en_revision', 'cotizado') then
    raise exception 'Solo se cotizan pedidos en revisión (estado actual: %).', public.etiqueta_estado(v_ped.estado);
  end if;
  if jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) = 0 then
    raise exception 'Indica el precio de cada servicio.';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_lineas) l
    where (l ->> 'precio_unitario') is null or (l ->> 'precio_unitario')::numeric < 0) then
    raise exception 'Los precios deben ser cero o mayores.';
  end if;

  select count(*) into v_faltan from public.detalles_pedido d
  where d.pedido_id = p_pedido
    and not exists (select 1 from jsonb_array_elements(p_lineas) l where (l ->> 'detalle_id')::uuid = d.id);
  if v_faltan > 0 or exists (
    select 1 from jsonb_array_elements(p_lineas) l
    where not exists (select 1 from public.detalles_pedido d where d.id = (l ->> 'detalle_id')::uuid and d.pedido_id = p_pedido)) then
    raise exception 'La cotización debe incluir exactamente los servicios del pedido.';
  end if;

  select round(sum(d.cantidad * (l ->> 'precio_unitario')::numeric), 2) into v_total
  from jsonb_array_elements(p_lineas) l
  join public.detalles_pedido d on d.id = (l ->> 'detalle_id')::uuid;

  update public.cotizaciones set estado = 'reemplazada'
  where pedido_id = p_pedido and estado = 'enviada';

  select coalesce(max(version), 0) + 1 into v_version from public.cotizaciones where pedido_id = p_pedido;

  insert into public.cotizaciones (pedido_id, version, precio_estimado, observaciones, usuario_responsable)
  values (p_pedido, v_version, v_total, nullif(btrim(p_observaciones), ''), auth.uid())
  returning * into v_cot;

  insert into public.cotizacion_detalles (cotizacion_id, detalle_pedido_id, precio_unitario, subtotal)
  select v_cot.id, d.id, (l ->> 'precio_unitario')::numeric,
         round(d.cantidad * (l ->> 'precio_unitario')::numeric, 2)
  from jsonb_array_elements(p_lineas) l
  join public.detalles_pedido d on d.id = (l ->> 'detalle_id')::uuid;

  if v_ped.estado = 'en_revision' then
    perform set_config('app.comentario', 'Cotización v' || v_version || ' enviada', true);
    update public.pedidos set estado = 'cotizado' where id = p_pedido;
    perform set_config('app.comentario', '', true);
  end if;
  return v_cot;
end $$;

-- El cliente acepta o rechaza. Se bloquea la fila para impedir doble aceptación.
create or replace function public.responder_cotizacion(p_cotizacion uuid, p_aceptar boolean, p_comentario text default null)
returns public.cotizaciones language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_cot public.cotizaciones;
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  select * into v_cot from public.cotizaciones where id = p_cotizacion for update;
  if not found then
    raise exception using errcode = '42501', message = 'Cotización no encontrada.';
  end if;
  select * into v_ped from public.pedidos where id = v_cot.pedido_id for update;
  if v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Solo el cliente del pedido puede responder la cotización.';
  end if;
  if v_cot.estado = 'aceptada' then
    raise exception 'Esta cotización ya fue aceptada.';
  end if;
  if v_cot.estado <> 'enviada' or v_ped.estado <> 'cotizado' then
    raise exception 'Esta cotización ya no está vigente.';
  end if;

  update public.cotizaciones
  set estado = case when p_aceptar then 'aceptada' else 'rechazada' end,
      fecha_respuesta = now(),
      usuario_respuesta = auth.uid(),
      comentario_respuesta = nullif(btrim(p_comentario), '')
  where id = p_cotizacion
  returning * into v_cot;

  if p_aceptar then
    perform set_config('app.aprobando', 'on', true);
    update public.detalles_pedido d
    set precio_unitario_aprobado = cd.precio_unitario
    from public.cotizacion_detalles cd
    where cd.cotizacion_id = p_cotizacion and cd.detalle_pedido_id = d.id;
    perform set_config('app.aprobando', '', true);

    perform set_config('app.comentario', 'Cotización v' || v_cot.version || ' aceptada', true);
    update public.pedidos set estado = 'confirmado' where id = v_ped.id;
  else
    perform set_config('app.comentario', 'Cotización v' || v_cot.version || ' rechazada' ||
      coalesce(': ' || nullif(btrim(p_comentario), ''), ''), true);
    update public.pedidos set estado = 'en_revision' where id = v_ped.id;
  end if;
  perform set_config('app.comentario', '', true);
  return v_cot;
end $$;

-- Repetir pedido: copia los detalles con servicios activos a un nuevo borrador.
create or replace function public.repetir_pedido(p_pedido uuid)
returns jsonb language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_origen public.pedidos;
  v_nuevo uuid;
  v_omitidos text[];
  v_copiados integer;
begin
  perform privado.exigir_activo();
  select * into v_origen from public.pedidos where id = p_pedido;
  if not found or v_origen.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;

  select coalesce(array_agg(distinct s.nombre), '{}') into v_omitidos
  from public.detalles_pedido d join public.servicios s on s.id = d.servicio_id
  where d.pedido_id = p_pedido and not s.estado_activo;

  if not exists (
    select 1 from public.detalles_pedido d join public.servicios s on s.id = d.servicio_id
    where d.pedido_id = p_pedido and s.estado_activo) then
    raise exception 'Ninguno de los servicios de ese pedido sigue disponible.';
  end if;

  insert into public.pedidos (cliente_id, comentarios, requiere_entrega, direccion_id, pedido_origen_id)
  values (auth.uid(), v_origen.comentarios, v_origen.requiere_entrega,
          (select id from public.direcciones where id = v_origen.direccion_id and activa), p_pedido)
  returning id into v_nuevo;

  insert into public.detalles_pedido (pedido_id, servicio_id, cantidad, tamano, material, acabado, especificaciones)
  select v_nuevo, d.servicio_id, d.cantidad, d.tamano, d.material, d.acabado, d.especificaciones
  from public.detalles_pedido d join public.servicios s on s.id = d.servicio_id
  where d.pedido_id = p_pedido and s.estado_activo
  order by d.fecha_creacion;
  get diagnostics v_copiados = row_count;

  return jsonb_build_object('pedido_id', v_nuevo, 'copiados', v_copiados, 'omitidos', to_jsonb(v_omitidos));
end $$;

create or replace function public.calificar_pedido(p_pedido uuid, p_estrellas integer, p_comentario text default null)
returns public.calificaciones language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_cal public.calificaciones;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if v_ped.estado <> 'entregado' then
    raise exception 'Solo se pueden calificar pedidos entregados.';
  end if;
  if exists (select 1 from public.calificaciones where pedido_id = p_pedido) then
    raise exception 'Este pedido ya fue calificado.';
  end if;
  insert into public.calificaciones (pedido_id, cliente_id, estrellas, comentario)
  values (p_pedido, auth.uid(), p_estrellas, nullif(btrim(p_comentario), ''))
  returning * into v_cal;
  return v_cal;
end $$;

-- Dispositivos: si el token ya existía con otro usuario se reasigna (mismo
-- teléfono, otra cuenta), así nunca hay dos filas con el mismo token.
create or replace function public.registrar_dispositivo(p_token text, p_plataforma text)
returns void language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  perform privado.exigir_activo();
  insert into public.dispositivos (usuario_id, token_fcm, plataforma, activo)
  values (auth.uid(), p_token, p_plataforma, true)
  on conflict (token_fcm) do update
    set usuario_id = excluded.usuario_id, plataforma = excluded.plataforma,
        activo = true, ultimo_error = null;
end $$;

create or replace function public.desactivar_dispositivo(p_token text)
returns void language sql security definer
set search_path = public, pg_temp
as $$
  update public.dispositivos set activo = false
  where token_fcm = p_token and usuario_id = auth.uid()
$$;

create or replace function public.marcar_notificaciones_leidas(p_ids uuid[] default null)
returns integer language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_n integer;
begin
  update public.notificaciones set leida = true, fecha_lectura = now()
  where usuario_id = auth.uid() and not leida and (p_ids is null or id = any (p_ids));
  get diagnostics v_n = row_count;
  return v_n;
end $$;

-- Administración de usuarios (datos de perfil, rol y estado).
create or replace function public.admin_actualizar_usuario(
  p_usuario uuid, p_nombre text, p_apellidos text, p_telefono text, p_rol integer, p_estado text)
returns public.perfiles language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_perfil public.perfiles;
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo un administrador puede editar usuarios.';
  end if;
  if not exists (select 1 from public.roles where id = p_rol and activo) then
    raise exception 'El rol elegido no existe o está inactivo.';
  end if;
  update public.perfiles
  set nombre = btrim(p_nombre), apellidos = btrim(coalesce(p_apellidos, '')),
      telefono = nullif(regexp_replace(coalesce(p_telefono, ''), '\D', '', 'g'), ''),
      rol_id = p_rol::smallint, estado = p_estado
  where id = p_usuario
  returning * into v_perfil;
  if not found then raise exception 'Usuario no encontrado.'; end if;
  return v_perfil;
end $$;

-- ---------------------------------------------------------------------
-- 14. Estimador inteligente de entrega (solo con datos reales)
-- p_lineas: [{"servicio_id": "...", "cantidad": 3}, ...]
-- Devuelve {"estado": "estimada"|"pendiente", "fecha": "YYYY-MM-DD"|null,
--           "horas_trabajo": n, "faltan": [...], ...}
-- ---------------------------------------------------------------------
create or replace function public.estimar_entrega(p_lineas jsonb, p_excluir_pedido uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_cap numeric := privado.config_num('horas_produccion_por_dia');
  v_dias integer[];
  v_faltan text[] := '{}';
  v_horas numeric := 0;
  v_cola numeric := 0;
  v_sin_dato integer;
  v_r record;
  v_necesarios integer;
  v_fecha date := current_date;
begin
  perform privado.exigir_activo();
  if jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) = 0 then
    return jsonb_build_object('estado', 'pendiente', 'fecha', null, 'faltan', jsonb_build_array('servicios del pedido'));
  end if;

  if v_cap is null or v_cap <= 0 then
    v_faltan := v_faltan || 'capacidad diaria de producción';
  end if;
  select array(select jsonb_array_elements_text(valor)::integer) into v_dias
  from public.configuracion where clave = 'dias_laborales' and jsonb_typeof(valor) = 'array';
  if v_dias is null or cardinality(v_dias) = 0 then
    v_faltan := v_faltan || 'días laborales';
  end if;

  for v_r in
    select s.id, s.nombre, s.horas_base, s.horas_por_unidad, (l ->> 'cantidad')::numeric as cantidad
    from jsonb_array_elements(p_lineas) l
    left join public.servicios s on s.id = (l ->> 'servicio_id')::uuid
  loop
    if v_r.id is null then
      raise exception 'Uno de los servicios no existe.';
    end if;
    if v_r.cantidad is null or v_r.cantidad <= 0 then
      raise exception 'Las cantidades deben ser mayores que cero.';
    end if;
    if v_r.horas_base is null or v_r.horas_por_unidad is null then
      v_faltan := v_faltan || ('tiempo de producción de "' || v_r.nombre || '"');
    else
      v_horas := v_horas + v_r.horas_base + v_r.horas_por_unidad * v_r.cantidad;
    end if;
  end loop;

  -- Trabajo pendiente de otros pedidos ya enviados y no terminados.
  select coalesce(sum(s.horas_base + s.horas_por_unidad * d.cantidad), 0),
         count(*) filter (where s.horas_base is null or s.horas_por_unidad is null)
  into v_cola, v_sin_dato
  from public.pedidos pe
  join public.detalles_pedido d on d.pedido_id = pe.id
  join public.servicios s on s.id = d.servicio_id
  where pe.estado in ('recibido', 'en_revision', 'cotizado', 'confirmado', 'en_produccion')
    and pe.id is distinct from p_excluir_pedido;
  if v_sin_dato > 0 then
    v_faltan := v_faltan || 'tiempos de producción de pedidos en cola';
  end if;

  if cardinality(v_faltan) > 0 then
    return jsonb_build_object('estado', 'pendiente', 'fecha', null,
      'horas_trabajo', round(v_horas, 1), 'faltan', to_jsonb(v_faltan));
  end if;

  v_necesarios := greatest(1, ceil((v_cola + v_horas) / v_cap)::integer);
  while v_necesarios > 0 loop
    v_fecha := v_fecha + 1;
    if extract(isodow from v_fecha)::integer = any (v_dias) then
      v_necesarios := v_necesarios - 1;
    end if;
  end loop;

  return jsonb_build_object(
    'estado', 'estimada',
    'fecha', v_fecha,
    'horas_trabajo', round(v_horas, 1),
    'horas_en_cola', case when public.es_staff() then round(v_cola, 1) end,
    'capacidad_diaria', case when public.es_staff() then v_cap end,
    'faltan', '[]'::jsonb);
end $$;

create or replace function public.estimar_entrega_pedido(p_pedido uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_lineas jsonb;
begin
  if not public.puede_ver_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('servicio_id', servicio_id, 'cantidad', cantidad)), '[]')
  into v_lineas from public.detalles_pedido where pedido_id = p_pedido;
  return public.estimar_entrega(v_lineas, p_pedido);
end $$;

-- ---------------------------------------------------------------------
-- 15. Dashboard por rol
-- ---------------------------------------------------------------------
create or replace function public.resumen_dashboard()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_nivel text := public.nivel_actual();
  v_uid uuid := auth.uid();
  v_ventas numeric;
begin
  if v_nivel is null then
    raise exception using errcode = '42501', message = 'Tu cuenta no está activa.';
  end if;

  if v_nivel = 'administrador' then
    select sum(pe.total) into v_ventas from public.pedidos pe
    where pe.estado in ('confirmado', 'en_produccion', 'listo', 'entregado')
      and exists (select 1 from public.cotizaciones c where c.pedido_id = pe.id and c.estado = 'aceptada'
                  and c.fecha_respuesta >= date_trunc('month', now()));
    return jsonb_build_object(
      'rol', v_nivel,
      'pedidos_nuevos', (select count(*) from public.pedidos where estado = 'recibido'),
      'cotizaciones_pendientes', (select count(*) from public.cotizaciones where estado = 'enviada'),
      'por_cotizar', (select count(*) from public.pedidos where estado = 'en_revision'),
      'proximos_a_entregar', (select count(*) from public.pedidos
        where estado in ('confirmado', 'en_produccion', 'listo')
          and fecha_entrega_confirmada between current_date and current_date + 3),
      'en_produccion', (select count(*) from public.pedidos where estado = 'en_produccion'),
      'clientes', (select count(*) from public.perfiles p join public.roles r on r.id = p.rol_id where r.nivel = 'cliente'),
      'ventas_aprobadas_mes', v_ventas,
      'pagos_confirmados_mes', (select sum(monto) from public.pagos
        where estado = 'confirmado' and fecha_confirmacion >= date_trunc('month', now())));
  elsif v_nivel = 'empleado' then
    return jsonb_build_object(
      'rol', v_nivel,
      'asignados', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado not in ('entregado', 'cancelado')),
      'pendientes_revision', (select count(*) from public.pedidos
        where (estado = 'recibido' and empleado_asignado_id is null)
           or (estado = 'en_revision' and empleado_asignado_id = v_uid)),
      'en_proceso', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado in ('confirmado', 'en_produccion')),
      'proximas_entregas', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado in ('confirmado', 'en_produccion', 'listo')
          and fecha_entrega_confirmada between current_date and current_date + 3));
  else
    return jsonb_build_object(
      'rol', v_nivel,
      'pedidos_activos', (select count(*) from public.pedidos
        where cliente_id = v_uid and estado not in ('borrador', 'entregado', 'cancelado')),
      'borradores', (select count(*) from public.pedidos where cliente_id = v_uid and estado = 'borrador'),
      'cotizaciones_pendientes', (select count(*) from public.cotizaciones c
        join public.pedidos pe on pe.id = c.pedido_id where pe.cliente_id = v_uid and c.estado = 'enviada'),
      'no_leidas', (select count(*) from public.notificaciones where usuario_id = v_uid and not leida),
      'proxima_entrega', (select min(fecha_entrega_confirmada) from public.pedidos
        where cliente_id = v_uid and estado in ('confirmado', 'en_produccion', 'listo')
          and fecha_entrega_confirmada >= current_date));
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 16. Reportes (solo administración). "Ventas aprobadas" = pedidos con
-- cotización aceptada y no cancelados. "Cobrado" = pagos confirmados.
-- Las cotizaciones pendientes se informan aparte y NO cuentan como ventas.
-- ---------------------------------------------------------------------
create or replace function public.reporte_pedidos(
  p_desde date, p_hasta date, p_estado text default null,
  p_cliente uuid default null, p_servicio uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_res jsonb;
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración puede ver reportes.';
  end if;
  if p_desde is null or p_hasta is null or p_hasta < p_desde then
    raise exception 'Revisa el periodo del reporte.';
  end if;

  with base as (
    select pe.*,
           exists (select 1 from public.cotizaciones c where c.pedido_id = pe.id and c.estado = 'aceptada')
             and pe.estado <> 'cancelado' as aprobado,
           trim(cl.nombre || ' ' || cl.apellidos) as cliente_nombre,
           cl.correo as cliente_correo
    from public.pedidos pe
    join public.perfiles cl on cl.id = pe.cliente_id
    where pe.estado <> 'borrador'
      and coalesce(pe.fecha_envio, pe.fecha_creacion)::date between p_desde and p_hasta
      and (p_estado is null or pe.estado = p_estado)
      and (p_cliente is null or pe.cliente_id = p_cliente)
      and (p_servicio is null or exists (
            select 1 from public.detalles_pedido d where d.pedido_id = pe.id and d.servicio_id = p_servicio))
  )
  select jsonb_build_object(
    'resumen', (select jsonb_build_object(
        'pedidos', count(*),
        'entregados', count(*) filter (where estado = 'entregado'),
        'cancelados', count(*) filter (where estado = 'cancelado'),
        'ventas_aprobadas', coalesce(sum(total) filter (where aprobado), 0),
        'cobrado', coalesce((select sum(pg.monto) from public.pagos pg
                             where pg.estado = 'confirmado' and pg.pedido_id in (select id from base)), 0),
        'cotizado_pendiente', coalesce((select sum(c.precio_estimado) from public.cotizaciones c
                             where c.estado = 'enviada' and c.pedido_id in (select id from base)), 0))
      from base),
    'por_estado', coalesce((select jsonb_agg(jsonb_build_object('estado', estado, 'pedidos', n) order by n desc)
      from (select estado, count(*) n from base group by estado) x), '[]'),
    'por_servicio', coalesce((select jsonb_agg(jsonb_build_object(
        'servicio', s.nombre, 'unidad', s.unidad, 'cantidad', x.cantidad, 'pedidos', x.pedidos, 'importe_aprobado', x.importe)
        order by x.pedidos desc)
      from (select d.servicio_id, sum(d.cantidad) cantidad, count(distinct d.pedido_id) pedidos,
                   sum(d.subtotal) filter (where b.aprobado) importe
            from base b join public.detalles_pedido d on d.pedido_id = b.id
            where p_servicio is null or d.servicio_id = p_servicio
            group by d.servicio_id) x
      join public.servicios s on s.id = x.servicio_id), '[]'),
    'por_cliente', coalesce((select jsonb_agg(jsonb_build_object(
        'cliente', cliente_nombre, 'correo', cliente_correo, 'pedidos', n, 'importe_aprobado', importe) order by n desc)
      from (select cliente_nombre, cliente_correo, count(*) n, coalesce(sum(total) filter (where aprobado), 0) importe
            from base group by cliente_nombre, cliente_correo order by count(*) desc limit 20) x), '[]'),
    'por_dia', coalesce((select jsonb_agg(jsonb_build_object('fecha', dia, 'pedidos', n, 'importe_aprobado', importe) order by dia)
      from (select coalesce(fecha_envio, fecha_creacion)::date dia, count(*) n,
                   coalesce(sum(total) filter (where aprobado), 0) importe
            from base group by 1) x), '[]'),
    'pedidos', coalesce((select jsonb_agg(jsonb_build_object(
        'numero', numero_pedido, 'fecha', coalesce(fecha_envio, fecha_creacion), 'cliente', cliente_nombre,
        'estado', estado, 'total_aprobado', case when aprobado then total end) order by numero_pedido desc)
      from (select * from base order by numero_pedido desc limit 500) x), '[]')
  ) into v_res;
  return v_res;
end $$;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000003_seguridad_rls.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 3: privilegios y Row Level Security.
--
-- Dos capas:
--  1) Privilegios por tabla y por COLUMNA: el rol "authenticated" solo puede
--     escribir las columnas que la app necesita. Estado, precios, prioridad,
--     totales, roles y notificaciones se cambian exclusivamente con las
--     funciones RPC de la migración 2.
--  2) Políticas RLS: deciden QUÉ filas ve o toca cada usuario.
-- "anon" (sin sesión) no tiene acceso a ninguna tabla.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Quitar los privilegios que Supabase concede por defecto
-- ---------------------------------------------------------------------
revoke all on all tables in schema public from anon, authenticated;
revoke all on all sequences in schema public from anon, authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
revoke all on all tables in schema privado from public, anon, authenticated;
revoke execute on all functions in schema privado from public, anon, authenticated;

grant usage on schema public to anon, authenticated;
grant usage on all sequences in schema public to authenticated;

-- Funciones auxiliares usadas dentro de las políticas.
grant execute on function
  public.nivel_actual(), public.es_admin(), public.es_staff(), public.usuario_activo(),
  public.puede_ver_pedido(uuid), public.puede_operar_pedido(uuid), public.pedido_de_ruta(text),
  public.puede_subir_archivo(uuid), public.puede_borrar_archivo(text),
  public.transicion_valida(text, text), public.etiqueta_estado(text), public.cliente_puede_cancelar(text)
to authenticated;

-- Operaciones de la app.
grant execute on function
  public.enviar_pedido(uuid),
  public.cambiar_estado_pedido(uuid, text, text),
  public.cancelar_pedido(uuid, text),
  public.asignar_prioridad(uuid, text),
  public.asignar_empleado(uuid, uuid),
  public.confirmar_fecha_entrega(uuid, date),
  public.crear_cotizacion(uuid, jsonb, text),
  public.responder_cotizacion(uuid, boolean, text),
  public.repetir_pedido(uuid),
  public.calificar_pedido(uuid, integer, text),
  public.registrar_dispositivo(text, text),
  public.desactivar_dispositivo(text),
  public.marcar_notificaciones_leidas(uuid[]),
  public.admin_actualizar_usuario(uuid, text, text, text, integer, text),
  public.estimar_entrega(jsonb, uuid),
  public.estimar_entrega_pedido(uuid),
  public.resumen_dashboard(),
  public.reporte_pedidos(date, date, text, uuid, uuid)
to authenticated;

-- ---------------------------------------------------------------------
-- Activar RLS en todas las tablas
-- ---------------------------------------------------------------------
alter table public.roles               enable row level security;
alter table public.perfiles            enable row level security;
alter table public.servicios           enable row level security;
alter table public.direcciones         enable row level security;
alter table public.pedidos             enable row level security;
alter table public.detalles_pedido     enable row level security;
alter table public.archivos            enable row level security;
alter table public.cotizaciones        enable row level security;
alter table public.cotizacion_detalles enable row level security;
alter table public.notificaciones      enable row level security;
alter table public.historial_pedidos   enable row level security;
alter table public.dispositivos        enable row level security;
alter table public.comentarios_pedido  enable row level security;
alter table public.calificaciones      enable row level security;
alter table public.actividad           enable row level security;
alter table public.pagos               enable row level security;
alter table public.configuracion       enable row level security;
alter table privado.ajustes            enable row level security;

-- ---------------------------------------------------------------------
-- ROLES: todos los usuarios activos los leen; solo administración escribe
-- ---------------------------------------------------------------------
grant select, delete on public.roles to authenticated;
grant insert (nombre, descripcion, nivel, activo) on public.roles to authenticated;
grant update (nombre, descripcion, activo) on public.roles to authenticated;

create policy roles_leer on public.roles for select to authenticated
  using (public.usuario_activo());
create policy roles_crear on public.roles for insert to authenticated
  with check (public.es_admin());
create policy roles_editar on public.roles for update to authenticated
  using (public.es_admin()) with check (public.es_admin());
create policy roles_borrar on public.roles for delete to authenticated
  using (public.es_admin());

-- ---------------------------------------------------------------------
-- PERFILES: cada quien ve el suyo; el personal ve a todos.
-- Cada usuario edita solo nombre, apellidos y teléfono de SU perfil.
-- Rol y estado: solo con admin_actualizar_usuario().
-- ---------------------------------------------------------------------
grant select on public.perfiles to authenticated;
grant update (nombre, apellidos, telefono) on public.perfiles to authenticated;

create policy perfiles_leer on public.perfiles for select to authenticated
  using (id = auth.uid() or public.es_staff());
create policy perfiles_editar_propio on public.perfiles for update to authenticated
  using (id = auth.uid() and public.usuario_activo())
  with check (id = auth.uid());

-- ---------------------------------------------------------------------
-- SERVICIOS: lectura para usuarios activos; alta/edición solo administración.
-- No se borran (se desactivan) para no romper pedidos históricos.
-- ---------------------------------------------------------------------
grant select on public.servicios to authenticated;
grant insert (nombre, descripcion, unidad, precio_referencia, horas_base, horas_por_unidad, estado_activo)
  on public.servicios to authenticated;
grant update (nombre, descripcion, unidad, precio_referencia, horas_base, horas_por_unidad, estado_activo)
  on public.servicios to authenticated;

create policy servicios_leer on public.servicios for select to authenticated
  using (public.usuario_activo());
create policy servicios_crear on public.servicios for insert to authenticated
  with check (public.es_admin());
create policy servicios_editar on public.servicios for update to authenticated
  using (public.es_admin()) with check (public.es_admin());

-- ---------------------------------------------------------------------
-- DIRECCIONES: del propio usuario; el personal las lee para entregar.
-- Baja lógica con "activa = false".
-- ---------------------------------------------------------------------
grant select on public.direcciones to authenticated;
grant insert (alias, direccion, ciudad, estado, codigo_postal, referencias, predeterminada)
  on public.direcciones to authenticated;
grant update (alias, direccion, ciudad, estado, codigo_postal, referencias, predeterminada, activa)
  on public.direcciones to authenticated;

create policy direcciones_leer on public.direcciones for select to authenticated
  using ((usuario_id = auth.uid() and public.usuario_activo()) or public.es_staff());
create policy direcciones_crear on public.direcciones for insert to authenticated
  with check (usuario_id = auth.uid() and public.usuario_activo());
create policy direcciones_editar on public.direcciones for update to authenticated
  using (usuario_id = auth.uid() and public.usuario_activo())
  with check (usuario_id = auth.uid());

-- ---------------------------------------------------------------------
-- PEDIDOS
-- ---------------------------------------------------------------------
grant select, delete on public.pedidos to authenticated;
grant insert (comentarios, fecha_entrega_deseada, direccion_id, requiere_entrega) on public.pedidos to authenticated;
grant update (comentarios, fecha_entrega_deseada, direccion_id, requiere_entrega) on public.pedidos to authenticated;

create policy pedidos_leer on public.pedidos for select to authenticated
  using (public.usuario_activo() and (cliente_id = auth.uid() or (public.es_staff() and estado <> 'borrador')));

create policy pedidos_crear on public.pedidos for insert to authenticated
  with check (
    cliente_id = auth.uid()
    and estado = 'borrador'
    and public.usuario_activo()
    and (direccion_id is null or exists (
      select 1 from public.direcciones d where d.id = direccion_id and d.usuario_id = auth.uid() and d.activa))
  );

create policy pedidos_editar_borrador on public.pedidos for update to authenticated
  using (cliente_id = auth.uid() and estado = 'borrador' and public.usuario_activo())
  with check (
    cliente_id = auth.uid() and estado = 'borrador'
    and (direccion_id is null or exists (
      select 1 from public.direcciones d where d.id = direccion_id and d.usuario_id = auth.uid() and d.activa))
  );

create policy pedidos_borrar_borrador on public.pedidos for delete to authenticated
  using (cliente_id = auth.uid() and estado = 'borrador');

-- ---------------------------------------------------------------------
-- DETALLES_PEDIDO: se leen con el pedido; el cliente los edita en borrador.
-- precio_unitario_aprobado y subtotal no son escribibles desde la app.
-- ---------------------------------------------------------------------
grant select, delete on public.detalles_pedido to authenticated;
grant insert (pedido_id, servicio_id, cantidad, tamano, material, acabado, especificaciones)
  on public.detalles_pedido to authenticated;
grant update (servicio_id, cantidad, tamano, material, acabado, especificaciones)
  on public.detalles_pedido to authenticated;

create policy detalles_leer on public.detalles_pedido for select to authenticated
  using (public.puede_ver_pedido(pedido_id));

create policy detalles_crear on public.detalles_pedido for insert to authenticated
  with check (exists (
    select 1 from public.pedidos pe
    where pe.id = pedido_id and pe.cliente_id = auth.uid() and pe.estado = 'borrador')
    and public.usuario_activo());

create policy detalles_editar on public.detalles_pedido for update to authenticated
  using (exists (
    select 1 from public.pedidos pe
    where pe.id = pedido_id and pe.cliente_id = auth.uid() and pe.estado = 'borrador')
    and public.usuario_activo());

create policy detalles_borrar on public.detalles_pedido for delete to authenticated
  using (exists (
    select 1 from public.pedidos pe
    where pe.id = pedido_id and pe.cliente_id = auth.uid() and pe.estado = 'borrador'));

-- ---------------------------------------------------------------------
-- ARCHIVOS
-- ---------------------------------------------------------------------
grant select, delete on public.archivos to authenticated;
grant insert (pedido_id, detalle_pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
  on public.archivos to authenticated;

create policy archivos_leer on public.archivos for select to authenticated
  using (public.puede_ver_pedido(pedido_id));
create policy archivos_crear on public.archivos for insert to authenticated
  with check (usuario_cargador = auth.uid() and public.puede_subir_archivo(pedido_id));
create policy archivos_borrar on public.archivos for delete to authenticated
  using (public.puede_borrar_archivo(ruta_storage));

-- ---------------------------------------------------------------------
-- COTIZACIONES: solo lectura desde la app (se crean y responden por RPC)
-- ---------------------------------------------------------------------
grant select on public.cotizaciones, public.cotizacion_detalles to authenticated;

create policy cotizaciones_leer on public.cotizaciones for select to authenticated
  using (public.puede_ver_pedido(pedido_id));
create policy cotizacion_detalles_leer on public.cotizacion_detalles for select to authenticated
  using (exists (select 1 from public.cotizaciones c
                 where c.id = cotizacion_id and public.puede_ver_pedido(c.pedido_id)));

-- ---------------------------------------------------------------------
-- NOTIFICACIONES: cada usuario ve las suyas. Se marcan leídas por RPC.
-- ---------------------------------------------------------------------
grant select on public.notificaciones to authenticated;
create policy notificaciones_leer on public.notificaciones for select to authenticated
  using (usuario_id = auth.uid());

-- ---------------------------------------------------------------------
-- HISTORIAL: lectura con el pedido; nadie escribe desde la app.
-- ---------------------------------------------------------------------
grant select on public.historial_pedidos to authenticated;
create policy historial_leer on public.historial_pedidos for select to authenticated
  using (public.puede_ver_pedido(pedido_id));

-- ---------------------------------------------------------------------
-- DISPOSITIVOS: el usuario ve y borra los suyos; altas por RPC.
-- ---------------------------------------------------------------------
grant select, delete on public.dispositivos to authenticated;
create policy dispositivos_leer on public.dispositivos for select to authenticated
  using (usuario_id = auth.uid());
create policy dispositivos_borrar on public.dispositivos for delete to authenticated
  using (usuario_id = auth.uid());

-- ---------------------------------------------------------------------
-- COMENTARIOS
-- ---------------------------------------------------------------------
grant select on public.comentarios_pedido to authenticated;
grant insert (pedido_id, mensaje, importante) on public.comentarios_pedido to authenticated;
create policy comentarios_leer on public.comentarios_pedido for select to authenticated
  using (public.puede_ver_pedido(pedido_id));
create policy comentarios_crear on public.comentarios_pedido for insert to authenticated
  with check (usuario_id = auth.uid() and public.puede_ver_pedido(pedido_id)
              and exists (select 1 from public.pedidos pe where pe.id = pedido_id and pe.estado <> 'borrador'));

-- ---------------------------------------------------------------------
-- CALIFICACIONES (alta por RPC)
-- ---------------------------------------------------------------------
grant select on public.calificaciones to authenticated;
create policy calificaciones_leer on public.calificaciones for select to authenticated
  using (public.puede_ver_pedido(pedido_id));

-- ---------------------------------------------------------------------
-- ACTIVIDAD: el personal ve todo; el cliente, lo de sus pedidos.
-- ---------------------------------------------------------------------
grant select on public.actividad to authenticated;
create policy actividad_leer on public.actividad for select to authenticated
  using (public.es_staff() or (cliente_id = auth.uid() and public.usuario_activo()));

-- ---------------------------------------------------------------------
-- PAGOS: solo lectura (administración o el cliente del pedido).
-- Ningún rol de la app puede insertar ni modificar pagos.
-- ---------------------------------------------------------------------
grant select on public.pagos to authenticated;
create policy pagos_leer on public.pagos for select to authenticated
  using (public.es_admin() or exists (
    select 1 from public.pedidos pe where pe.id = pedido_id and pe.cliente_id = auth.uid()));

-- ---------------------------------------------------------------------
-- CONFIGURACIÓN: lectura para usuarios activos; escritura administración.
-- ---------------------------------------------------------------------
grant select on public.configuracion to authenticated;
grant insert (clave, valor, descripcion) on public.configuracion to authenticated;
grant update (valor, descripcion) on public.configuracion to authenticated;
create policy configuracion_leer on public.configuracion for select to authenticated
  using (public.usuario_activo());
create policy configuracion_crear on public.configuracion for insert to authenticated
  with check (public.es_admin());
create policy configuracion_editar on public.configuracion for update to authenticated
  using (public.es_admin()) with check (public.es_admin());

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000004_storage_realtime_push.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 4: Storage (bucket privado), Realtime y disparo de push.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Storage: bucket privado con límite de tamaño y tipos MIME permitidos.
-- Ruta de cada archivo: <pedido_id>/<uuid>.<ext>
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('archivos-pedidos', 'archivos-pedidos', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists archivos_pedidos_leer on storage.objects;
drop policy if exists archivos_pedidos_subir on storage.objects;
drop policy if exists archivos_pedidos_borrar on storage.objects;

create policy archivos_pedidos_leer on storage.objects for select to authenticated
  using (bucket_id = 'archivos-pedidos' and public.puede_ver_pedido(public.pedido_de_ruta(name)));

create policy archivos_pedidos_subir on storage.objects for insert to authenticated
  with check (bucket_id = 'archivos-pedidos' and public.puede_subir_archivo(public.pedido_de_ruta(name)));

create policy archivos_pedidos_borrar on storage.objects for delete to authenticated
  using (bucket_id = 'archivos-pedidos' and public.puede_borrar_archivo(name));

-- ---------------------------------------------------------------------
-- Realtime: tablas que la app escucha. Realtime respeta las políticas RLS.
-- ---------------------------------------------------------------------
do $$
declare
  t text;
begin
  foreach t in array array['pedidos', 'notificaciones', 'historial_pedidos', 'cotizaciones',
                           'comentarios_pedido', 'actividad', 'detalles_pedido', 'archivos']
  loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- Push: cada notificación nueva llama a la Edge Function "enviar-push"
-- mediante pg_net (asíncrono; no bloquea la operación del usuario).
-- La URL y el secreto se guardan en privado.ajustes (ver docs/SUPABASE.md):
--   insert into privado.ajustes values
--     ('push_url', 'https://<ref>.supabase.co/functions/v1/enviar-push'),
--     ('push_secret', '<el mismo valor que PUSH_WEBHOOK_SECRET>');
-- ---------------------------------------------------------------------
do $$
begin
  create extension if not exists pg_net with schema extensions;
exception when others then
  raise notice 'pg_net no está disponible aquí (normal en PostgreSQL local): %', sqlerrm;
end $$;

create or replace function privado.disparar_push()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_url text;
  v_secreto text;
begin
  select valor into v_url from privado.ajustes where clave = 'push_url';
  select valor into v_secreto from privado.ajustes where clave = 'push_secret';
  if v_url is null or v_secreto is null then
    return null; -- push aún no configurado: la notificación queda en la app
  end if;
  begin
    perform net.http_post(
      url := v_url,
      body := jsonb_build_object('notificacion_id', new.id),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secreto),
      timeout_milliseconds := 8000);
  exception when others then
    raise warning 'No se pudo encolar el push de la notificación %: %', new.id, sqlerrm;
  end;
  return null;
end $$;

revoke execute on function privado.disparar_push() from public, anon, authenticated;

drop trigger if exists notificaciones_push on public.notificaciones;
create trigger notificaciones_push after insert on public.notificaciones
  for each row execute function privado.disparar_push();

-- Atajo para el instalador: convierte una cuenta registrada en administrador.
-- Solo se puede ejecutar desde el editor SQL (rol postgres), nunca desde la app.
create or replace function privado.promover_a_administrador(p_correo text)
returns void language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  update public.perfiles
  set rol_id = (select id from public.roles where es_sistema and nivel = 'administrador' order by id limit 1)
  where lower(correo) = lower(p_correo);
  if not found then
    raise exception 'No existe una cuenta con el correo %. Regístrala primero en la app.', p_correo;
  end if;
end $$;
revoke execute on function privado.promover_a_administrador(text) from public, anon, authenticated;

-- La Edge Function "enviar-push" reclama cada notificación antes de enviarla:
-- solo una ejecución consigue pasarla a "enviando" (evita pushes duplicados).
-- Solo la puede ejecutar service_role (la propia Edge Function).
create or replace function public.reclamar_notificacion_push(p_id uuid, p_max_intentos integer default 5)
returns setof public.notificaciones language sql security definer
set search_path = public, pg_temp
as $$
  update public.notificaciones
  set push_estado = 'enviando', push_intentos = push_intentos + 1
  where id = p_id
    and push_intentos < p_max_intentos
    and (push_estado in ('pendiente', 'error')
         or (push_estado = 'enviando' and fecha_creacion < now() - interval '5 minutes'))
  returning *
$$;
revoke execute on function public.reclamar_notificacion_push(uuid, integer) from public, anon, authenticated;
grant execute on function public.reclamar_notificacion_push(uuid, integer) to service_role;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000005_datos_iniciales.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 5: datos iniciales (roles, servicios de LavaYa y configuración).
-- Es idempotente: se puede volver a ejecutar sin duplicar datos.
-- =====================================================================

insert into public.roles (nombre, descripcion, nivel, es_sistema)
values
  ('Administrador', 'Gestiona usuarios, roles, servicios, pedidos y reportes.', 'administrador', true),
  ('Empleado', 'Revisa, cotiza y da seguimiento a los pedidos asignados.', 'empleado', true),
  ('Cliente', 'Crea pedidos, responde cotizaciones y sigue sus entregas.', 'cliente', true),
  ('Repartidor', 'Rol heredado de LavaYa: empleado que recoge y entrega a domicilio.', 'empleado', false)
on conflict ((lower(nombre))) do nothing;

insert into public.servicios (nombre, descripcion, unidad, precio_referencia, horas_base, horas_por_unidad)
values
  ('Solo lavado', 'Lavado y secado de ropa de uso diario.', 'kg', 28.00, 2, 0.25),
  ('Lavado y planchado', 'Lavado, secado y planchado listo para guardar.', 'kg', 45.00, 3, 0.50),
  ('Planchado', 'Solo planchado de prendas limpias.', 'pieza', 15.00, 1, 0.15),
  ('Edredones y cobijas', 'Lavado de piezas voluminosas.', 'pieza', 120.00, 4, 1.00),
  ('Tintorería', 'Limpieza en seco de prendas delicadas.', 'pieza', 95.00, 24, 0.50)
on conflict ((lower(nombre))) do nothing;

insert into public.configuracion (clave, valor, descripcion)
values
  ('horas_produccion_por_dia', '16'::jsonb, 'Horas de trabajo disponibles por día (todas las estaciones).'),
  ('dias_laborales', '[1, 2, 3, 4, 5, 6]'::jsonb, 'Días ISO en que se trabaja (1 = lunes ... 7 = domingo).'),
  ('archivos_tamano_max_mb', '10'::jsonb, 'Tamaño máximo por archivo adjunto, en MB.'),
  ('archivos_tipos_permitidos',
   '{"jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "pdf": "application/pdf"}'::jsonb,
   'Extensiones permitidas y su tipo MIME.')
on conflict (clave) do nothing;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000006_metodos_pago.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 6: métodos de pago.
--
-- Principio: NINGÚN pedido se marca como pagado sin confirmación real.
--  - Efectivo / tarjeta al entregar: el personal registra el pago cuando
--    lo recibe físicamente (registrar_pago).
--  - Transferencia SPEI: el cliente informa la referencia (informar_pago,
--    queda "pendiente") y el personal la confirma o rechaza al verla en el
--    banco (confirmar_pago / rechazar_pago).
--  - Pago en línea: registrado pero INACTIVO. Solo podrá activarse cuando un
--    procesador real (webhook del proveedor) inserte pagos confirmados.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Catálogo de métodos de pago
-- ---------------------------------------------------------------------
create table public.metodos_pago (
  clave                text primary key check (clave ~ '^[a-z_]{3,30}$'),
  nombre               text not null check (char_length(btrim(nombre)) between 3 and 60),
  descripcion          text not null default '',
  requiere_referencia  boolean not null default false,
  en_linea             boolean not null default false,
  activo               boolean not null default true,
  orden                smallint not null default 0
);

insert into public.metodos_pago (clave, nombre, descripcion, requiere_referencia, en_linea, activo, orden) values
  ('efectivo', 'Efectivo al entregar',
   'Pagas en efectivo cuando recibes tu pedido.', false, false, true, 1),
  ('tarjeta_entrega', 'Tarjeta al entregar',
   'Pagas con tarjeta de débito o crédito en la terminal al recibir tu pedido.', false, false, true, 2),
  ('transferencia', 'Transferencia SPEI',
   'Transfieres a la cuenta de LavaYa y nos compartes la referencia; lo confirmamos al verlo en el banco.', true, false, true, 3),
  ('pago_en_linea', 'Pago en línea con tarjeta',
   'Próximamente. Requiere integrar un procesador de pagos.', false, true, false, 4)
on conflict (clave) do nothing;

-- Un método "en línea" no se puede activar sin una integración real.
create or replace function privado.proteger_metodo_pago()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Los métodos de pago no se eliminan; desactívalos.';
  end if;
  if new.en_linea and new.activo and coalesce(current_setting('app.integracion_pagos', true), '') <> 'on' then
    raise exception 'El pago en línea requiere integrar un procesador de pagos antes de activarse.';
  end if;
  if tg_op = 'UPDATE' and (new.clave <> old.clave or new.en_linea <> old.en_linea) then
    raise exception 'La clave y el tipo de un método de pago no se pueden cambiar.';
  end if;
  return new;
end $$;

create trigger metodos_pago_proteger before insert or update or delete on public.metodos_pago
  for each row execute function privado.proteger_metodo_pago();

-- ---------------------------------------------------------------------
-- Método elegido en el pedido
-- ---------------------------------------------------------------------
alter table public.pedidos
  add column metodo_pago text not null default 'efectivo' references public.metodos_pago (clave);

create or replace function privado.validar_metodo_pedido()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if (tg_op = 'INSERT' or new.metodo_pago is distinct from old.metodo_pago)
     and not exists (select 1 from public.metodos_pago where clave = new.metodo_pago and activo) then
    raise exception 'Ese método de pago no está disponible.';
  end if;
  return new;
end $$;

create trigger pedidos_metodo_pago before insert or update of metodo_pago on public.pedidos
  for each row execute function privado.validar_metodo_pedido();

-- ---------------------------------------------------------------------
-- Pagos: columnas nuevas y estados
-- ---------------------------------------------------------------------
alter table public.pagos
  add constraint pagos_metodo_fkey foreign key (metodo) references public.metodos_pago (clave);
alter table public.pagos
  add column referencia      text check (referencia is null or char_length(referencia) <= 120),
  add column registrado_por  uuid references public.perfiles (id),
  add column confirmado_por  uuid references public.perfiles (id),
  add column motivo_rechazo  text;

alter table public.pagos drop constraint if exists pagos_estado_check;
alter table public.pagos add constraint pagos_estado_check
  check (estado in ('pendiente', 'confirmado', 'rechazado', 'fallido', 'reembolsado'));
create index pagos_pendientes_idx on public.pagos (fecha_creacion) where estado = 'pendiente';

-- Pagos confirmados o rechazados no se modifican; ningún pago se borra.
create or replace function privado.proteger_pago()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Los pagos no se eliminan: forman parte del historial.';
  end if;
  if old.estado <> 'pendiente' and coalesce(current_setting('app.integracion_pagos', true), '') <> 'on' then
    raise exception 'Un pago % ya no se puede modificar.', old.estado;
  end if;
  if new.monto <> old.monto or new.pedido_id <> old.pedido_id then
    raise exception 'El monto y el pedido de un pago no se pueden cambiar.';
  end if;
  return new;
end $$;

create trigger pagos_proteger before update or delete on public.pagos
  for each row execute function privado.proteger_pago();

-- ---------------------------------------------------------------------
-- Auxiliares
-- ---------------------------------------------------------------------
create or replace function public.total_pagado(p_pedido uuid)
returns numeric language sql stable security definer
set search_path = public, pg_temp
as $$
  select coalesce(sum(monto), 0) from public.pagos where pedido_id = p_pedido and estado = 'confirmado'
$$;

-- Saldo pendiente del total aprobado (descontando pagos confirmados y, si se
-- pide, los pendientes de verificar).
create or replace function privado.saldo_pedido(p_pedido uuid, p_incluir_pendientes boolean)
returns numeric language sql stable security definer
set search_path = public, pg_temp
as $$
  select pe.total - coalesce(sum(pg.monto) filter (
           where pg.estado = 'confirmado' or (p_incluir_pendientes and pg.estado = 'pendiente')), 0)
  from public.pedidos pe
  left join public.pagos pg on pg.pedido_id = pe.id
  where pe.id = p_pedido
  group by pe.total
$$;

-- ---------------------------------------------------------------------
-- RPC
-- ---------------------------------------------------------------------

-- El cliente cambia el método mientras no haya pagos y el pedido siga abierto.
create or replace function public.cambiar_metodo_pago(p_pedido uuid, p_metodo text)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if v_ped.estado in ('entregado', 'cancelado') then
    raise exception 'El pedido ya está cerrado.';
  end if;
  if exists (select 1 from public.pagos where pedido_id = p_pedido and estado in ('pendiente', 'confirmado')) then
    raise exception 'Ya hay un pago registrado para este pedido; no se puede cambiar el método.';
  end if;
  update public.pedidos set metodo_pago = p_metodo where id = p_pedido returning * into v_ped;
  return v_ped;
end $$;

-- El cliente informa una transferencia. Queda PENDIENTE hasta que el personal la verifique.
create or replace function public.informar_pago(p_pedido uuid, p_referencia text, p_monto numeric)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_pago public.pagos;
  v_metodo public.metodos_pago;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  select * into v_metodo from public.metodos_pago where clave = v_ped.metodo_pago;
  if not v_metodo.requiere_referencia then
    raise exception 'Con "%" el pago se registra al entregar; no hace falta informarlo.', v_metodo.nombre;
  end if;
  if v_ped.estado not in ('confirmado', 'en_produccion', 'listo', 'entregado') or v_ped.total <= 0 then
    raise exception 'Podrás pagar cuando aceptes la cotización.';
  end if;
  if coalesce(char_length(btrim(p_referencia)), 0) < 4 then
    raise exception 'Escribe la referencia o clave de rastreo de la transferencia.';
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'El monto debe ser mayor que cero.';
  end if;
  if p_monto > privado.saldo_pedido(p_pedido, true) then
    raise exception 'El monto supera el saldo pendiente (%).', to_char(privado.saldo_pedido(p_pedido, true), 'FM999,999,990.00');
  end if;

  insert into public.pagos (pedido_id, monto, metodo, referencia, estado, registrado_por)
  values (p_pedido, round(p_monto, 2), v_ped.metodo_pago, btrim(p_referencia), 'pendiente', auth.uid())
  returning * into v_pago;
  return v_pago;
end $$;

-- El personal registra un pago que recibió físicamente (efectivo, terminal, transferencia ya verificada).
create or replace function public.registrar_pago(p_pedido uuid, p_metodo text, p_monto numeric, p_referencia text default null)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_pago public.pagos;
begin
  perform privado.exigir_activo();
  if not public.puede_operar_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'Solo el empleado asignado o administración registran pagos.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if v_ped.estado not in ('confirmado', 'en_produccion', 'listo', 'entregado') or v_ped.total <= 0 then
    raise exception 'Solo se registran pagos de pedidos con cotización aceptada.';
  end if;
  if not exists (select 1 from public.metodos_pago where clave = p_metodo and activo and not en_linea) then
    raise exception 'Método de pago no válido para registro manual.';
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'El monto debe ser mayor que cero.';
  end if;
  if p_monto > privado.saldo_pedido(p_pedido, false) then
    raise exception 'El monto supera el saldo pendiente (%).', to_char(privado.saldo_pedido(p_pedido, false), 'FM999,999,990.00');
  end if;

  insert into public.pagos (pedido_id, monto, metodo, referencia, estado, registrado_por, confirmado_por, fecha_confirmacion)
  values (p_pedido, round(p_monto, 2), p_metodo, nullif(btrim(p_referencia), ''), 'confirmado', auth.uid(), auth.uid(), now())
  returning * into v_pago;
  return v_pago;
end $$;

create or replace function public.confirmar_pago(p_pago uuid)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_pago public.pagos;
begin
  perform privado.exigir_activo();
  select * into v_pago from public.pagos where id = p_pago for update;
  if not found or not public.puede_operar_pedido(v_pago.pedido_id) then
    raise exception using errcode = '42501', message = 'Solo el empleado asignado o administración confirman pagos.';
  end if;
  if v_pago.estado <> 'pendiente' then
    raise exception 'Este pago ya fue %.', v_pago.estado;
  end if;
  if v_pago.monto > privado.saldo_pedido(v_pago.pedido_id, false) then
    raise exception 'El monto supera el saldo pendiente del pedido.';
  end if;
  update public.pagos set estado = 'confirmado', confirmado_por = auth.uid(), fecha_confirmacion = now()
  where id = p_pago returning * into v_pago;
  return v_pago;
end $$;

create or replace function public.rechazar_pago(p_pago uuid, p_motivo text)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_pago public.pagos;
begin
  perform privado.exigir_activo();
  select * into v_pago from public.pagos where id = p_pago for update;
  if not found or not public.puede_operar_pedido(v_pago.pedido_id) then
    raise exception using errcode = '42501', message = 'Solo el empleado asignado o administración revisan pagos.';
  end if;
  if v_pago.estado <> 'pendiente' then
    raise exception 'Este pago ya fue %.', v_pago.estado;
  end if;
  if coalesce(char_length(btrim(p_motivo)), 0) < 3 then
    raise exception 'Escribe el motivo del rechazo.';
  end if;
  update public.pagos set estado = 'rechazado', motivo_rechazo = btrim(p_motivo), confirmado_por = auth.uid()
  where id = p_pago returning * into v_pago;
  return v_pago;
end $$;

-- Cobrado por método en un periodo (solo administración).
create or replace function public.reporte_pagos(p_desde date, p_hasta date)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración puede ver reportes.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'metodo', m.nombre,
             'confirmados', x.n_conf, 'cobrado', x.cobrado,
             'pendientes', x.n_pend, 'por_verificar', x.por_verificar) order by m.orden)
    from public.metodos_pago m
    join (
      select pg.metodo,
             count(*) filter (where pg.estado = 'confirmado') n_conf,
             coalesce(sum(pg.monto) filter (where pg.estado = 'confirmado'), 0) cobrado,
             count(*) filter (where pg.estado = 'pendiente') n_pend,
             coalesce(sum(pg.monto) filter (where pg.estado = 'pendiente'), 0) por_verificar
      from public.pagos pg
      where coalesce(pg.fecha_confirmacion, pg.fecha_creacion)::date between p_desde and p_hasta
      group by pg.metodo
    ) x on x.metodo = m.clave), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- Notificaciones y actividad de pagos
-- ---------------------------------------------------------------------
create or replace function privado.pago_cambiado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_num text;
  v_monto text := '$' || to_char(new.monto, 'FM999,999,990.00');
begin
  select * into v_ped from public.pedidos where id = new.pedido_id;
  v_num := '#' || v_ped.numero_pedido;

  if tg_op = 'INSERT' and new.estado = 'pendiente' then
    perform privado.notificar_personal(new.pedido_id, null, 'Pago por verificar',
      'Pedido ' || v_num || ': el cliente informó una transferencia de ' || v_monto || '.',
      'pago_pendiente', 'pago:' || new.id, true);
    perform privado.notificar(v_ped.empleado_asignado_id, new.pedido_id, null, 'Pago por verificar',
      'Pedido ' || v_num || ': el cliente informó una transferencia de ' || v_monto || '.',
      'pago_pendiente', 'pago:' || new.id);
    perform privado.registrar_actividad('pago', 'Pago informado (' || v_monto || ') en el pedido ' || v_num,
      new.pedido_id, v_ped.cliente_id);
  elsif new.estado = 'confirmado' and (tg_op = 'INSERT' or old.estado <> 'confirmado') then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null,
      case when public.total_pagado(new.pedido_id) >= v_ped.total then 'Pedido pagado' else 'Pago recibido' end,
      'Registramos tu pago de ' || v_monto || ' del pedido ' || v_num || '.',
      'pago_confirmado', 'pago:' || new.id || ':confirmado');
    perform privado.registrar_actividad('pago', 'Pago confirmado (' || v_monto || ') en el pedido ' || v_num,
      new.pedido_id, v_ped.cliente_id);
  elsif tg_op = 'UPDATE' and new.estado = 'rechazado' and old.estado <> 'rechazado' then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null, 'Pago no confirmado',
      'No pudimos confirmar tu pago de ' || v_monto || ' del pedido ' || v_num || '. Motivo: ' || new.motivo_rechazo,
      'pago_rechazado', 'pago:' || new.id || ':rechazado');
  end if;
  return null;
end $$;

create trigger pagos_cambiado after insert or update on public.pagos
  for each row execute function privado.pago_cambiado();

-- ---------------------------------------------------------------------
-- Datos bancarios para transferencias (los edita administración)
-- ---------------------------------------------------------------------
insert into public.configuracion (clave, valor, descripcion)
values ('datos_transferencia', '{"banco": "", "clabe": "", "titular": ""}'::jsonb,
        'Cuenta para pagos por transferencia SPEI.')
on conflict (clave) do nothing;

-- ---------------------------------------------------------------------
-- Privilegios y RLS
-- ---------------------------------------------------------------------
revoke all on public.metodos_pago from anon, authenticated;
revoke execute on all functions in schema privado from public, anon, authenticated;
revoke execute on function public.total_pagado(uuid), public.cambiar_metodo_pago(uuid, text),
  public.informar_pago(uuid, text, numeric), public.registrar_pago(uuid, text, numeric, text),
  public.confirmar_pago(uuid), public.rechazar_pago(uuid, text), public.reporte_pagos(date, date)
  from public, anon;

grant execute on function public.total_pagado(uuid), public.cambiar_metodo_pago(uuid, text),
  public.informar_pago(uuid, text, numeric), public.registrar_pago(uuid, text, numeric, text),
  public.confirmar_pago(uuid), public.rechazar_pago(uuid, text), public.reporte_pagos(date, date)
  to authenticated;

alter table public.metodos_pago enable row level security;
grant select on public.metodos_pago to authenticated;
grant update (nombre, descripcion, activo, orden) on public.metodos_pago to authenticated;
create policy metodos_pago_leer on public.metodos_pago for select to authenticated
  using (public.usuario_activo());
create policy metodos_pago_editar on public.metodos_pago for update to authenticated
  using (public.es_admin()) with check (public.es_admin());

-- El cliente elige el método al crear o editar su borrador.
grant insert (metodo_pago) on public.pedidos to authenticated;
grant update (metodo_pago) on public.pedidos to authenticated;

-- Pagos: lo ve quien puede ver el pedido (cliente, empleados, administración).
drop policy if exists pagos_leer on public.pagos;
create policy pagos_leer on public.pagos for select to authenticated
  using (public.puede_ver_pedido(pedido_id));

do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'pagos') then
    alter publication supabase_realtime add table public.pagos;
  end if;
end $$;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000007_recordatorios_agenda_satisfaccion.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 7: recordatorios automáticos, agenda de entregas y
-- satisfacción de clientes.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Recordatorios automáticos. Se ejecuta cada hora con pg_cron (o a mano).
-- Cada recordatorio tiene una clave única: nunca se envía dos veces.
-- Devuelve cuántas notificaciones nuevas se crearon (cada una genera push).
-- ---------------------------------------------------------------------
create or replace function public.enviar_recordatorios()
returns integer language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_antes bigint;
  v_r record;
begin
  select count(*) into v_antes from public.notificaciones;

  -- 1) Cotizaciones sin responder después de 48 horas → cliente.
  for v_r in
    select c.id, c.pedido_id, c.precio_estimado, pe.cliente_id, pe.numero_pedido
    from public.cotizaciones c
    join public.pedidos pe on pe.id = c.pedido_id
    where c.estado = 'enviada' and pe.estado = 'cotizado'
      and c.fecha_creacion < now() - interval '48 hours'
  loop
    perform privado.notificar(v_r.cliente_id, v_r.pedido_id, v_r.id, 'Tienes una cotización por responder',
      'La cotización del pedido #' || v_r.numero_pedido || ' ($' || to_char(v_r.precio_estimado, 'FM999,999,990.00') ||
      ') sigue esperando tu respuesta.', 'recordatorio', 'recordatorio:cotizacion:' || v_r.id);
  end loop;

  -- 2) Pedidos listos desde hace más de 24 horas → cliente.
  for v_r in
    select pe.id, pe.cliente_id, pe.numero_pedido, max(h.fecha_cambio) as desde
    from public.pedidos pe
    join public.historial_pedidos h on h.pedido_id = pe.id and h.estado_nuevo = 'listo'
    where pe.estado = 'listo'
    group by pe.id, pe.cliente_id, pe.numero_pedido
    having max(h.fecha_cambio) < now() - interval '24 hours'
  loop
    perform privado.notificar(v_r.cliente_id, v_r.id, null, 'Tu pedido te espera',
      'El pedido #' || v_r.numero_pedido || ' está listo para entregarse.', 'recordatorio',
      'recordatorio:listo:' || v_r.id || ':' || to_char(v_r.desde, 'YYYYMMDDHH24MI'));
  end loop;

  -- 3) Transferencias sin verificar después de 24 horas → administración y empleado asignado.
  for v_r in
    select pg.id, pg.pedido_id, pg.monto, pe.numero_pedido, pe.empleado_asignado_id
    from public.pagos pg
    join public.pedidos pe on pe.id = pg.pedido_id
    where pg.estado = 'pendiente' and pg.fecha_creacion < now() - interval '24 hours'
  loop
    perform privado.notificar_personal(v_r.pedido_id, null, 'Transferencia sin verificar',
      'Pedido #' || v_r.numero_pedido || ': $' || to_char(v_r.monto, 'FM999,999,990.00') || ' espera verificación desde hace más de un día.',
      'recordatorio', 'recordatorio:pago:' || v_r.id, true);
    perform privado.notificar(v_r.empleado_asignado_id, v_r.pedido_id, null, 'Transferencia sin verificar',
      'Pedido #' || v_r.numero_pedido || ': $' || to_char(v_r.monto, 'FM999,999,990.00') || ' espera verificación desde hace más de un día.',
      'recordatorio', 'recordatorio:pago:' || v_r.id);
  end loop;

  -- 4) Entregas programadas para mañana → empleado asignado.
  for v_r in
    select pe.id, pe.numero_pedido, pe.empleado_asignado_id, pe.fecha_entrega_confirmada
    from public.pedidos pe
    where pe.estado in ('confirmado', 'en_produccion', 'listo')
      and pe.fecha_entrega_confirmada = current_date + 1
      and pe.empleado_asignado_id is not null
  loop
    perform privado.notificar(v_r.empleado_asignado_id, v_r.id, null, 'Entrega mañana',
      'El pedido #' || v_r.numero_pedido || ' se entrega mañana.', 'recordatorio',
      'recordatorio:entrega:' || v_r.id || ':' || v_r.fecha_entrega_confirmada);
  end loop;

  return (select count(*) from public.notificaciones) - v_antes;
end $$;

revoke execute on function public.enviar_recordatorios() from public, anon, authenticated;
grant execute on function public.enviar_recordatorios() to service_role;

-- Programación horaria (pg_cron está disponible en Supabase; en PostgreSQL
-- local sin la extensión simplemente se omite).
do $$
begin
  create extension if not exists pg_cron;
  perform cron.unschedule(jobid) from cron.job where jobname = 'lavaya-recordatorios';
  perform cron.schedule('lavaya-recordatorios', '7 * * * *', 'select public.enviar_recordatorios()');
exception when others then
  raise notice 'pg_cron no disponible; ejecuta public.enviar_recordatorios() con otro programador: %', sqlerrm;
end $$;

-- ---------------------------------------------------------------------
-- Agenda de entregas (personal): pedidos con fecha confirmada por día,
-- horas de trabajo estimadas y capacidad configurada.
-- ---------------------------------------------------------------------
create or replace function public.agenda_entregas(p_desde date, p_dias integer default 14)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_cap numeric := privado.config_num('horas_produccion_por_dia');
begin
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'Solo el personal puede ver la agenda.';
  end if;
  if p_dias is null or p_dias < 1 or p_dias > 62 then
    raise exception 'El periodo de la agenda debe ser de 1 a 62 días.';
  end if;

  return jsonb_build_object(
    'capacidad_diaria', v_cap,
    'dias', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'fecha', d.dia,
               'horas', coalesce(x.horas, 0),
               'horas_sin_dato', coalesce(x.sin_dato, 0),
               'pedidos', coalesce(x.pedidos, '[]'::jsonb)) order by d.dia), '[]'::jsonb)
      from generate_series(p_desde, p_desde + (p_dias - 1), interval '1 day') as d(dia)
      left join lateral (
        select sum(h.horas) as horas,
               sum(h.sin_dato) as sin_dato,
               jsonb_agg(jsonb_build_object(
                 'id', pe.id, 'numero', pe.numero_pedido, 'estado', pe.estado, 'prioridad', pe.prioridad,
                 'cliente', trim(cl.nombre || ' ' || cl.apellidos),
                 'empleado', trim(coalesce(em.nombre, '') || ' ' || coalesce(em.apellidos, '')),
                 'empleado_id', pe.empleado_asignado_id,
                 'horas', h.horas)
                 order by case pe.prioridad when 'urgente' then 0 when 'alta' then 1 when 'media' then 2 else 3 end,
                          pe.numero_pedido) as pedidos
        from public.pedidos pe
        join public.perfiles cl on cl.id = pe.cliente_id
        left join public.perfiles em on em.id = pe.empleado_asignado_id
        cross join lateral (
          select coalesce(sum(s.horas_base + s.horas_por_unidad * dp.cantidad), 0) as horas,
                 count(*) filter (where s.horas_base is null or s.horas_por_unidad is null) as sin_dato
          from public.detalles_pedido dp join public.servicios s on s.id = dp.servicio_id
          where dp.pedido_id = pe.id
        ) h
        where pe.fecha_entrega_confirmada = d.dia::date
          and pe.estado in ('confirmado', 'en_produccion', 'listo', 'entregado')
      ) x on true
    ));
end $$;

-- ---------------------------------------------------------------------
-- Satisfacción de clientes (administración)
-- ---------------------------------------------------------------------
create or replace function public.resumen_satisfaccion(p_desde date, p_hasta date)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración puede ver la satisfacción.';
  end if;
  return (
    with c as (
      select ca.*, pe.numero_pedido, trim(pf.nombre || ' ' || pf.apellidos) as cliente
      from public.calificaciones ca
      join public.pedidos pe on pe.id = ca.pedido_id
      join public.perfiles pf on pf.id = ca.cliente_id
      where ca.fecha::date between p_desde and p_hasta
    )
    select jsonb_build_object(
      'total', (select count(*) from c),
      'promedio', (select round(avg(estrellas), 2) from c),
      'distribucion', (select jsonb_object_agg(e, (select count(*) from c where estrellas = e))
                       from generate_series(1, 5) e),
      'entregados_sin_calificar', (
        select count(*) from public.pedidos pe
        where pe.estado = 'entregado'
          and pe.fecha_actualizacion::date between p_desde and p_hasta
          and not exists (select 1 from public.calificaciones x where x.pedido_id = pe.id)),
      'comentarios', coalesce((
        select jsonb_agg(jsonb_build_object('numero', numero_pedido, 'cliente', cliente, 'estrellas', estrellas,
                                            'comentario', comentario, 'fecha', fecha) order by fecha desc)
        from (select * from c where comentario is not null order by fecha desc limit 15) t), '[]'::jsonb))
  );
end $$;

revoke execute on function public.agenda_entregas(date, integer), public.resumen_satisfaccion(date, date) from public, anon;
grant execute on function public.agenda_entregas(date, integer), public.resumen_satisfaccion(date, date) to authenticated;
revoke execute on all functions in schema privado from public, anon, authenticated;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000008_repartidor_ruta_ubicacion.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 8: recolección y entrega a domicilio.
--
--  * Nuevo tipo de usuario "repartidor" (nivel propio, no es personal de
--    sucursal): solo ve los pedidos que tiene asignados.
--  * Estados de ruta: en_recoleccion ("Recolección en curso") y en_camino.
--  * Pedido: fecha y hora de recolección (un solo dato timestamptz), notas
--    para el repartidor, precio estimado copiado al enviar, coordenadas de
--    entrega copiadas de la dirección, repartidor asignado (opcional).
--  * Direcciones: colonia y ubicación en mapa (latitud/longitud).
--  * Ubicación del repartidor con fecha y hora. El cliente solo la ve
--    mientras SU pedido está en ruta. Se borra a los 7 días.
--  * Disponibilidad del repartidor (estado operativo).
-- Todo se valida en PostgreSQL; la app solo muestra u oculta botones.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Nivel "repartidor"
-- ---------------------------------------------------------------------
alter table public.roles drop constraint if exists roles_nivel_check;
alter table public.roles add constraint roles_nivel_check
  check (nivel in ('administrador', 'empleado', 'repartidor', 'cliente'));

alter table public.roles disable trigger roles_proteger;
update public.roles set nivel = 'repartidor', es_sistema = true, activo = true,
  descripcion = 'Recoge y entrega pedidos a domicilio. Solo ve los servicios que tiene asignados.'
where lower(nombre) = 'repartidor';
insert into public.roles (nombre, descripcion, nivel, es_sistema)
select 'Repartidor', 'Recoge y entrega pedidos a domicilio. Solo ve los servicios que tiene asignados.', 'repartidor', true
where not exists (select 1 from public.roles where lower(nombre) = 'repartidor');
alter table public.roles enable trigger roles_proteger;

-- Estado operativo del repartidor (lo cambia él mismo o administración).
alter table public.perfiles add column if not exists disponibilidad text not null default 'disponible'
  check (disponibilidad in ('disponible', 'no_disponible'));

create or replace function public.es_repartidor()
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$ select coalesce(public.nivel_actual() = 'repartidor', false) $$;

-- ---------------------------------------------------------------------
-- 2. Columnas nuevas
-- ---------------------------------------------------------------------
alter table public.direcciones
  add column if not exists colonia  text,
  add column if not exists latitud  numeric(9, 6),
  add column if not exists longitud numeric(9, 6);
alter table public.direcciones
  add constraint direcciones_colonia_largo check (colonia is null or char_length(colonia) <= 100),
  add constraint direcciones_coordenadas check (
    (latitud is null and longitud is null)
    or (latitud is not null and longitud is not null
        and latitud between -90 and 90 and longitud between -180 and 180));

alter table public.pedidos
  add column if not exists repartidor_id     uuid references public.perfiles (id),
  add column if not exists fecha_recoleccion timestamptz,
  add column if not exists notas_repartidor  text,
  add column if not exists precio_estimado   numeric(12, 2) check (precio_estimado is null or precio_estimado >= 0),
  add column if not exists latitud_entrega   numeric(9, 6),
  add column if not exists longitud_entrega  numeric(9, 6);
alter table public.pedidos
  add constraint pedidos_notas_repartidor_largo check (notas_repartidor is null or char_length(notas_repartidor) <= 500);
create index if not exists pedidos_repartidor_idx on public.pedidos (repartidor_id) where repartidor_id is not null;
create index if not exists pedidos_recoleccion_idx on public.pedidos (fecha_recoleccion) where fecha_recoleccion is not null;

alter table public.pedidos drop constraint if exists pedidos_estado_check;
alter table public.pedidos add constraint pedidos_estado_check check (estado in (
  'borrador', 'recibido', 'en_revision', 'cotizado', 'confirmado', 'en_recoleccion',
  'en_produccion', 'listo', 'en_camino', 'entregado', 'cancelado'));

-- ---------------------------------------------------------------------
-- 3. Reglas de estado
-- ---------------------------------------------------------------------
-- Ruta a domicilio:
--   recibido   → en_recoleccion → en_revision → cotizado → confirmado → en_produccion
--   confirmado → en_recoleccion → en_produccion   (si ya se cotizó antes de recoger)
--   listo      → en_camino      → entregado
-- En sucursal siguen valiendo confirmado → en_produccion y listo → entregado.
create or replace function public.transicion_valida(p_anterior text, p_nuevo text)
returns boolean language sql immutable
set search_path = public, pg_temp
as $$
  select (p_anterior, p_nuevo) in (
      ('borrador', 'recibido'),
      ('recibido', 'en_revision'),
      ('recibido', 'en_recoleccion'),
      ('en_recoleccion', 'en_revision'),
      ('en_recoleccion', 'en_produccion'),
      ('en_revision', 'cotizado'),
      ('cotizado', 'confirmado'),
      ('cotizado', 'en_revision'),
      ('confirmado', 'en_recoleccion'),
      ('confirmado', 'en_produccion'),
      ('en_produccion', 'listo'),
      ('listo', 'en_camino'),
      ('en_camino', 'entregado'),
      ('listo', 'entregado'))
    or (p_nuevo = 'cancelado'
        and p_anterior in ('borrador', 'recibido', 'en_revision', 'cotizado', 'confirmado',
                           'en_recoleccion', 'en_produccion', 'listo', 'en_camino'))
$$;

create or replace function public.etiqueta_estado(p_estado text)
returns text language sql immutable
set search_path = public, pg_temp
as $$
  select case p_estado
    when 'borrador' then 'Borrador'
    when 'recibido' then 'Pedido recibido'
    when 'en_revision' then 'En revisión'
    when 'cotizado' then 'Cotización enviada'
    when 'confirmado' then 'Cotización aceptada'
    when 'en_recoleccion' then 'Recolección en curso'
    when 'en_produccion' then 'En producción'
    when 'listo' then 'Listo para entregar'
    when 'en_camino' then 'En camino'
    when 'entregado' then 'Entregado'
    when 'cancelado' then 'Cancelado'
    else p_estado end
$$;

-- ---------------------------------------------------------------------
-- 4. Permisos sobre pedidos: el repartidor ve SOLO los asignados
-- ---------------------------------------------------------------------
create or replace function public.puede_ver_pedido(p_pedido uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.pedidos pe
    where pe.id = p_pedido
      and public.usuario_activo()
      and (pe.cliente_id = auth.uid()
           or (public.es_staff() and pe.estado <> 'borrador')
           or (public.es_repartidor() and pe.repartidor_id = auth.uid() and pe.estado <> 'borrador'))
  )
$$;

-- El repartidor asignado puede ver su servicio, pero no operar el pedido
-- (cotizar, fechas, archivos): eso sigue siendo del personal.
create or replace function public.es_repartidor_de(p_pedido uuid)
returns boolean language sql stable security definer
set search_path = public, pg_temp
as $$
  select public.es_repartidor() and exists (
    select 1 from public.pedidos pe where pe.id = p_pedido and pe.repartidor_id = auth.uid())
$$;

drop policy if exists pedidos_leer on public.pedidos;
create policy pedidos_leer on public.pedidos for select to authenticated
  using (public.usuario_activo() and (
    cliente_id = auth.uid()
    or (public.es_staff() and estado <> 'borrador')
    or (public.es_repartidor() and repartidor_id = auth.uid() and estado <> 'borrador')));

-- Columnas que el cliente puede escribir en su borrador.
grant insert (fecha_recoleccion, notas_repartidor) on public.pedidos to authenticated;
grant update (fecha_recoleccion, notas_repartidor) on public.pedidos to authenticated;

grant insert (colonia, latitud, longitud) on public.direcciones to authenticated;
grant update (colonia, latitud, longitud) on public.direcciones to authenticated;

-- ---------------------------------------------------------------------
-- 5. Al enviar el pedido: recolección válida, precio estimado y
--    coordenadas de entrega copiadas (no cambian si luego se edita la
--    dirección).
-- ---------------------------------------------------------------------
create or replace function privado.preparar_envio()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_dir public.direcciones;
  v_sin_precio integer;
  v_estimado numeric;
begin
  if old.estado = 'borrador' and new.estado = 'recibido' then
    if new.requiere_entrega then
      if new.fecha_recoleccion is null then
        raise exception 'Elige la fecha y hora de recolección.';
      end if;
      if new.fecha_recoleccion < now() + interval '30 minutes' then
        raise exception 'La recolección debe programarse al menos 30 minutos después de ahora.';
      end if;
      if new.fecha_recoleccion > now() + interval '60 days' then
        raise exception 'La recolección no puede programarse a más de 60 días.';
      end if;
      if new.fecha_entrega_deseada is not null
         and new.fecha_entrega_deseada < (new.fecha_recoleccion at time zone 'America/Mexico_City')::date then
        raise exception 'La entrega deseada no puede ser antes de la recolección.';
      end if;
      select * into v_dir from public.direcciones where id = new.direccion_id;
      if found then
        new.latitud_entrega := v_dir.latitud;
        new.longitud_entrega := v_dir.longitud;
        new.direccion_entrega := concat_ws(', ', v_dir.direccion, nullif(btrim(v_dir.colonia), ''),
                                           v_dir.ciudad, v_dir.estado || ' ' || v_dir.codigo_postal);
      end if;
    else
      new.fecha_recoleccion := null;
      new.notas_repartidor := null;
    end if;

    select count(*) filter (where s.precio_referencia is null),
           round(sum(d.cantidad * coalesce(s.precio_referencia, 0)), 2)
      into v_sin_precio, v_estimado
    from public.detalles_pedido d join public.servicios s on s.id = d.servicio_id
    where d.pedido_id = new.id;
    -- Si algún servicio se cotiza a la medida no hay estimado completo.
    new.precio_estimado := case when v_sin_precio = 0 then v_estimado end;
  end if;

  if new.precio_estimado is distinct from old.precio_estimado and old.estado <> 'borrador' then
    raise exception 'El precio estimado se fija al enviar el pedido y no cambia después.';
  end if;
  return new;
end $$;

drop trigger if exists pedidos_preparar_envio on public.pedidos;
create trigger pedidos_preparar_envio before update on public.pedidos
  for each row execute function privado.preparar_envio();

-- ---------------------------------------------------------------------
-- 6. Cambio de estado (personal y repartidor)
-- ---------------------------------------------------------------------
create or replace function public.cambiar_estado_pedido(p_pedido uuid, p_nuevo text, p_comentario text default null)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_es_rep boolean := public.es_repartidor();
  v_ruta boolean;
  v_aceptada boolean;
begin
  perform privado.exigir_activo();
  if not (public.es_staff() or v_es_rep) then
    raise exception using errcode = '42501', message = 'No tienes permiso para cambiar el estado de pedidos.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_ruta := (v_ped.estado, p_nuevo) in (
    ('recibido', 'en_recoleccion'), ('confirmado', 'en_recoleccion'),
    ('en_recoleccion', 'en_revision'), ('en_recoleccion', 'en_produccion'),
    ('listo', 'en_camino'), ('en_camino', 'entregado'));

  if not v_ruta and (v_ped.estado, p_nuevo) not in (
      ('recibido', 'en_revision'), ('confirmado', 'en_produccion'),
      ('en_produccion', 'listo'), ('listo', 'entregado')) then
    raise exception 'No se puede pasar de "%" a "%" con esta acción.',
      public.etiqueta_estado(v_ped.estado), public.etiqueta_estado(p_nuevo);
  end if;

  if v_es_rep then
    if v_ped.repartidor_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Este servicio está asignado a otro repartidor.';
    end if;
    if not v_ruta then
      raise exception using errcode = '42501', message = 'Como repartidor solo actualizas la recolección y la entrega.';
    end if;
  elsif not public.es_admin() then
    if v_ped.empleado_asignado_id is null and p_nuevo in ('en_revision', 'en_recoleccion') then
      v_ped.empleado_asignado_id := auth.uid(); -- el empleado toma el pedido
    elsif v_ped.empleado_asignado_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Este pedido está asignado a otra persona.';
    end if;
  end if;

  if v_ruta then
    if not v_ped.requiere_entrega then
      raise exception 'Este pedido no es a domicilio: se recibe y entrega en sucursal.';
    end if;
    if p_nuevo in ('en_recoleccion', 'en_camino') and v_ped.repartidor_id is null then
      raise exception 'Asigna un repartidor antes de iniciar la ruta.';
    end if;
  end if;
  -- Ya en un pedido directo a sucursal no se usa "listo → entregado" si
  -- es a domicilio y tiene repartidor: debe pasar por "en camino".
  if (v_ped.estado, p_nuevo) = ('listo', 'entregado') and v_ped.requiere_entrega and v_ped.repartidor_id is not null then
    raise exception 'Este pedido es a domicilio: márcalo "En camino" y el repartidor confirma la entrega.';
  end if;

  if v_ped.estado = 'en_recoleccion' then
    v_aceptada := exists (select 1 from public.cotizaciones where pedido_id = p_pedido and estado = 'aceptada');
    if p_nuevo = 'en_produccion' and not v_aceptada then
      raise exception 'El pedido aún no tiene cotización aceptada: al llegar a sucursal pasa a revisión.';
    end if;
    if p_nuevo = 'en_revision' and v_aceptada then
      raise exception 'El pedido ya tiene cotización aceptada: al llegar a sucursal pasa a producción.';
    end if;
  end if;

  perform set_config('app.comentario', coalesce(p_comentario, ''), true);
  update public.pedidos
  set estado = p_nuevo, empleado_asignado_id = v_ped.empleado_asignado_id
  where id = p_pedido
  returning * into v_ped;
  perform set_config('app.comentario', '', true);
  return v_ped;
end $$;

-- Un empleado toma un pedido sin responsable (p. ej. cuando el repartidor
-- lo dejó en sucursal y quedó en revisión).
create or replace function public.tomar_pedido(p_pedido uuid)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'Solo el personal de sucursal toma pedidos.';
  end if;
  update public.pedidos set empleado_asignado_id = auth.uid()
  where id = p_pedido and empleado_asignado_id is null
    and estado not in ('borrador', 'entregado', 'cancelado')
  returning * into v_ped;
  if not found then
    raise exception 'El pedido ya tiene responsable o está cerrado.';
  end if;
  return v_ped;
end $$;

-- ---------------------------------------------------------------------
-- 7. Repartidores: asignación, disponibilidad, resumen
-- ---------------------------------------------------------------------
create or replace function public.asignar_repartidor(p_pedido uuid, p_repartidor uuid)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'Solo el personal asigna repartidores.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.estado in ('borrador', 'entregado', 'cancelado') then
    raise exception 'El pedido no existe o ya está cerrado.';
  end if;
  if not v_ped.requiere_entrega then
    raise exception 'Este pedido no es a domicilio.';
  end if;
  if v_ped.estado in ('en_recoleccion', 'en_camino') and not public.es_admin() then
    raise exception using errcode = '42501', message = 'El pedido está en ruta: solo administración puede cambiar de repartidor.';
  end if;
  if p_repartidor is null and v_ped.estado in ('en_recoleccion', 'en_camino') then
    raise exception 'Un pedido en ruta necesita repartidor.';
  end if;
  if p_repartidor is not null and not exists (
    select 1 from public.perfiles p join public.roles r on r.id = p.rol_id
    where p.id = p_repartidor and p.estado = 'activo' and r.activo and r.nivel = 'repartidor') then
    raise exception 'La persona elegida no es un repartidor activo.';
  end if;
  if p_repartidor is not null and exists (
    select 1 from public.perfiles where id = p_repartidor and disponibilidad = 'no_disponible') then
    raise exception 'El repartidor está marcado como no disponible.';
  end if;
  update public.pedidos set repartidor_id = p_repartidor where id = p_pedido returning * into v_ped;
  return v_ped;
end $$;

create or replace function public.cambiar_disponibilidad(p_disponibilidad text, p_usuario uuid default null)
returns text language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_usuario uuid := coalesce(p_usuario, auth.uid());
begin
  perform privado.exigir_activo();
  if p_disponibilidad not in ('disponible', 'no_disponible') then
    raise exception 'Disponibilidad no válida.';
  end if;
  if v_usuario = auth.uid() then
    if not public.es_repartidor() then
      raise exception using errcode = '42501', message = 'Solo los repartidores tienen disponibilidad.';
    end if;
  elsif not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración cambia la disponibilidad de otro usuario.';
  elsif not exists (select 1 from public.perfiles p join public.roles r on r.id = p.rol_id
                    where p.id = v_usuario and r.nivel = 'repartidor') then
    raise exception 'La persona elegida no es repartidor.';
  end if;
  update public.perfiles set disponibilidad = p_disponibilidad where id = v_usuario;
  return p_disponibilidad;
end $$;

-- Lista para administración: nombre, teléfono y estado operativo.
create or replace function public.repartidores_resumen()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'Solo el personal consulta repartidores.';
  end if;
  return coalesce((
    select jsonb_agg(x order by x->>'nombre')
    from (
      select jsonb_build_object(
        'id', p.id,
        'nombre', btrim(p.nombre || ' ' || p.apellidos),
        'correo', p.correo,
        'telefono', p.telefono,
        'cuenta_activa', p.estado = 'activo',
        'disponibilidad', p.disponibilidad,
        'servicios_activos', (select count(*) from public.pedidos pe
          where pe.repartidor_id = p.id and pe.estado not in ('entregado', 'cancelado')),
        'en_ruta', (select count(*) from public.pedidos pe
          where pe.repartidor_id = p.id and pe.estado in ('en_recoleccion', 'en_camino')),
        'entregados_30d', (select count(*) from public.historial_pedidos h
          join public.pedidos pe on pe.id = h.pedido_id
          where pe.repartidor_id = p.id and h.estado_nuevo = 'entregado' and h.fecha_cambio >= now() - interval '30 days'),
        'ultima_ubicacion', (select max(u.fecha) from public.ubicaciones_repartidor u where u.repartidor_id = p.id),
        'estado_operativo', case
          when p.estado <> 'activo' then 'inactivo'
          when p.disponibilidad = 'no_disponible' then 'no_disponible'
          when exists (select 1 from public.pedidos pe where pe.repartidor_id = p.id
                       and pe.estado in ('en_recoleccion', 'en_camino')) then 'en_ruta'
          else 'disponible' end) as x
      from public.perfiles p join public.roles r on r.id = p.rol_id
      where r.nivel = 'repartidor'
    ) q), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- 8. Ubicación del repartidor
-- ---------------------------------------------------------------------
create table if not exists public.ubicaciones_repartidor (
  id             bigint generated always as identity primary key,
  repartidor_id  uuid not null references public.perfiles (id) on delete cascade,
  pedido_id      uuid not null references public.pedidos (id) on delete cascade,
  latitud        numeric(9, 6) not null check (latitud between -90 and 90),
  longitud       numeric(9, 6) not null check (longitud between -180 and 180),
  precision_m    numeric(8, 1) check (precision_m is null or precision_m >= 0),
  fecha          timestamptz not null default now()
);
create index if not exists ubicaciones_pedido_idx on public.ubicaciones_repartidor (pedido_id, fecha desc);
create index if not exists ubicaciones_fecha_idx on public.ubicaciones_repartidor (fecha);

alter table public.ubicaciones_repartidor enable row level security;
revoke all on public.ubicaciones_repartidor from anon, authenticated;
grant select on public.ubicaciones_repartidor to authenticated;

-- El cliente ve la ubicación solo mientras su pedido está en ruta.
create policy ubicaciones_leer on public.ubicaciones_repartidor for select to authenticated
  using (public.usuario_activo() and (
    repartidor_id = auth.uid()
    or public.es_staff()
    or exists (select 1 from public.pedidos pe
               where pe.id = pedido_id and pe.cliente_id = auth.uid()
                 and pe.repartidor_id = ubicaciones_repartidor.repartidor_id
                 and pe.estado in ('en_recoleccion', 'en_camino'))));

-- Solo el repartidor asignado, solo con el pedido en ruta. Si llega otra
-- posición en menos de 5 segundos se ignora (devuelve null).
create or replace function public.registrar_ubicacion(
  p_pedido uuid, p_latitud numeric, p_longitud numeric, p_precision numeric default null)
returns bigint language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_id bigint;
begin
  perform privado.exigir_activo();
  if not public.es_repartidor() then
    raise exception using errcode = '42501', message = 'Solo los repartidores comparten ubicación.';
  end if;
  if not exists (select 1 from public.pedidos where id = p_pedido and repartidor_id = auth.uid()
                 and estado in ('en_recoleccion', 'en_camino')) then
    raise exception 'Solo se comparte la ubicación mientras el pedido está en ruta.';
  end if;
  if p_latitud is null or p_longitud is null
     or p_latitud not between -90 and 90 or p_longitud not between -180 and 180 then
    raise exception 'Coordenadas no válidas.';
  end if;
  if exists (select 1 from public.ubicaciones_repartidor
             where pedido_id = p_pedido and repartidor_id = auth.uid() and fecha > now() - interval '5 seconds') then
    return null;
  end if;
  insert into public.ubicaciones_repartidor (repartidor_id, pedido_id, latitud, longitud, precision_m)
  values (auth.uid(), p_pedido, round(p_latitud, 6), round(p_longitud, 6),
          case when p_precision is null or p_precision < 0 then null else least(round(p_precision, 1), 9999999) end)
  returning id into v_id;
  return v_id;
end $$;

-- Retención: las posiciones se borran a los 7 días.
create or replace function public.purgar_ubicaciones()
returns integer language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  n integer;
begin
  delete from public.ubicaciones_repartidor where fecha < now() - interval '7 days';
  get diagnostics n = row_count;
  return n;
end $$;
revoke execute on function public.purgar_ubicaciones() from public, anon, authenticated;
grant execute on function public.purgar_ubicaciones() to service_role;

do $$
begin
  create extension if not exists pg_cron;
  perform cron.unschedule(jobid) from cron.job where jobname = 'lavaya-purgar-ubicaciones';
  perform cron.schedule('lavaya-purgar-ubicaciones', '17 3 * * *', 'select public.purgar_ubicaciones()');
exception when others then
  raise notice 'pg_cron no disponible; ejecuta public.purgar_ubicaciones() a diario con otro programador: %', sqlerrm;
end $$;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and tablename = 'ubicaciones_repartidor') then
    alter publication supabase_realtime add table public.ubicaciones_repartidor;
  end if;
end $$;

-- Seguimiento para quien puede ver el pedido. El teléfono y la posición
-- del repartidor solo se entregan mientras el pedido está en ruta.
create or replace function public.seguimiento_pedido(p_pedido uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_rep public.perfiles;
  v_ubi public.ubicaciones_repartidor;
  v_activo boolean;
begin
  if not public.puede_ver_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido;
  v_activo := v_ped.estado in ('en_recoleccion', 'en_camino');
  select * into v_rep from public.perfiles where id = v_ped.repartidor_id;
  if v_activo or public.es_staff() then
    select * into v_ubi from public.ubicaciones_repartidor
    where pedido_id = p_pedido and repartidor_id = v_ped.repartidor_id
    order by fecha desc limit 1;
  end if;
  return jsonb_build_object(
    'pedido_id', v_ped.id,
    'estado', v_ped.estado,
    'en_ruta', v_activo,
    'destino', case when v_ped.latitud_entrega is not null then
      jsonb_build_object('latitud', v_ped.latitud_entrega, 'longitud', v_ped.longitud_entrega) end,
    'repartidor', case when v_rep.id is not null then jsonb_build_object(
      'nombre', btrim(v_rep.nombre || ' ' || left(v_rep.apellidos, 1)),
      'telefono', case when v_activo or public.es_staff() then v_rep.telefono end) end,
    'ubicacion', case when v_ubi.id is not null then jsonb_build_object(
      'latitud', v_ubi.latitud, 'longitud', v_ubi.longitud,
      'precision_m', v_ubi.precision_m, 'fecha', v_ubi.fecha) end);
end $$;

-- ---------------------------------------------------------------------
-- 9. Servicios del repartidor: solo los datos necesarios del cliente
-- ---------------------------------------------------------------------
create or replace function public.mis_servicios(p_incluir_terminados boolean default false)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.es_repartidor() then
    raise exception using errcode = '42501', message = 'Esta sección es solo para repartidores.';
  end if;
  return coalesce((
    select jsonb_agg(x order by (x->>'orden')::timestamptz nulls last)
    from (
      select jsonb_build_object(
        'id', pe.id,
        'numero_pedido', pe.numero_pedido,
        'estado', pe.estado,
        'fase', case when pe.estado in ('recibido', 'confirmado', 'en_recoleccion') then 'recoleccion'
                     when pe.estado in ('listo', 'en_camino') then 'entrega'
                     when pe.estado in ('entregado', 'cancelado') then 'terminado'
                     else 'en_sucursal' end,
        'fecha_recoleccion', pe.fecha_recoleccion,
        'fecha_entrega', pe.fecha_entrega_confirmada,
        'orden', case when pe.estado in ('listo', 'en_camino') then coalesce(pe.fecha_entrega_confirmada::timestamptz, pe.fecha_actualizacion)
                      else coalesce(pe.fecha_recoleccion, pe.fecha_envio) end,
        'direccion', pe.direccion_entrega,
        'referencias', d.referencias,
        'latitud', pe.latitud_entrega,
        'longitud', pe.longitud_entrega,
        'notas_repartidor', pe.notas_repartidor,
        'cliente_nombre', btrim(c.nombre || ' ' || c.apellidos),
        'cliente_telefono', case when pe.estado not in ('entregado', 'cancelado') then c.telefono end,
        'metodo_pago', pe.metodo_pago,
        'total', pe.total,
        'precio_estimado', pe.precio_estimado,
        'saldo', case when pe.total > 0 then privado.saldo_pedido(pe.id, false) end,
        'servicios', (select coalesce(jsonb_agg(jsonb_build_object(
                         'nombre', s.nombre, 'cantidad', dp.cantidad, 'unidad', s.unidad) order by s.nombre), '[]'::jsonb)
                      from public.detalles_pedido dp join public.servicios s on s.id = dp.servicio_id
                      where dp.pedido_id = pe.id)) as x
      from public.pedidos pe
      join public.perfiles c on c.id = pe.cliente_id
      left join public.direcciones d on d.id = pe.direccion_id
      where pe.repartidor_id = auth.uid()
        and pe.estado <> 'borrador'
        and (pe.estado not in ('entregado', 'cancelado')
             or (p_incluir_terminados and pe.fecha_actualizacion >= now() - interval '30 days'))
    ) q), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- 10. Reprogramar recolección (personal responsable o administración)
-- ---------------------------------------------------------------------
create or replace function public.reprogramar_recoleccion(p_pedido uuid, p_fecha timestamptz)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not (public.es_admin() or public.puede_operar_pedido(p_pedido)) then
    raise exception using errcode = '42501', message = 'No tienes permiso para reprogramar este pedido.';
  end if;
  if p_fecha is null or p_fecha < now() then
    raise exception 'La nueva fecha de recolección debe ser futura.';
  end if;
  update public.pedidos set fecha_recoleccion = p_fecha
  where id = p_pedido and requiere_entrega and estado in ('recibido', 'en_revision', 'cotizado', 'confirmado')
  returning * into v_ped;
  if not found then
    raise exception 'La recolección ya no se puede reprogramar en el estado actual.';
  end if;
  return v_ped;
end $$;

-- ---------------------------------------------------------------------
-- 11. Avisos de la ruta (complementa a privado.pedido_actualizado)
-- ---------------------------------------------------------------------
create or replace function privado.pedido_ruta_actualizado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_num text := '#' || new.numero_pedido;
  v_t bigint := extract(epoch from clock_timestamp())::bigint;
begin
  if new.estado is distinct from old.estado then
    if new.estado = 'en_recoleccion' then
      perform privado.notificar(new.cliente_id, new.id, null, 'Vamos por tu ropa',
        'El repartidor va en camino a recoger tu pedido ' || v_num || '. Puedes seguirlo en el mapa.',
        'pedido_ruta', 'ruta:' || new.id || ':recoleccion:' || v_t);
    elsif new.estado = 'en_camino' then
      perform privado.notificar(new.cliente_id, new.id, null, 'Tu pedido va en camino',
        'El repartidor salió a entregar tu pedido ' || v_num || '. Puedes seguirlo en el mapa.',
        'pedido_ruta', 'ruta:' || new.id || ':camino:' || v_t);
    elsif old.estado = 'en_recoleccion' then
      perform privado.notificar_personal(new.id, null, 'Ropa recibida en sucursal',
        'El repartidor entregó en sucursal el pedido ' || v_num || '.', 'pedido_revision',
        'ruta:' || new.id || ':sucursal:' || v_t);
    elsif new.estado = 'listo' and new.requiere_entrega then
      perform privado.notificar(new.repartidor_id, new.id, null, 'Pedido listo para entregar',
        'El pedido ' || v_num || ' está listo para salir a entrega.', 'pedido_ruta',
        'ruta:' || new.id || ':listo:' || v_t);
    elsif new.estado = 'cancelado' and new.repartidor_id is not null then
      perform privado.notificar(new.repartidor_id, new.id, null, 'Servicio cancelado',
        'El pedido ' || v_num || ' fue cancelado. Ya no tienes que atenderlo.', 'pedido_cancelado',
        'ruta:' || new.id || ':cancelado:' || v_t);
    end if;
  end if;

  if new.repartidor_id is distinct from old.repartidor_id then
    if new.repartidor_id is not null then
      perform privado.notificar(new.repartidor_id, new.id, null, 'Nuevo servicio asignado',
        'Se te asignó el pedido ' || v_num ||
        coalesce(' (recolección: ' || to_char(new.fecha_recoleccion at time zone 'America/Mexico_City', 'DD/MM HH24:MI') || ')', '') || '.',
        'pedido_asignado', 'repartidor:' || new.id || ':' || new.repartidor_id || ':' || v_t);
    end if;
    if old.repartidor_id is not null then
      perform privado.notificar(old.repartidor_id, new.id, null, 'Servicio reasignado',
        'El pedido ' || v_num || ' se asignó a otro repartidor.', 'pedido_asignado',
        'repartidor-quitado:' || new.id || ':' || old.repartidor_id || ':' || v_t);
    end if;
    perform privado.registrar_actividad('administrativa',
      'Pedido ' || v_num || case when new.repartidor_id is null then ': sin repartidor' else ': repartidor asignado' end,
      new.id, new.cliente_id);
  end if;

  if new.fecha_recoleccion is distinct from old.fecha_recoleccion and old.estado <> 'borrador'
     and new.fecha_recoleccion is not null then
    perform privado.notificar(new.cliente_id, new.id, null, 'Cambió la hora de recolección',
      'Pedido ' || v_num || ': recolección el ' ||
      to_char(new.fecha_recoleccion at time zone 'America/Mexico_City', 'DD/MM/YYYY "a las" HH24:MI') || '.',
      'cambio_fecha', 'recoleccion:' || new.id || ':' || v_t);
    perform privado.notificar(new.repartidor_id, new.id, null, 'Cambió la hora de recolección',
      'Pedido ' || v_num || ': recolección el ' ||
      to_char(new.fecha_recoleccion at time zone 'America/Mexico_City', 'DD/MM/YYYY "a las" HH24:MI') || '.',
      'cambio_fecha', 'recoleccion-rep:' || new.id || ':' || v_t);
  end if;
  return new;
end $$;

drop trigger if exists pedidos_ruta on public.pedidos;
create trigger pedidos_ruta after update on public.pedidos
  for each row execute function privado.pedido_ruta_actualizado();

-- ---------------------------------------------------------------------
-- 12. Cobro contra entrega por el repartidor
-- ---------------------------------------------------------------------
create or replace function public.registrar_pago(p_pedido uuid, p_metodo text, p_monto numeric, p_referencia text default null)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_pago public.pagos;
  v_rep boolean := public.es_repartidor_de(p_pedido);
begin
  perform privado.exigir_activo();
  if not (public.puede_operar_pedido(p_pedido) or v_rep) then
    raise exception using errcode = '42501', message = 'Solo el empleado asignado, el repartidor o administración registran pagos.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if v_ped.estado not in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado') or v_ped.total <= 0 then
    raise exception 'Solo se registran pagos de pedidos con cotización aceptada.';
  end if;
  if v_rep and (p_metodo not in ('efectivo', 'tarjeta_entrega')
                or v_ped.estado not in ('en_recoleccion', 'en_camino', 'entregado')) then
    raise exception 'El repartidor solo cobra en efectivo o con terminal durante la recolección o la entrega.';
  end if;
  if not exists (select 1 from public.metodos_pago where clave = p_metodo and activo and not en_linea) then
    raise exception 'Método de pago no válido para registro manual.';
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'El monto debe ser mayor que cero.';
  end if;
  if p_monto > privado.saldo_pedido(p_pedido, false) then
    raise exception 'El monto supera el saldo pendiente (%).', to_char(privado.saldo_pedido(p_pedido, false), 'FM999,999,990.00');
  end if;

  insert into public.pagos (pedido_id, monto, metodo, referencia, estado, registrado_por, confirmado_por, fecha_confirmacion)
  values (p_pedido, round(p_monto, 2), p_metodo, nullif(btrim(p_referencia), ''), 'confirmado', auth.uid(), auth.uid(), now())
  returning * into v_pago;
  return v_pago;
end $$;

-- ---------------------------------------------------------------------
-- 13. Tablero con los estados nuevos y la vista del repartidor
-- ---------------------------------------------------------------------
create or replace function public.resumen_dashboard()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_nivel text := public.nivel_actual();
  v_uid uuid := auth.uid();
  v_ventas numeric;
begin
  if v_nivel is null then
    raise exception using errcode = '42501', message = 'Tu cuenta no está activa.';
  end if;

  if v_nivel = 'administrador' then
    select sum(pe.total) into v_ventas from public.pedidos pe
    where pe.estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado')
      and exists (select 1 from public.cotizaciones c where c.pedido_id = pe.id and c.estado = 'aceptada'
                  and c.fecha_respuesta >= date_trunc('month', now()));
    return jsonb_build_object(
      'rol', v_nivel,
      'pedidos_nuevos', (select count(*) from public.pedidos where estado = 'recibido'),
      'cotizaciones_pendientes', (select count(*) from public.cotizaciones where estado = 'enviada'),
      'por_cotizar', (select count(*) from public.pedidos where estado = 'en_revision'),
      'proximos_a_entregar', (select count(*) from public.pedidos
        where estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino')
          and fecha_entrega_confirmada between current_date and current_date + 3),
      'en_produccion', (select count(*) from public.pedidos where estado = 'en_produccion'),
      'en_ruta', (select count(*) from public.pedidos where estado in ('en_recoleccion', 'en_camino')),
      'sin_repartidor', (select count(*) from public.pedidos
        where requiere_entrega and repartidor_id is null and estado in ('recibido', 'confirmado', 'listo')),
      'repartidores_disponibles', (select count(*) from public.perfiles p join public.roles r on r.id = p.rol_id
        where r.nivel = 'repartidor' and p.estado = 'activo' and p.disponibilidad = 'disponible'),
      'clientes', (select count(*) from public.perfiles p join public.roles r on r.id = p.rol_id where r.nivel = 'cliente'),
      'ventas_aprobadas_mes', v_ventas,
      'pagos_confirmados_mes', (select sum(monto) from public.pagos
        where estado = 'confirmado' and fecha_confirmacion >= date_trunc('month', now())));
  elsif v_nivel = 'empleado' then
    return jsonb_build_object(
      'rol', v_nivel,
      'asignados', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado not in ('entregado', 'cancelado')),
      'pendientes_revision', (select count(*) from public.pedidos
        where (estado in ('recibido', 'en_revision') and empleado_asignado_id is null)
           or (estado = 'en_revision' and empleado_asignado_id = v_uid)),
      'en_proceso', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado in ('confirmado', 'en_recoleccion', 'en_produccion')),
      'en_ruta', (select count(*) from public.pedidos where estado in ('en_recoleccion', 'en_camino')),
      'sin_repartidor', (select count(*) from public.pedidos
        where requiere_entrega and repartidor_id is null and estado in ('recibido', 'confirmado', 'listo')),
      'proximas_entregas', (select count(*) from public.pedidos
        where empleado_asignado_id = v_uid and estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino')
          and fecha_entrega_confirmada between current_date and current_date + 3));
  elsif v_nivel = 'repartidor' then
    return jsonb_build_object(
      'rol', v_nivel,
      'disponibilidad', (select disponibilidad from public.perfiles where id = v_uid),
      'por_recoger', (select count(*) from public.pedidos
        where repartidor_id = v_uid and estado in ('recibido', 'confirmado')),
      'por_entregar', (select count(*) from public.pedidos
        where repartidor_id = v_uid and estado = 'listo'),
      'en_ruta', (select count(*) from public.pedidos
        where repartidor_id = v_uid and estado in ('en_recoleccion', 'en_camino')),
      'entregados_hoy', (select count(*) from public.historial_pedidos h join public.pedidos pe on pe.id = h.pedido_id
        where pe.repartidor_id = v_uid and h.estado_nuevo = 'entregado' and h.fecha_cambio >= current_date),
      'no_leidas', (select count(*) from public.notificaciones where usuario_id = v_uid and not leida));
  else
    return jsonb_build_object(
      'rol', v_nivel,
      'pedidos_activos', (select count(*) from public.pedidos
        where cliente_id = v_uid and estado not in ('borrador', 'entregado', 'cancelado')),
      'borradores', (select count(*) from public.pedidos where cliente_id = v_uid and estado = 'borrador'),
      'cotizaciones_pendientes', (select count(*) from public.cotizaciones c
        join public.pedidos pe on pe.id = c.pedido_id where pe.cliente_id = v_uid and c.estado = 'enviada'),
      'no_leidas', (select count(*) from public.notificaciones where usuario_id = v_uid and not leida),
      'en_ruta', (select count(*) from public.pedidos
        where cliente_id = v_uid and estado in ('en_recoleccion', 'en_camino')),
      'proxima_recoleccion', (select min(fecha_recoleccion) from public.pedidos
        where cliente_id = v_uid and estado in ('recibido', 'confirmado') and fecha_recoleccion >= now()),
      'proxima_entrega', (select min(fecha_entrega_confirmada) from public.pedidos
        where cliente_id = v_uid and estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino')
          and fecha_entrega_confirmada >= current_date));
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 14. Listas de estados en funciones existentes (sección generada a
--     partir de las migraciones 2, 6 y 7 con los estados de ruta).
-- ---------------------------------------------------------------------
-- confirmar_fecha_entrega (de 20261127000002_funciones.sql)
create or replace function public.confirmar_fecha_entrega(p_pedido uuid, p_fecha date)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
begin
  perform privado.exigir_activo();
  if not public.puede_operar_pedido(p_pedido) then
    raise exception using errcode = '42501', message = 'No tienes permiso para confirmar la fecha de este pedido.';
  end if;
  if p_fecha is null or p_fecha < current_date then
    raise exception 'La fecha de entrega debe ser hoy o posterior.';
  end if;
  update public.pedidos set fecha_entrega_confirmada = p_fecha
  where id = p_pedido and estado in ('recibido', 'en_revision', 'cotizado', 'confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino')
  returning * into v_ped;
  if not found then raise exception 'El pedido no admite cambios de fecha en su estado actual.'; end if;
  return v_ped;
end $$;

-- estimar_entrega (de 20261127000002_funciones.sql)
create or replace function public.estimar_entrega(p_lineas jsonb, p_excluir_pedido uuid default null)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_cap numeric := privado.config_num('horas_produccion_por_dia');
  v_dias integer[];
  v_faltan text[] := '{}';
  v_horas numeric := 0;
  v_cola numeric := 0;
  v_sin_dato integer;
  v_r record;
  v_necesarios integer;
  v_fecha date := current_date;
begin
  perform privado.exigir_activo();
  if jsonb_typeof(p_lineas) <> 'array' or jsonb_array_length(p_lineas) = 0 then
    return jsonb_build_object('estado', 'pendiente', 'fecha', null, 'faltan', jsonb_build_array('servicios del pedido'));
  end if;

  if v_cap is null or v_cap <= 0 then
    v_faltan := v_faltan || 'capacidad diaria de producción';
  end if;
  select array(select jsonb_array_elements_text(valor)::integer) into v_dias
  from public.configuracion where clave = 'dias_laborales' and jsonb_typeof(valor) = 'array';
  if v_dias is null or cardinality(v_dias) = 0 then
    v_faltan := v_faltan || 'días laborales';
  end if;

  for v_r in
    select s.id, s.nombre, s.horas_base, s.horas_por_unidad, (l ->> 'cantidad')::numeric as cantidad
    from jsonb_array_elements(p_lineas) l
    left join public.servicios s on s.id = (l ->> 'servicio_id')::uuid
  loop
    if v_r.id is null then
      raise exception 'Uno de los servicios no existe.';
    end if;
    if v_r.cantidad is null or v_r.cantidad <= 0 then
      raise exception 'Las cantidades deben ser mayores que cero.';
    end if;
    if v_r.horas_base is null or v_r.horas_por_unidad is null then
      v_faltan := v_faltan || ('tiempo de producción de "' || v_r.nombre || '"');
    else
      v_horas := v_horas + v_r.horas_base + v_r.horas_por_unidad * v_r.cantidad;
    end if;
  end loop;

  -- Trabajo pendiente de otros pedidos ya enviados y no terminados.
  select coalesce(sum(s.horas_base + s.horas_por_unidad * d.cantidad), 0),
         count(*) filter (where s.horas_base is null or s.horas_por_unidad is null)
  into v_cola, v_sin_dato
  from public.pedidos pe
  join public.detalles_pedido d on d.pedido_id = pe.id
  join public.servicios s on s.id = d.servicio_id
  where pe.estado in ('recibido', 'en_revision', 'cotizado', 'confirmado', 'en_recoleccion', 'en_produccion')
    and pe.id is distinct from p_excluir_pedido;
  if v_sin_dato > 0 then
    v_faltan := v_faltan || 'tiempos de producción de pedidos en cola';
  end if;

  if cardinality(v_faltan) > 0 then
    return jsonb_build_object('estado', 'pendiente', 'fecha', null,
      'horas_trabajo', round(v_horas, 1), 'faltan', to_jsonb(v_faltan));
  end if;

  v_necesarios := greatest(1, ceil((v_cola + v_horas) / v_cap)::integer);
  while v_necesarios > 0 loop
    v_fecha := v_fecha + 1;
    if extract(isodow from v_fecha)::integer = any (v_dias) then
      v_necesarios := v_necesarios - 1;
    end if;
  end loop;

  return jsonb_build_object(
    'estado', 'estimada',
    'fecha', v_fecha,
    'horas_trabajo', round(v_horas, 1),
    'horas_en_cola', case when public.es_staff() then round(v_cola, 1) end,
    'capacidad_diaria', case when public.es_staff() then v_cap end,
    'faltan', '[]'::jsonb);
end $$;

-- informar_pago (de 20261127000006_metodos_pago.sql)
create or replace function public.informar_pago(p_pedido uuid, p_referencia text, p_monto numeric)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_pago public.pagos;
  v_metodo public.metodos_pago;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  select * into v_metodo from public.metodos_pago where clave = v_ped.metodo_pago;
  if not v_metodo.requiere_referencia then
    raise exception 'Con "%" el pago se registra al entregar; no hace falta informarlo.', v_metodo.nombre;
  end if;
  if v_ped.estado not in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado') or v_ped.total <= 0 then
    raise exception 'Podrás pagar cuando aceptes la cotización.';
  end if;
  if coalesce(char_length(btrim(p_referencia)), 0) < 4 then
    raise exception 'Escribe la referencia o clave de rastreo de la transferencia.';
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'El monto debe ser mayor que cero.';
  end if;
  if p_monto > privado.saldo_pedido(p_pedido, true) then
    raise exception 'El monto supera el saldo pendiente (%).', to_char(privado.saldo_pedido(p_pedido, true), 'FM999,999,990.00');
  end if;

  insert into public.pagos (pedido_id, monto, metodo, referencia, estado, registrado_por)
  values (p_pedido, round(p_monto, 2), v_ped.metodo_pago, btrim(p_referencia), 'pendiente', auth.uid())
  returning * into v_pago;
  return v_pago;
end $$;

-- enviar_recordatorios (de 20261127000007_recordatorios_agenda_satisfaccion.sql)
create or replace function public.enviar_recordatorios()
returns integer language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_antes bigint;
  v_r record;
begin
  select count(*) into v_antes from public.notificaciones;

  -- 1) Cotizaciones sin responder después de 48 horas → cliente.
  for v_r in
    select c.id, c.pedido_id, c.precio_estimado, pe.cliente_id, pe.numero_pedido
    from public.cotizaciones c
    join public.pedidos pe on pe.id = c.pedido_id
    where c.estado = 'enviada' and pe.estado = 'cotizado'
      and c.fecha_creacion < now() - interval '48 hours'
  loop
    perform privado.notificar(v_r.cliente_id, v_r.pedido_id, v_r.id, 'Tienes una cotización por responder',
      'La cotización del pedido #' || v_r.numero_pedido || ' ($' || to_char(v_r.precio_estimado, 'FM999,999,990.00') ||
      ') sigue esperando tu respuesta.', 'recordatorio', 'recordatorio:cotizacion:' || v_r.id);
  end loop;

  -- 2) Pedidos listos desde hace más de 24 horas → cliente.
  for v_r in
    select pe.id, pe.cliente_id, pe.numero_pedido, max(h.fecha_cambio) as desde
    from public.pedidos pe
    join public.historial_pedidos h on h.pedido_id = pe.id and h.estado_nuevo = 'listo'
    where pe.estado = 'listo'
    group by pe.id, pe.cliente_id, pe.numero_pedido
    having max(h.fecha_cambio) < now() - interval '24 hours'
  loop
    perform privado.notificar(v_r.cliente_id, v_r.id, null, 'Tu pedido te espera',
      'El pedido #' || v_r.numero_pedido || ' está listo para entregarse.', 'recordatorio',
      'recordatorio:listo:' || v_r.id || ':' || to_char(v_r.desde, 'YYYYMMDDHH24MI'));
  end loop;

  -- 3) Transferencias sin verificar después de 24 horas → administración y empleado asignado.
  for v_r in
    select pg.id, pg.pedido_id, pg.monto, pe.numero_pedido, pe.empleado_asignado_id
    from public.pagos pg
    join public.pedidos pe on pe.id = pg.pedido_id
    where pg.estado = 'pendiente' and pg.fecha_creacion < now() - interval '24 hours'
  loop
    perform privado.notificar_personal(v_r.pedido_id, null, 'Transferencia sin verificar',
      'Pedido #' || v_r.numero_pedido || ': $' || to_char(v_r.monto, 'FM999,999,990.00') || ' espera verificación desde hace más de un día.',
      'recordatorio', 'recordatorio:pago:' || v_r.id, true);
    perform privado.notificar(v_r.empleado_asignado_id, v_r.pedido_id, null, 'Transferencia sin verificar',
      'Pedido #' || v_r.numero_pedido || ': $' || to_char(v_r.monto, 'FM999,999,990.00') || ' espera verificación desde hace más de un día.',
      'recordatorio', 'recordatorio:pago:' || v_r.id);
  end loop;

  -- 4) Entregas programadas para mañana → empleado asignado.
  for v_r in
    select pe.id, pe.numero_pedido, pe.empleado_asignado_id, pe.fecha_entrega_confirmada
    from public.pedidos pe
    where pe.estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino')
      and pe.fecha_entrega_confirmada = current_date + 1
      and pe.empleado_asignado_id is not null
  loop
    perform privado.notificar(v_r.empleado_asignado_id, v_r.id, null, 'Entrega mañana',
      'El pedido #' || v_r.numero_pedido || ' se entrega mañana.', 'recordatorio',
      'recordatorio:entrega:' || v_r.id || ':' || v_r.fecha_entrega_confirmada);
  end loop;

  return (select count(*) from public.notificaciones) - v_antes;
end $$;

-- agenda_entregas (de 20261127000007_recordatorios_agenda_satisfaccion.sql)
create or replace function public.agenda_entregas(p_desde date, p_dias integer default 14)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_cap numeric := privado.config_num('horas_produccion_por_dia');
begin
  if not public.es_staff() then
    raise exception using errcode = '42501', message = 'Solo el personal puede ver la agenda.';
  end if;
  if p_dias is null or p_dias < 1 or p_dias > 62 then
    raise exception 'El periodo de la agenda debe ser de 1 a 62 días.';
  end if;

  return jsonb_build_object(
    'capacidad_diaria', v_cap,
    'dias', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'fecha', d.dia,
               'horas', coalesce(x.horas, 0),
               'horas_sin_dato', coalesce(x.sin_dato, 0),
               'pedidos', coalesce(x.pedidos, '[]'::jsonb)) order by d.dia), '[]'::jsonb)
      from generate_series(p_desde, p_desde + (p_dias - 1), interval '1 day') as d(dia)
      left join lateral (
        select sum(h.horas) as horas,
               sum(h.sin_dato) as sin_dato,
               jsonb_agg(jsonb_build_object(
                 'id', pe.id, 'numero', pe.numero_pedido, 'estado', pe.estado, 'prioridad', pe.prioridad,
                 'cliente', trim(cl.nombre || ' ' || cl.apellidos),
                 'empleado', trim(coalesce(em.nombre, '') || ' ' || coalesce(em.apellidos, '')),
                 'empleado_id', pe.empleado_asignado_id,
                 'horas', h.horas)
                 order by case pe.prioridad when 'urgente' then 0 when 'alta' then 1 when 'media' then 2 else 3 end,
                          pe.numero_pedido) as pedidos
        from public.pedidos pe
        join public.perfiles cl on cl.id = pe.cliente_id
        left join public.perfiles em on em.id = pe.empleado_asignado_id
        cross join lateral (
          select coalesce(sum(s.horas_base + s.horas_por_unidad * dp.cantidad), 0) as horas,
                 count(*) filter (where s.horas_base is null or s.horas_por_unidad is null) as sin_dato
          from public.detalles_pedido dp join public.servicios s on s.id = dp.servicio_id
          where dp.pedido_id = pe.id
        ) h
        where pe.fecha_entrega_confirmada = d.dia::date
          and pe.estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado')
      ) x on true
    ));
end $$;

-- ---------------------------------------------------------------------
-- 15. Privilegios de las funciones nuevas
-- ---------------------------------------------------------------------
revoke execute on function
  public.es_repartidor(), public.es_repartidor_de(uuid), public.tomar_pedido(uuid),
  public.asignar_repartidor(uuid, uuid), public.cambiar_disponibilidad(text, uuid),
  public.repartidores_resumen(), public.registrar_ubicacion(uuid, numeric, numeric, numeric),
  public.seguimiento_pedido(uuid), public.mis_servicios(boolean),
  public.reprogramar_recoleccion(uuid, timestamptz)
from public, anon;
revoke execute on function privado.preparar_envio(), privado.pedido_ruta_actualizado() from public, anon, authenticated;

grant execute on function
  public.es_repartidor(), public.es_repartidor_de(uuid), public.tomar_pedido(uuid),
  public.asignar_repartidor(uuid, uuid), public.cambiar_disponibilidad(text, uuid),
  public.repartidores_resumen(), public.registrar_ubicacion(uuid, numeric, numeric, numeric),
  public.seguimiento_pedido(uuid), public.mis_servicios(boolean),
  public.reprogramar_recoleccion(uuid, timestamptz)
to authenticated;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000009_solicitudes_rol.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 9: elegir tipo de usuario al registrarse.
--
-- En el registro la persona elige Cliente, Repartidor o Administrador.
--  * Cliente: queda activo al instante (como siempre).
--  * Repartidor / Administrador: se guarda como SOLICITUD. La cuenta entra
--    como Cliente hasta que un administrador la aprueba. Así nadie puede
--    darse permisos de administración a sí mismo desde la app.
-- =====================================================================

alter table public.perfiles
  add column if not exists rol_solicitado text check (rol_solicitado in ('repartidor', 'administrador')),
  add column if not exists fecha_solicitud_rol timestamptz;

create index if not exists perfiles_solicitud_idx on public.perfiles (fecha_solicitud_rol)
  where rol_solicitado is not null;

-- El registro sigue asignando SIEMPRE Cliente; solo anota la solicitud.
create or replace function privado.crear_perfil_nuevo_usuario()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_rol smallint;
  v_meta jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_tel text := nullif(regexp_replace(coalesce(v_meta ->> 'telefono', ''), '\D', '', 'g'), '');
  v_solicitud text := case
    when coalesce((v_meta ->> 'creado_por_admin')::boolean, false) then null
    when v_meta ->> 'rol_solicitado' in ('repartidor', 'administrador') then v_meta ->> 'rol_solicitado'
  end;
begin
  -- Se ignora cualquier "rol", "rol_id" o "nivel" que venga en la petición.
  select id into v_rol from public.roles
  where es_sistema and nivel = 'cliente' order by id limit 1;
  if v_rol is null then
    raise exception 'No existe el rol Cliente. Ejecuta los datos iniciales.';
  end if;

  insert into public.perfiles (id, nombre, apellidos, correo, telefono, rol_id, acepto_terminos_en,
                               rol_solicitado, fecha_solicitud_rol)
  values (
    new.id,
    left(btrim(coalesce(v_meta ->> 'nombre', '')), 80),
    left(btrim(coalesce(v_meta ->> 'apellidos', '')), 120),
    lower(coalesce(new.email, new.id::text || '@sin-correo.local')),
    case when v_tel ~ '^[0-9]{10}$' then v_tel end,
    v_rol,
    case when coalesce((v_meta ->> 'acepto_terminos')::boolean, false) then now() end,
    v_solicitud,
    case when v_solicitud is not null then now() end
  );

  if v_solicitud is not null then
    perform privado.notificar_personal(null, null, 'Nueva solicitud de ' || v_solicitud,
      btrim(coalesce(v_meta ->> 'nombre', '') || ' ' || coalesce(v_meta ->> 'apellidos', '')) ||
      ' (' || lower(coalesce(new.email, '')) || ') pidió ser ' || v_solicitud || '. Revísalo en Usuarios.',
      'solicitud_rol', 'solicitud:' || new.id, true);
  end if;
  return new;
end $$;

-- Lista de solicitudes pendientes (solo administración).
create or replace function public.solicitudes_rol()
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
begin
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración revisa solicitudes.';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', p.id,
      'nombre', btrim(p.nombre || ' ' || p.apellidos),
      'correo', p.correo,
      'telefono', p.telefono,
      'rol_solicitado', p.rol_solicitado,
      'fecha', p.fecha_solicitud_rol) order by p.fecha_solicitud_rol)
    from public.perfiles p
    where p.rol_solicitado is not null), '[]'::jsonb);
end $$;

-- Aprobar: cambia al rol del sistema de ese nivel. Rechazar: sigue Cliente.
create or replace function public.resolver_solicitud_rol(p_usuario uuid, p_aprobar boolean)
returns text language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_perfil public.perfiles;
  v_rol smallint;
begin
  perform privado.exigir_activo();
  if not public.es_admin() then
    raise exception using errcode = '42501', message = 'Solo administración aprueba solicitudes.';
  end if;
  select * into v_perfil from public.perfiles where id = p_usuario for update;
  if not found or v_perfil.rol_solicitado is null then
    raise exception 'La solicitud no existe o ya fue resuelta.';
  end if;

  if p_aprobar then
    select id into v_rol from public.roles
    where es_sistema and activo and nivel = v_perfil.rol_solicitado order by id limit 1;
    if v_rol is null then
      raise exception 'No existe un rol del sistema para "%".', v_perfil.rol_solicitado;
    end if;
    update public.perfiles set rol_id = v_rol, rol_solicitado = null, fecha_solicitud_rol = null
    where id = p_usuario;
    perform privado.notificar(p_usuario, null, null, 'Solicitud aprobada',
      'Ya tienes acceso como ' || v_perfil.rol_solicitado || '. Cierra sesión y vuelve a entrar si no ves los cambios.',
      'solicitud_rol', 'solicitud-resuelta:' || p_usuario || ':' || extract(epoch from now())::bigint);
    perform privado.registrar_actividad('administrativa',
      'Solicitud de ' || v_perfil.rol_solicitado || ' aprobada: ' || v_perfil.correo, null, null);
    return 'aprobada';
  end if;

  update public.perfiles set rol_solicitado = null, fecha_solicitud_rol = null where id = p_usuario;
  perform privado.notificar(p_usuario, null, null, 'Solicitud no aprobada',
    'Tu solicitud para ser ' || v_perfil.rol_solicitado || ' no fue aprobada. Puedes seguir usando LavaYa como cliente.',
    'solicitud_rol', 'solicitud-resuelta:' || p_usuario || ':' || extract(epoch from now())::bigint);
  perform privado.registrar_actividad('administrativa',
    'Solicitud de ' || v_perfil.rol_solicitado || ' rechazada: ' || v_perfil.correo, null, null);
  return 'rechazada';
end $$;

revoke execute on function public.solicitudes_rol(), public.resolver_solicitud_rol(uuid, boolean) from public, anon;
grant execute on function public.solicitudes_rol(), public.resolver_solicitud_rol(uuid, boolean) to authenticated;

-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- 20261127000010_pago_en_linea_paypal.sql
-- >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>
-- =====================================================================
-- Migración 10: pago en línea con PayPal (Orders v2).
--
-- Flujo:
--  1) El cliente toca "Pagar con PayPal". La Edge Function crear-pago pide a
--     la base (con el JWT del cliente) los datos del pedido con
--     datos_pago_en_linea(): solo su pedido, con cotización aceptada y saldo.
--  2) crear-pago crea la orden en PayPal con las credenciales secretas (que
--     viven solo en el servidor) y devuelve la URL para aprobar el pago.
--  3) Al aprobar, PayPal regresa a la Edge Function webhook-pago, que
--     CAPTURA el cobro en PayPal y revisa la respuesta de PayPal (monto,
--     moneda, pedido). Solo entonces llama a registrar_pago_proveedor(), que
--     únicamente puede ejecutar el servidor (service_role).
-- Así un pedido solo se marca pagado cuando PayPal completó el cobro.
-- =====================================================================

-- El método "pago_en_linea" solo se puede activar cuando el instalador
-- confirma que configuró PayPal:
--   insert into privado.ajustes (clave, valor) values ('pago_en_linea', 'paypal')
--   on conflict (clave) do update set valor = excluded.valor;
create or replace function privado.proteger_metodo_pago()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  if tg_op = 'DELETE' then
    raise exception 'Los métodos de pago no se eliminan; desactívalos.';
  end if;
  if new.en_linea and new.activo
     and coalesce(current_setting('app.integracion_pagos', true), '') <> 'on'
     and not exists (select 1 from privado.ajustes where clave = 'pago_en_linea' and valor = 'paypal') then
    raise exception 'Primero configura PayPal (ver docs/INSTALACION.md, sección de pago en línea).';
  end if;
  if tg_op = 'UPDATE' and (new.clave <> old.clave or new.en_linea <> old.en_linea) then
    raise exception 'La clave y el tipo de un método de pago no se pueden cambiar.';
  end if;
  return new;
end $$;

update public.metodos_pago
set nombre = 'PayPal',
    descripcion = 'Pagas con tu cuenta PayPal o con tarjeta de débito o crédito en la página segura de PayPal.'
where clave = 'pago_en_linea';

create unique index if not exists pagos_referencia_externa_unica on public.pagos (proveedor, referencia_externa)
  where referencia_externa is not null;

-- ---------------------------------------------------------------------
-- 1) Datos para iniciar el pago (los pide la Edge Function con el JWT
--    del cliente; la base decide si puede pagar y cuánto).
-- ---------------------------------------------------------------------
create or replace function public.datos_pago_en_linea(p_pedido uuid)
returns jsonb language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_saldo numeric;
  v_perfil public.perfiles;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if not exists (select 1 from public.metodos_pago where clave = 'pago_en_linea' and activo) then
    raise exception 'El pago en línea no está disponible por ahora.';
  end if;
  if v_ped.estado not in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado')
     or v_ped.total <= 0 then
    raise exception 'Podrás pagar cuando aceptes la cotización.';
  end if;
  v_saldo := privado.saldo_pedido(p_pedido, false);
  if v_saldo <= 0 then
    raise exception 'Este pedido ya está pagado.';
  end if;
  select * into v_perfil from public.perfiles where id = auth.uid();
  return jsonb_build_object(
    'pedido_id', v_ped.id,
    'numero_pedido', v_ped.numero_pedido,
    'saldo', v_saldo,
    'correo', v_perfil.correo,
    'nombre', btrim(v_perfil.nombre || ' ' || v_perfil.apellidos));
end $$;

-- ---------------------------------------------------------------------
-- 2) Registro del resultado (SOLO el servidor). Idempotente: PayPal puede
--    avisar varias veces del mismo cobro.
-- ---------------------------------------------------------------------
create or replace function public.registrar_pago_proveedor(
  p_pedido uuid, p_monto numeric, p_proveedor text, p_referencia_externa text,
  p_estado text, p_datos jsonb default null)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_pago public.pagos;
begin
  if p_estado not in ('pendiente', 'confirmado', 'fallido', 'reembolsado') then
    raise exception 'Estado de pago no válido: %', p_estado;
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'Monto no válido.';
  end if;
  if coalesce(btrim(p_referencia_externa), '') = '' or coalesce(btrim(p_proveedor), '') = '' then
    raise exception 'Falta la referencia del proveedor.';
  end if;
  if not exists (select 1 from public.pedidos where id = p_pedido) then
    raise exception 'Pedido no encontrado.';
  end if;

  -- Permite cambiar el estado de un pago del proveedor (p. ej. pendiente →
  -- confirmado, o confirmado → reembolsado) solo dentro de esta función.
  perform set_config('app.integracion_pagos', 'on', true);

  select * into v_pago from public.pagos
  where proveedor = p_proveedor and referencia_externa = p_referencia_externa
  for update;

  if found then
    if v_pago.pedido_id <> p_pedido or v_pago.monto <> round(p_monto, 2) then
      raise exception 'El aviso no coincide con el pago registrado.';
    end if;
    if v_pago.estado <> p_estado then
      update public.pagos
      set estado = p_estado,
          datos = coalesce(p_datos, datos),
          fecha_confirmacion = case when p_estado = 'confirmado' then coalesce(fecha_confirmacion, now()) else fecha_confirmacion end
      where id = v_pago.id
      returning * into v_pago;
    end if;
  else
    insert into public.pagos (pedido_id, monto, moneda, metodo, proveedor, referencia_externa, referencia,
                              estado, datos, fecha_confirmacion)
    values (p_pedido, round(p_monto, 2), 'MXN', 'pago_en_linea', p_proveedor, p_referencia_externa,
            left('PayPal ' || p_referencia_externa, 120), p_estado, p_datos,
            case when p_estado = 'confirmado' then now() end)
    returning * into v_pago;
  end if;

  perform set_config('app.integracion_pagos', '', true);
  return v_pago;
end $$;

-- ---------------------------------------------------------------------
-- 3) Avisos: los pagos en línea pendientes no son "transferencias por
--    verificar"; un pago rechazado por el banco se avisa al cliente.
-- ---------------------------------------------------------------------
create or replace function privado.pago_cambiado()
returns trigger language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_num text;
  v_monto text := '$' || to_char(new.monto, 'FM999,999,990.00');
begin
  select * into v_ped from public.pedidos where id = new.pedido_id;
  v_num := '#' || v_ped.numero_pedido;

  if tg_op = 'INSERT' and new.estado = 'pendiente' and new.proveedor is null then
    perform privado.notificar_personal(new.pedido_id, null, 'Pago por verificar',
      'Pedido ' || v_num || ': el cliente informó una transferencia de ' || v_monto || '.',
      'pago_pendiente', 'pago:' || new.id, true);
    perform privado.notificar(v_ped.empleado_asignado_id, new.pedido_id, null, 'Pago por verificar',
      'Pedido ' || v_num || ': el cliente informó una transferencia de ' || v_monto || '.',
      'pago_pendiente', 'pago:' || new.id);
    perform privado.registrar_actividad('pago', 'Pago informado (' || v_monto || ') en el pedido ' || v_num,
      new.pedido_id, v_ped.cliente_id);
  elsif new.estado = 'confirmado' and (tg_op = 'INSERT' or old.estado <> 'confirmado') then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null,
      case when public.total_pagado(new.pedido_id) >= v_ped.total then 'Pedido pagado' else 'Pago recibido' end,
      'Registramos tu pago de ' || v_monto || ' del pedido ' || v_num ||
      case when new.proveedor is not null then ' con PayPal.' else '.' end,
      'pago_confirmado', 'pago:' || new.id || ':confirmado');
    if new.proveedor is not null then
      perform privado.notificar_personal(new.pedido_id, null, 'Pago en línea recibido',
        'Pedido ' || v_num || ': pago de ' || v_monto || ' completado con PayPal.',
        'pago_confirmado', 'pago:' || new.id || ':confirmado-personal', true);
    end if;
    perform privado.registrar_actividad('pago', 'Pago confirmado (' || v_monto || ') en el pedido ' || v_num,
      new.pedido_id, v_ped.cliente_id);
  elsif new.estado = 'fallido' and (tg_op = 'INSERT' or old.estado <> 'fallido') then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null, 'Pago no aprobado',
      'PayPal no completó tu pago de ' || v_monto || ' del pedido ' || v_num || '. Puedes intentarlo de nuevo.',
      'pago_rechazado', 'pago:' || new.id || ':fallido');
  elsif new.estado = 'reembolsado' and tg_op = 'UPDATE' and old.estado <> 'reembolsado' then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null, 'Pago reembolsado',
      'Se reembolsó tu pago de ' || v_monto || ' del pedido ' || v_num || '.',
      'pago_rechazado', 'pago:' || new.id || ':reembolsado');
  elsif tg_op = 'UPDATE' and new.estado = 'rechazado' and old.estado <> 'rechazado' then
    perform privado.notificar(v_ped.cliente_id, new.pedido_id, null, 'Pago no confirmado',
      'No pudimos confirmar tu pago de ' || v_monto || ' del pedido ' || v_num || '. Motivo: ' || new.motivo_rechazo,
      'pago_rechazado', 'pago:' || new.id || ':rechazado');
  end if;
  return null;
end $$;

-- Un pago en línea solo lo cambia PayPal (vía registrar_pago_proveedor):
-- el personal no puede confirmarlo ni rechazarlo a mano.
create or replace function privado.proteger_pago_proveedor()
returns trigger language plpgsql
set search_path = public, pg_temp
as $$
begin
  if old.proveedor is not null and coalesce(current_setting('app.integracion_pagos', true), '') <> 'on' then
    raise exception 'Los pagos con PayPal los confirma PayPal; no se cambian a mano.';
  end if;
  return new;
end $$;

drop trigger if exists pagos_proteger_proveedor on public.pagos;
create trigger pagos_proteger_proveedor before update on public.pagos
  for each row execute function privado.proteger_pago_proveedor();

-- total_pagado y saldo ya cuentan solo los confirmados; un reembolso deja de contar.

revoke execute on function public.datos_pago_en_linea(uuid) from public, anon;
grant execute on function public.datos_pago_en_linea(uuid) to authenticated;
revoke execute on function public.registrar_pago_proveedor(uuid, numeric, text, text, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.registrar_pago_proveedor(uuid, numeric, text, text, text, jsonb) to service_role;

-- ===== 20261128000011_permisos_service_role.sql =====
-- =====================================================================
-- Permisos del servidor (service_role) sobre las tablas de LavaYa.
--
-- Las funciones del servidor (admin-usuarios, enviar-push, webhook-pago)
-- usan la clave service_role. En proyectos nuevos de Supabase las tablas
-- creadas desde el SQL Editor ya no reciben permisos automáticos para ese
-- rol, y entonces esas funciones no pueden leer ni escribir (por ejemplo,
-- "El rol elegido no existe o está inactivo" al crear un repartidor).
--
-- service_role solo existe en el servidor; la app nunca lo usa.
-- =====================================================================
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

-- Tablas que se creen después también quedan accesibles para el servidor.
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;

-- =====================================================================
-- 20261130000012_evidencias_y_comprobantes.sql
-- =====================================================================
-- =====================================================================
-- Migración 12: evidencias de recolección/entrega, código de entrega y
-- comprobante de transferencia.
--
--  * El repartidor toma una foto al recoger y al entregar (con quién
--    recibió, número de prendas, nota y ubicación GPS). Sin evidencia el
--    repartidor no puede cerrar el tramo: lo valida la base de datos, no
--    solo la app. Administración puede cerrar sin evidencia si hace falta.
--  * El cliente ve un código de 4 dígitos mientras su pedido va en camino
--    y se lo dicta al repartidor; si coincide, la entrega queda
--    "verificada con código". Solo el cliente puede leer su código.
--  * El cliente puede adjuntar la captura de su transferencia y el
--    personal la ve antes de confirmar el pago.
--
-- Rutas en el bucket privado "evidencias":
--   <pedido_id>/recoleccion-<uuid>.jpg
--   <pedido_id>/entrega-<uuid>.jpg
--   <pedido_id>/comprobante-<uuid>.jpg
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Tablas
-- ---------------------------------------------------------------------
create table if not exists public.evidencias_reparto (
  id                uuid primary key default gen_random_uuid(),
  pedido_id         uuid not null references public.pedidos (id) on delete cascade,
  tipo              text not null check (tipo in ('recoleccion', 'entrega')),
  repartidor_id     uuid not null references public.perfiles (id),
  foto_ruta         text not null,
  recibio           text check (recibio is null or char_length(recibio) between 2 and 80),
  prendas           integer check (prendas is null or prendas between 1 and 500),
  nota              text check (nota is null or char_length(nota) <= 300),
  latitud           double precision check (latitud is null or latitud between -90 and 90),
  longitud          double precision check (longitud is null or longitud between -180 and 180),
  precision_m       double precision,
  codigo_verificado boolean not null default false,
  fecha             timestamptz not null default now(),
  unique (pedido_id, tipo)
);
create index if not exists evidencias_pedido_idx on public.evidencias_reparto (pedido_id);

-- Código de entrega: tabla aparte para que ni el repartidor ni el personal
-- puedan leerlo (solo el cliente dueño, por la función de abajo).
create table if not exists privado.codigos_entrega (
  pedido_id  uuid primary key references public.pedidos (id) on delete cascade,
  codigo     text not null check (codigo ~ '^[0-9]{4}$'),
  creado     timestamptz not null default now()
);

alter table public.pagos add column if not exists comprobante_ruta text;

-- ---------------------------------------------------------------------
-- 2. RLS de evidencias (solo lectura; el alta va por RPC)
-- ---------------------------------------------------------------------
alter table public.evidencias_reparto enable row level security;
revoke all on public.evidencias_reparto from anon, authenticated;
grant select on public.evidencias_reparto to authenticated;
grant all on public.evidencias_reparto to service_role;

drop policy if exists evidencias_leer on public.evidencias_reparto;
create policy evidencias_leer on public.evidencias_reparto for select to authenticated
  using (public.puede_ver_pedido(pedido_id));

-- ---------------------------------------------------------------------
-- 3. Bucket privado y políticas de Storage
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('evidencias', 'evidencias', false, 8388608, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- Tipo de archivo según el nombre: recoleccion | entrega | comprobante.
create or replace function privado.tipo_evidencia(p_ruta text)
returns text language sql immutable
set search_path = public, pg_temp
as $$
  select case
    when split_part(p_ruta, '/', 2) ~ '^recoleccion-[0-9a-f-]{36}\.(jpg|jpeg|png|webp)$' then 'recoleccion'
    when split_part(p_ruta, '/', 2) ~ '^entrega-[0-9a-f-]{36}\.(jpg|jpeg|png|webp)$' then 'entrega'
    when split_part(p_ruta, '/', 2) ~ '^comprobante-[0-9a-f-]{36}\.(jpg|jpeg|png|webp)$' then 'comprobante'
  end
$$;

-- Quién puede subir cada tipo de foto:
--  recoleccion → el repartidor asignado, con el pedido "en recolección"
--  entrega     → el repartidor asignado, con el pedido "en camino"
--  comprobante → el cliente dueño, con cotización aceptada y saldo
create or replace function public.puede_subir_evidencia(p_ruta text)
returns boolean language plpgsql stable security definer
set search_path = public, pg_temp
as $$
declare
  v_tipo text := privado.tipo_evidencia(p_ruta);
  v_ped public.pedidos;
begin
  if v_tipo is null or not public.usuario_activo() then
    return false;
  end if;
  select * into v_ped from public.pedidos where id = public.pedido_de_ruta(p_ruta);
  if not found then
    return false;
  end if;
  if v_tipo = 'comprobante' then
    return v_ped.cliente_id = auth.uid()
       and v_ped.estado in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado');
  end if;
  return public.es_repartidor() and v_ped.repartidor_id = auth.uid()
     and ((v_tipo = 'recoleccion' and v_ped.estado = 'en_recoleccion')
       or (v_tipo = 'entrega' and v_ped.estado = 'en_camino'));
end $$;

drop policy if exists evidencias_leer on storage.objects;
drop policy if exists evidencias_subir on storage.objects;

create policy evidencias_leer on storage.objects for select to authenticated
  using (bucket_id = 'evidencias' and public.puede_ver_pedido(public.pedido_de_ruta(name)));

create policy evidencias_subir on storage.objects for insert to authenticated
  with check (bucket_id = 'evidencias' and public.puede_subir_evidencia(name));
-- Sin política de update/delete: las evidencias no se cambian ni se borran
-- desde la app (forman parte del historial del pedido).

-- ---------------------------------------------------------------------
-- 4. Código de entrega (solo lo ve el cliente)
-- ---------------------------------------------------------------------
create or replace function public.codigo_entrega(p_pedido uuid)
returns text language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_codigo text;
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  if not v_ped.requiere_entrega or v_ped.estado not in ('listo', 'en_camino') then
    return null;
  end if;
  select codigo into v_codigo from privado.codigos_entrega where pedido_id = p_pedido;
  if v_codigo is null then
    v_codigo := lpad((floor(random() * 10000))::int::text, 4, '0');
    insert into privado.codigos_entrega (pedido_id, codigo) values (p_pedido, v_codigo)
    on conflict (pedido_id) do nothing;
    select codigo into v_codigo from privado.codigos_entrega where pedido_id = p_pedido;
  end if;
  return v_codigo;
end $$;

-- ---------------------------------------------------------------------
-- 5. Registrar evidencia (repartidor asignado)
-- ---------------------------------------------------------------------
create or replace function public.registrar_evidencia(
  p_pedido uuid,
  p_tipo text,
  p_foto text,
  p_recibio text default null,
  p_prendas integer default null,
  p_nota text default null,
  p_latitud double precision default null,
  p_longitud double precision default null,
  p_precision double precision default null,
  p_codigo text default null
)
returns public.evidencias_reparto language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_ev public.evidencias_reparto;
  v_codigo text;
  v_ok_codigo boolean := false;
begin
  perform privado.exigir_activo();
  if p_tipo not in ('recoleccion', 'entrega') then
    raise exception 'Tipo de evidencia no válido.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido;
  if not found or not public.es_repartidor() or v_ped.repartidor_id is distinct from auth.uid() then
    raise exception using errcode = '42501', message = 'Este servicio no está asignado a ti.';
  end if;
  if (p_tipo = 'recoleccion' and v_ped.estado <> 'en_recoleccion')
     or (p_tipo = 'entrega' and v_ped.estado <> 'en_camino') then
    raise exception 'La evidencia de % se toma con el pedido "%".',
      case p_tipo when 'recoleccion' then 'recolección' else 'entrega' end,
      case p_tipo when 'recoleccion' then 'Recolección en curso' else 'En camino' end;
  end if;
  -- La foto debe ser del mismo pedido y tipo, y ya estar subida.
  if public.pedido_de_ruta(p_foto) is distinct from p_pedido or privado.tipo_evidencia(p_foto) is distinct from p_tipo
     or not exists (select 1 from storage.objects where bucket_id = 'evidencias' and name = p_foto) then
    raise exception 'Primero sube la foto de la evidencia.';
  end if;
  if p_tipo = 'entrega' and coalesce(char_length(btrim(p_recibio)), 0) < 2 then
    raise exception 'Escribe el nombre de quien recibió el pedido.';
  end if;

  if p_tipo = 'entrega' and nullif(btrim(p_codigo), '') is not null then
    select codigo into v_codigo from privado.codigos_entrega where pedido_id = p_pedido;
    if v_codigo is null or v_codigo <> btrim(p_codigo) then
      raise exception 'El código de entrega no coincide. Pídele al cliente el código que ve en su app.';
    end if;
    v_ok_codigo := true;
  end if;

  insert into public.evidencias_reparto as e
    (pedido_id, tipo, repartidor_id, foto_ruta, recibio, prendas, nota, latitud, longitud, precision_m, codigo_verificado)
  values (p_pedido, p_tipo, auth.uid(), p_foto, nullif(btrim(p_recibio), ''), p_prendas, nullif(btrim(p_nota), ''),
          p_latitud, p_longitud, p_precision, v_ok_codigo)
  on conflict (pedido_id, tipo) do update
    set repartidor_id = excluded.repartidor_id, foto_ruta = excluded.foto_ruta, recibio = excluded.recibio,
        prendas = excluded.prendas, nota = excluded.nota, latitud = excluded.latitud, longitud = excluded.longitud,
        precision_m = excluded.precision_m, codigo_verificado = excluded.codigo_verificado, fecha = now()
  returning * into v_ev;
  return v_ev;
end $$;

-- ---------------------------------------------------------------------
-- 6. Cambio de estado: el repartidor necesita evidencia para cerrar cada
--    tramo. (Copia de la migración 8 con la validación agregada.)
-- ---------------------------------------------------------------------
create or replace function public.cambiar_estado_pedido(p_pedido uuid, p_nuevo text, p_comentario text default null)
returns public.pedidos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_es_rep boolean := public.es_repartidor();
  v_ruta boolean;
  v_aceptada boolean;
begin
  perform privado.exigir_activo();
  if not (public.es_staff() or v_es_rep) then
    raise exception using errcode = '42501', message = 'No tienes permiso para cambiar el estado de pedidos.';
  end if;
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found then
    raise exception 'Pedido no encontrado.';
  end if;

  v_ruta := (v_ped.estado, p_nuevo) in (
    ('recibido', 'en_recoleccion'), ('confirmado', 'en_recoleccion'),
    ('en_recoleccion', 'en_revision'), ('en_recoleccion', 'en_produccion'),
    ('listo', 'en_camino'), ('en_camino', 'entregado'));

  if not v_ruta and (v_ped.estado, p_nuevo) not in (
      ('recibido', 'en_revision'), ('confirmado', 'en_produccion'),
      ('en_produccion', 'listo'), ('listo', 'entregado')) then
    raise exception 'No se puede pasar de "%" a "%" con esta acción.',
      public.etiqueta_estado(v_ped.estado), public.etiqueta_estado(p_nuevo);
  end if;

  if v_es_rep then
    if v_ped.repartidor_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Este servicio está asignado a otro repartidor.';
    end if;
    if not v_ruta then
      raise exception using errcode = '42501', message = 'Como repartidor solo actualizas la recolección y la entrega.';
    end if;
    if v_ped.estado = 'en_recoleccion'
       and not exists (select 1 from public.evidencias_reparto where pedido_id = p_pedido and tipo = 'recoleccion') then
      raise exception 'Antes de dejar la ropa en sucursal registra la evidencia de recolección (foto).';
    end if;
    if p_nuevo = 'entregado'
       and not exists (select 1 from public.evidencias_reparto where pedido_id = p_pedido and tipo = 'entrega') then
      raise exception 'Antes de confirmar la entrega registra la evidencia (foto y quién recibió).';
    end if;
  elsif not public.es_admin() then
    if v_ped.empleado_asignado_id is null and p_nuevo in ('en_revision', 'en_recoleccion') then
      v_ped.empleado_asignado_id := auth.uid(); -- el empleado toma el pedido
    elsif v_ped.empleado_asignado_id is distinct from auth.uid() then
      raise exception using errcode = '42501', message = 'Este pedido está asignado a otra persona.';
    end if;
  end if;

  if v_ruta then
    if not v_ped.requiere_entrega then
      raise exception 'Este pedido no es a domicilio: se recibe y entrega en sucursal.';
    end if;
    if p_nuevo in ('en_recoleccion', 'en_camino') and v_ped.repartidor_id is null then
      raise exception 'Asigna un repartidor antes de iniciar la ruta.';
    end if;
  end if;
  if (v_ped.estado, p_nuevo) = ('listo', 'entregado') and v_ped.requiere_entrega and v_ped.repartidor_id is not null then
    raise exception 'Este pedido es a domicilio: márcalo "En camino" y el repartidor confirma la entrega.';
  end if;

  if v_ped.estado = 'en_recoleccion' then
    v_aceptada := exists (select 1 from public.cotizaciones where pedido_id = p_pedido and estado = 'aceptada');
    if p_nuevo = 'en_produccion' and not v_aceptada then
      raise exception 'El pedido aún no tiene cotización aceptada: al llegar a sucursal pasa a revisión.';
    end if;
    if p_nuevo = 'en_revision' and v_aceptada then
      raise exception 'El pedido ya tiene cotización aceptada: al llegar a sucursal pasa a producción.';
    end if;
  end if;

  perform set_config('app.comentario', coalesce(p_comentario, ''), true);
  update public.pedidos
  set estado = p_nuevo, empleado_asignado_id = v_ped.empleado_asignado_id
  where id = p_pedido
  returning * into v_ped;
  perform set_config('app.comentario', '', true);
  return v_ped;
end $$;

-- ---------------------------------------------------------------------
-- 7. Informar transferencia con comprobante opcional
-- ---------------------------------------------------------------------
drop function if exists public.informar_pago(uuid, text, numeric);

create or replace function public.informar_pago(p_pedido uuid, p_referencia text, p_monto numeric, p_comprobante text default null)
returns public.pagos language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  v_ped public.pedidos;
  v_pago public.pagos;
  v_metodo public.metodos_pago;
  v_comp text := nullif(btrim(p_comprobante), '');
begin
  perform privado.exigir_activo();
  select * into v_ped from public.pedidos where id = p_pedido for update;
  if not found or v_ped.cliente_id <> auth.uid() then
    raise exception using errcode = '42501', message = 'Pedido no encontrado.';
  end if;
  select * into v_metodo from public.metodos_pago where clave = v_ped.metodo_pago;
  if not v_metodo.requiere_referencia then
    raise exception 'Con "%" el pago se registra al entregar; no hace falta informarlo.', v_metodo.nombre;
  end if;
  if v_ped.estado not in ('confirmado', 'en_recoleccion', 'en_produccion', 'listo', 'en_camino', 'entregado') or v_ped.total <= 0 then
    raise exception 'Podrás pagar cuando aceptes la cotización.';
  end if;
  if coalesce(char_length(btrim(p_referencia)), 0) < 4 then
    raise exception 'Escribe la referencia o clave de rastreo de la transferencia.';
  end if;
  if p_monto is null or p_monto <= 0 then
    raise exception 'El monto debe ser mayor que cero.';
  end if;
  if p_monto > privado.saldo_pedido(p_pedido, true) then
    raise exception 'El monto supera el saldo pendiente (%).', to_char(privado.saldo_pedido(p_pedido, true), 'FM999,999,990.00');
  end if;
  if v_comp is not null and (public.pedido_de_ruta(v_comp) is distinct from p_pedido
       or privado.tipo_evidencia(v_comp) is distinct from 'comprobante'
       or not exists (select 1 from storage.objects where bucket_id = 'evidencias' and name = v_comp)) then
    raise exception 'No se encontró la imagen del comprobante. Vuelve a adjuntarla.';
  end if;

  insert into public.pagos (pedido_id, monto, metodo, referencia, estado, registrado_por, comprobante_ruta)
  values (p_pedido, round(p_monto, 2), v_ped.metodo_pago, btrim(p_referencia), 'pendiente', auth.uid(), v_comp)
  returning * into v_pago;
  return v_pago;
end $$;

-- ---------------------------------------------------------------------
-- 8. Permisos y Realtime
-- ---------------------------------------------------------------------
revoke execute on function privado.tipo_evidencia(text) from public, anon, authenticated;
-- Las políticas de Storage se evalúan con el rol del usuario: necesita
-- poder ejecutar la función de la política (security definer, solo
-- devuelve sí/no).
revoke execute on function public.puede_subir_evidencia(text) from public, anon;
grant execute on function public.puede_subir_evidencia(text) to authenticated;

revoke execute on function public.codigo_entrega(uuid),
  public.registrar_evidencia(uuid, text, text, text, integer, text, double precision, double precision, double precision, text),
  public.informar_pago(uuid, text, numeric, text)
  from public, anon;
grant execute on function public.codigo_entrega(uuid),
  public.registrar_evidencia(uuid, text, text, text, integer, text, double precision, double precision, double precision, text),
  public.informar_pago(uuid, text, numeric, text),
  public.cambiar_estado_pedido(uuid, text, text)
  to authenticated;

alter table privado.codigos_entrega enable row level security; -- solo lo leen las funciones del servidor
revoke all on privado.codigos_entrega from public, anon, authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (select 1 from pg_publication_tables
                     where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'evidencias_reparto') then
    alter publication supabase_realtime add table public.evidencias_reparto;
  end if;
end $$;
