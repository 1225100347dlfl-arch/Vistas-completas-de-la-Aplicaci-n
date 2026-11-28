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
