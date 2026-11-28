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
