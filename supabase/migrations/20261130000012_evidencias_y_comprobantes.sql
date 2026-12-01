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
