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
