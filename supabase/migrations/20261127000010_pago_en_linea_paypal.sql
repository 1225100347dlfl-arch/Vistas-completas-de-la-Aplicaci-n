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
