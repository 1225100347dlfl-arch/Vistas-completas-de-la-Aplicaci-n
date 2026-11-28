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
