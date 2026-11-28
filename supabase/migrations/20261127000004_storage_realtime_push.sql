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
