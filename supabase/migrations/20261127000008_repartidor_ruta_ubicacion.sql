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
