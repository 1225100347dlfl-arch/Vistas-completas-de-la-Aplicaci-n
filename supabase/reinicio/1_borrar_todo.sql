-- =====================================================================
-- REINICIO DESDE CERO del proyecto de Supabase de LavaYa.
--
-- ¡OJO! Borra TODAS las tablas de LavaYa, sus datos y TODAS las cuentas de
-- usuario (auth.users). Úsalo solo para empezar de nuevo.
-- Conserva la conexión de notificaciones push (push_url y push_secret) para
-- no tener que volver a capturarla.
--
-- Después de esto ejecuta 2_todas_las_migraciones.sql y luego
-- 3_restaurar_push.sql.
-- =====================================================================

-- 1) Respaldo de la conexión push (si existe)
drop table if exists public._respaldo_ajustes;
do $$
begin
  if to_regclass('privado.ajustes') is not null then
    create table public._respaldo_ajustes as
      select clave, valor from privado.ajustes where clave in ('push_url', 'push_secret');
  end if;
end $$;

-- 2) Tareas programadas de LavaYa
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname like 'lavaya-%';
exception when others then
  raise notice 'pg_cron no está activo; nada que quitar.';
end $$;

-- 3) Disparadores sobre auth.users
drop trigger if exists al_crear_usuario on auth.users;
drop trigger if exists al_cambiar_correo on auth.users;

-- 4) Tablas, secuencia y funciones de LavaYa
drop table if exists
  public.ubicaciones_repartidor, public.actividad, public.archivos, public.calificaciones,
  public.comentarios_pedido, public.cotizacion_detalles, public.cotizaciones, public.detalles_pedido,
  public.historial_pedidos, public.notificaciones, public.pagos, public.dispositivos,
  public.pedidos, public.direcciones, public.servicios, public.metodos_pago, public.configuracion,
  public.perfiles, public.roles
  cascade;
drop sequence if exists public.pedidos_numero_seq;

do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as firma
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    left join pg_depend d on d.objid = p.oid and d.deptype = 'e'
    where n.nspname = 'public' and d.objid is null
  loop
    execute 'drop function if exists ' || r.firma || ' cascade';
  end loop;
end $$;

drop schema if exists privado cascade;

-- 5) Políticas del bucket de archivos (el bucket se conserva)
drop policy if exists archivos_pedidos_leer on storage.objects;
drop policy if exists archivos_pedidos_subir on storage.objects;
drop policy if exists archivos_pedidos_borrar on storage.objects;

-- 6) Cuentas de usuario de prueba
delete from auth.users;

select 'Listo: base de LavaYa vacía. Ahora ejecuta 2_todas_las_migraciones.sql' as resultado;
