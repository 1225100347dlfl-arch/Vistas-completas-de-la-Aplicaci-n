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
