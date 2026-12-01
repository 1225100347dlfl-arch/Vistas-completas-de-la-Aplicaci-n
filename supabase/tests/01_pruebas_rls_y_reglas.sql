-- =====================================================================
-- Pruebas de seguridad (RLS, privilegios) y reglas de negocio.
-- Se ejecuta con psql contra una base con las migraciones aplicadas:
--   psql -v ON_ERROR_STOP=1 -d <base> -f supabase/tests/01_pruebas_rls_y_reglas.sql
-- En Supabase se puede ejecutar en una rama (branch) o en un proyecto de
-- pruebas, NUNCA en producción: crea usuarios de prueba.
-- Al final imprime el resumen y falla si alguna prueba falló.
-- =====================================================================
\set QUIET on
\pset format unaligned
\pset tuples_only on

create schema if not exists t;
create table if not exists t.resultados (n serial, ok boolean, prueba text, detalle text);
truncate t.resultados;
grant usage on schema t to anon, authenticated, service_role;
grant all on t.resultados to anon, authenticated, service_role;
grant usage on all sequences in schema t to anon, authenticated, service_role;

create or replace function t.ok(p_cond boolean, p_prueba text) returns void
language plpgsql as $$
begin
  insert into t.resultados (ok, prueba) values (coalesce(p_cond, false), p_prueba);
end $$;

-- Ejecuta SQL y comprueba que falla (opcionalmente con un texto en el mensaje).
create or replace function t.falla(p_sql text, p_prueba text, p_texto text default null) returns void
language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    insert into t.resultados (ok, prueba, detalle)
    values (p_texto is null or position(lower(p_texto) in lower(sqlerrm)) > 0, p_prueba, sqlerrm);
    return;
  end;
  insert into t.resultados (ok, prueba, detalle) values (false, p_prueba, 'NO falló');
end $$;

-- Ejecuta SQL y comprueba que NO falla.
create or replace function t.pasa(p_sql text, p_prueba text) returns void
language plpgsql as $$
begin
  execute p_sql;
  insert into t.resultados (ok, prueba) values (true, p_prueba);
exception when others then
  insert into t.resultados (ok, prueba, detalle) values (false, p_prueba, sqlerrm);
end $$;

-- Cuántas filas afecta una sentencia (UPDATE/DELETE) bajo RLS.
create or replace function t.filas(p_sql text) returns integer
language plpgsql as $$
declare n integer;
begin
  execute p_sql;
  get diagnostics n = row_count;
  return n;
end $$;

grant execute on all functions in schema t to anon, authenticated, service_role;

-- ---------------------------------------------------------------------
-- Usuarios de prueba (como si se registraran por Supabase Auth)
-- ---------------------------------------------------------------------
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000a1', 'admin@prueba.mx', '{"nombre":"Ana","apellidos":"Admin"}'),
  ('00000000-0000-0000-0000-0000000000e1', 'empleado@prueba.mx', '{"nombre":"Eli","apellidos":"Empleado"}'),
  ('00000000-0000-0000-0000-0000000000e2', 'empleado2@prueba.mx', '{"nombre":"Beto","apellidos":"Empleado"}'),
  ('00000000-0000-0000-0000-0000000000c1', 'cliente1@prueba.mx', '{"nombre":"Carla","apellidos":"Uno","telefono":"4181234567","acepto_terminos":true}'),
  -- Intenta registrarse como administrador manipulando los metadatos:
  ('00000000-0000-0000-0000-0000000000c2', 'cliente2@prueba.mx', '{"nombre":"Hugo","rol":"Administrador","rol_id":1,"nivel":"administrador"}')
on conflict do nothing;

select t.ok((select r.nivel from public.perfiles p join public.roles r on r.id = p.rol_id
             where p.id = '00000000-0000-0000-0000-0000000000c2') = 'cliente',
            'Registro público siempre asigna Cliente aunque la petición pida Administrador');
select t.ok((select acepto_terminos_en is not null and telefono = '4181234567' from public.perfiles
             where id = '00000000-0000-0000-0000-0000000000c1'), 'Registro guarda teléfono y aceptación de términos');

-- El instalador promueve al primer administrador desde el editor SQL.
select privado.promover_a_administrador('admin@prueba.mx');
update public.perfiles set rol_id = (select id from public.roles where nombre = 'Empleado')
  where id in ('00000000-0000-0000-0000-0000000000e1', '00000000-0000-0000-0000-0000000000e2');

-- ---------------------------------------------------------------------
-- Sin sesión (anon)
-- ---------------------------------------------------------------------
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);
select t.falla('select * from public.pedidos', 'anon no puede leer pedidos', 'permission denied');
select t.falla('select * from public.perfiles', 'anon no puede leer perfiles', 'permission denied');
select t.falla('select public.resumen_dashboard()', 'anon no puede ejecutar RPC', 'permission denied');
reset role;

-- ---------------------------------------------------------------------
-- Cliente 1 crea un pedido
-- ---------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);

select t.pasa($$insert into public.direcciones (alias, direccion, ciudad, estado, codigo_postal, predeterminada)
               values ('Casa', 'Calle Hidalgo 45, Col. Centro', 'Dolores Hidalgo', 'Guanajuato', '37800', true)$$,
              'Cliente agrega su dirección');
select t.falla($$insert into public.direcciones (alias, direccion, ciudad, estado, codigo_postal)
               values ('Mala', 'Calle 1 de prueba', 'X', 'Y', '12')$$, 'Código postal inválido se rechaza', 'direcciones_cp_valido');

select t.falla($$insert into public.pedidos (comentarios, estado) values ('x', 'recibido')$$,
               'Cliente no puede crear un pedido con estado distinto a borrador', 'permission denied');
select t.falla($$insert into public.pedidos (comentarios, cliente_id) values ('x', '00000000-0000-0000-0000-0000000000c2')$$,
               'Cliente no puede crear pedidos a nombre de otro', 'permission denied');
select t.falla($$insert into public.pedidos (comentarios, prioridad) values ('x', 'urgente')$$,
               'Cliente no puede fijar prioridad', 'permission denied');

insert into public.pedidos (comentarios, fecha_entrega_deseada, requiere_entrega, direccion_id, fecha_recoleccion, notas_repartidor)
values ('Ropa de la semana', current_date + 5, true, (select id from public.direcciones limit 1), now() + interval '1 day', 'Tocar el timbre');
select t.ok((select count(*) = 1 and bool_and(estado = 'borrador') from public.pedidos), 'Cliente crea un pedido en borrador');

select set_config('t.p1', (select id::text from public.pedidos limit 1), false);

select t.falla(format($$select public.enviar_pedido(%L)$$, current_setting('t.p1')),
               'No se puede enviar un pedido sin detalles', 'al menos un servicio');

select t.pasa(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad, material, acabado)
                       values (%L, (select id from public.servicios where nombre = 'Solo lavado'), 6, 'Algodón', 'Doblado')$$,
                     current_setting('t.p1')), 'Cliente agrega detalle 1');
select t.pasa(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad, tamano, especificaciones)
                       values (%L, (select id from public.servicios where nombre = 'Edredones y cobijas'), 2, 'Matrimonial', 'Sin suavizante')$$,
                     current_setting('t.p1')), 'Cliente agrega detalle 2');
select t.falla(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
                        values (%L, (select id from public.servicios where nombre = 'Planchado'), 0)$$,
                      current_setting('t.p1')), 'Cantidad cero se rechaza', 'check');
select t.falla(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad, precio_unitario_aprobado)
                        values (%L, (select id from public.servicios where nombre = 'Planchado'), 1, 1)$$,
                      current_setting('t.p1')), 'Cliente no puede poner precio aprobado', 'permission denied');
select t.falla(format($$update public.pedidos set estado = 'recibido' where id = %L$$, current_setting('t.p1')),
               'Cliente no puede cambiar el estado con UPDATE directo', 'permission denied');
select t.falla(format($$update public.pedidos set total = 1 where id = %L$$, current_setting('t.p1')),
               'Cliente no puede modificar totales', 'permission denied');
select t.falla($$update public.perfiles set rol_id = 1 where id = auth.uid()$$,
               'Usuario no puede cambiar su propio rol', 'permission denied');
select t.falla($$select public.admin_actualizar_usuario(auth.uid(), 'C', 'U', null, 1, 'activo')$$,
               'Cliente no puede usar la RPC de administración de usuarios', 'administrador');
select t.ok(t.filas($$update public.perfiles set telefono = '4180000000' where id = auth.uid()$$) = 1,
            'Cliente edita su teléfono');
select t.ok(t.filas($$update public.perfiles set nombre = 'Hackeo' where id = '00000000-0000-0000-0000-0000000000c2'$$) = 0,
            'Cliente no puede editar el perfil de otro');
select t.ok((select count(*) from public.perfiles) = 1, 'Cliente solo ve su propio perfil');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.ok((select count(*) from public.pedidos) = 0, 'El personal no ve borradores de los clientes');
reset role;

-- Un servicio desactivado no se puede agregar
update public.servicios set estado_activo = false where nombre = 'Tintorería';
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.falla(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
                        values (%L, (select id from public.servicios where nombre = 'Tintorería'), 1)$$,
                      current_setting('t.p1')), 'Servicio inactivo se rechaza en pedidos', 'no está disponible');

-- ---------------------------------------------------------------------
-- Cliente 2 no ve ni toca lo ajeno
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', false);
select t.ok((select count(*) from public.pedidos) = 0, 'Cliente 2 no ve pedidos ajenos');
select t.ok((select count(*) from public.detalles_pedido) = 0, 'Cliente 2 no ve detalles ajenos');
select t.ok((select count(*) from public.direcciones) = 0, 'Cliente 2 no ve direcciones ajenas');
select t.falla(format($$insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
                        values (%L, (select id from public.servicios where nombre = 'Planchado'), 1)$$,
                      current_setting('t.p1')), 'Cliente 2 no puede agregar detalles a pedido ajeno', 'row-level security');
select t.falla(format($$select public.enviar_pedido(%L)$$, current_setting('t.p1')),
               'Cliente 2 no puede enviar pedido ajeno', 'no encontrado');
select t.ok(t.filas(format($$delete from public.pedidos where id = %L$$, current_setting('t.p1'))) = 0,
            'Cliente 2 no puede borrar pedido ajeno');
select t.falla(format($$insert into storage.objects (bucket_id, name) values ('archivos-pedidos', %L)$$,
                      current_setting('t.p1') || '/intruso.pdf'),
               'Cliente 2 no puede subir archivos al pedido ajeno', 'row-level security');

-- ---------------------------------------------------------------------
-- Cliente 1: archivos y envío
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.pasa(format($$insert into storage.objects (bucket_id, name) values ('archivos-pedidos', %L)$$,
                     current_setting('t.p1') || '/foto.jpg'), 'Cliente sube archivo a su pedido (Storage)');
select t.pasa(format($$insert into public.archivos (pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
                       values (%L, 'mancha.jpg', %L, 'image/jpeg', 204800)$$,
                     current_setting('t.p1'), current_setting('t.p1') || '/foto.jpg'), 'Cliente registra metadatos del archivo');
select t.falla(format($$insert into public.archivos (pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
                        values (%L, 'virus.exe', %L, 'application/x-msdownload', 100)$$,
                      current_setting('t.p1'), current_setting('t.p1') || '/v.exe'), 'Extensión no permitida se rechaza', 'no permitido');
select t.falla(format($$insert into public.archivos (pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
                        values (%L, 'foto.png', %L, 'application/pdf', 100)$$,
                      current_setting('t.p1'), current_setting('t.p1') || '/x.png'), 'MIME que no coincide con la extensión se rechaza', 'no coincide');
select t.falla(format($$insert into public.archivos (pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
                        values (%L, 'grande.pdf', %L, 'application/pdf', 52428800)$$,
                      current_setting('t.p1'), current_setting('t.p1') || '/g.pdf'), 'Archivo mayor al límite se rechaza', 'límite');

select t.ok((public.estimar_entrega_pedido(current_setting('t.p1')::uuid) ->> 'estado') = 'estimada'
            and (public.estimar_entrega_pedido(current_setting('t.p1')::uuid) ->> 'fecha')::date > current_date,
            'Estimador devuelve fecha con datos reales');
select t.ok((public.estimar_entrega_pedido(current_setting('t.p1')::uuid) ->> 'horas_en_cola') is null,
            'Estimador no expone la cola al cliente');

select t.pasa(format($$select public.enviar_pedido(%L)$$, current_setting('t.p1')), 'Cliente envía su pedido');
select t.ok((select estado = 'recibido' and fecha_envio is not null and direccion_entrega like 'Calle Hidalgo%'
             from public.pedidos where id = current_setting('t.p1')::uuid), 'Pedido queda recibido con dirección de entrega');
select t.ok(t.filas(format($$update public.detalles_pedido set cantidad = 99 where pedido_id = %L$$, current_setting('t.p1'))) = 0,
            'Detalles no se editan después de enviar');
select t.ok(t.filas(format($$update public.pedidos set comentarios = 'cambio' where id = %L$$, current_setting('t.p1'))) = 0,
            'Pedido enviado ya no es editable por el cliente');
select t.falla(format($$select public.enviar_pedido(%L)$$, current_setting('t.p1')), 'No se envía dos veces', 'ya fue enviado');
select t.falla(format($$select public.crear_cotizacion(%L, '[]', null)$$, current_setting('t.p1')),
               'Cliente no puede crear cotizaciones', 'personal autorizado');
select t.falla(format($$select public.asignar_prioridad(%L, 'urgente')$$, current_setting('t.p1')),
               'Cliente no puede cambiar la prioridad', 'administración');
reset role;

select t.ok((select count(*) from public.historial_pedidos where pedido_id = current_setting('t.p1')::uuid) = 2,
            'Historial registra creación y envío');
select t.ok((select count(*) from public.notificaciones where pedido_id = current_setting('t.p1')::uuid and tipo = 'pedido_nuevo') = 3,
            'Nuevo pedido notifica a administración y empleados (3 personas)');

-- ---------------------------------------------------------------------
-- Empleado: revisión y cotización
-- ---------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.ok((select count(*) from public.pedidos) = 1, 'Empleado ve los pedidos enviados');
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'entregado')$$, current_setting('t.p1')),
               'Transición inválida recibido → entregado se rechaza', 'no se puede pasar');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'en_revision', 'Revisando prendas')$$, current_setting('t.p1')),
              'Empleado pasa el pedido a revisión');
select t.ok((select empleado_asignado_id = auth.uid() from public.pedidos where id = current_setting('t.p1')::uuid),
            'El empleado que revisa queda asignado');
select t.falla(format($$select public.cancelar_pedido(%L, 'porque sí')$$, current_setting('t.p1')),
               'Empleado no puede cancelar pedidos', 'permiso');
select t.falla(format($$select public.crear_cotizacion(%L, '[{"detalle_id":"00000000-0000-0000-0000-000000000000","precio_unitario":1}]', null)$$,
                      current_setting('t.p1')), 'Cotización con detalles que no son del pedido se rechaza', 'exactamente');
select t.falla(format($$select public.crear_cotizacion(%L, (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', -5)) from public.detalles_pedido where pedido_id = %L), null)$$,
                      current_setting('t.p1'), current_setting('t.p1')), 'Precios negativos se rechazan', 'cero o mayores');
select t.pasa(format($$select public.crear_cotizacion(%L,
                (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', case when cantidad = 6 then 30 else 110 end))
                 from public.detalles_pedido where pedido_id = %L), 'Incluye desmanchado')$$,
                current_setting('t.p1'), current_setting('t.p1')), 'Empleado crea cotización v1');
select t.ok((select precio_estimado = 400 and version = 1 from public.cotizaciones where pedido_id = current_setting('t.p1')::uuid),
            'Precio estimado = suma de cantidad × precio (6×30 + 2×110 = 400)');
select t.pasa(format($$select public.crear_cotizacion(%L,
                (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', case when cantidad = 6 then 28 else 100 end))
                 from public.detalles_pedido where pedido_id = %L), 'Con descuento')$$,
                current_setting('t.p1'), current_setting('t.p1')), 'Empleado crea cotización v2');
select t.ok((select string_agg(version || ':' || estado, ',' order by version) = '1:reemplazada,2:enviada'
             from public.cotizaciones where pedido_id = current_setting('t.p1')::uuid), 'v1 queda reemplazada y v2 vigente (historial de versiones)');
select t.falla($$update public.cotizaciones set precio_estimado = 1$$, 'Nadie edita cotizaciones con UPDATE directo', 'permission denied');
select t.ok((select count(*) from public.pedidos where empleado_asignado_id = auth.uid()) = 1, 'Dashboard empleado: pedido asignado');
reset role;

-- El otro empleado no puede operar el pedido asignado
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e2","role":"authenticated"}', false);
select t.falla(format($$select public.crear_cotizacion(%L, (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', 1)) from public.detalles_pedido where pedido_id = %L), null)$$,
                      current_setting('t.p1'), current_setting('t.p1')), 'Otro empleado no puede cotizar un pedido ajeno', 'asignado');

-- ---------------------------------------------------------------------
-- Cliente: rechaza v2, acepta v3
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', false);
select t.falla(format($$select public.responder_cotizacion((select id from public.cotizaciones where pedido_id = %L and version = 2), true)$$,
                      current_setting('t.p1')), 'Cliente 2 no puede responder una cotización ajena');
select t.ok((select count(*) from public.cotizaciones) = 0, 'Cliente 2 no ve cotizaciones ajenas');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select set_config('t.c2', (select id::text from public.cotizaciones where version = 2), false);
select t.falla(format($$select public.responder_cotizacion((select id from public.cotizaciones where version = 1), true)$$),
               'No se puede aceptar una versión reemplazada', 'ya no está vigente');
select t.pasa(format($$select public.responder_cotizacion(%L, false, 'Muy caro')$$, current_setting('t.c2')), 'Cliente rechaza v2');
select t.ok((select estado = 'en_revision' from public.pedidos), 'Al rechazar, el pedido vuelve a revisión');
select t.ok((select usuario_respuesta = auth.uid() and fecha_respuesta is not null from public.cotizaciones where version = 2),
            'Se guarda quién respondió y cuándo');
reset role;

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select public.crear_cotizacion(current_setting('t.p1')::uuid,
  (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', case when cantidad = 6 then 25 else 90 end))
   from public.detalles_pedido where pedido_id = current_setting('t.p1')::uuid), 'Última oferta');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select set_config('t.c3', (select id::text from public.cotizaciones where version = 3), false);
select t.pasa(format($$select public.responder_cotizacion(%L, true)$$, current_setting('t.c3')), 'Cliente acepta v3');
select t.falla(format($$select public.responder_cotizacion(%L, true)$$, current_setting('t.c3')),
               'No se puede aceptar dos veces la misma cotización', 'ya fue aceptada');
select t.ok((select estado = 'confirmado' and total = 330 and subtotal = 330 from public.pedidos),
            'Pedido confirmado con total aprobado consistente (6×25 + 2×90 = 330)');
select t.ok((select bool_and(precio_unitario_aprobado is not null and subtotal = cantidad * precio_unitario_aprobado)
             from public.detalles_pedido), 'Precios aprobados copiados a cada detalle');
select t.falla(format($$select public.cancelar_pedido(%L, 'Me arrepentí')$$, current_setting('t.p1')),
               'Cliente no puede cancelar un pedido confirmado', 'no se puede cancelar');
reset role;

select t.falla(format($$update public.cotizaciones set observaciones = 'x' where id = %L$$, current_setting('t.c3')),
               'Una cotización aceptada no se modifica (ni como superusuario)', 'no se puede modificar');
select t.falla($$delete from public.cotizaciones$$, 'Las cotizaciones no se eliminan', 'no se eliminan');
select t.falla($$delete from public.historial_pedidos$$, 'El historial no se elimina', 'no se puede modificar');
select t.falla(format($$update public.pedidos set estado = 'entregado' where id = %L$$, current_setting('t.p1')),
               'La base rechaza transiciones inválidas incluso sin la app', 'no permitido');

-- ---------------------------------------------------------------------
-- Producción, fecha, entrega, calificación
-- ---------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.pasa(format($$select public.confirmar_fecha_entrega(%L, current_date + 2)$$, current_setting('t.p1')), 'Empleado confirma fecha de entrega');
select t.falla(format($$select public.confirmar_fecha_entrega(%L, current_date - 1)$$, current_setting('t.p1')), 'Fecha pasada se rechaza', 'posterior');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'en_produccion')$$, current_setting('t.p1')), 'En producción');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'listo')$$, current_setting('t.p1')), 'Listo para entregar');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'entregado')$$, current_setting('t.p1')), 'Entregado');
select t.falla(format($$insert into public.archivos (pedido_id, nombre_original, ruta_storage, tipo_archivo, tamano_bytes)
                        values (%L, 'tarde.pdf', %L, 'application/pdf', 100)$$,
                      current_setting('t.p1'), current_setting('t.p1') || '/t.pdf'), 'No se adjuntan archivos a pedidos entregados');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.pasa(format($$select public.calificar_pedido(%L, 5, 'Excelente')$$, current_setting('t.p1')), 'Cliente califica');
select t.falla(format($$select public.calificar_pedido(%L, 4)$$, current_setting('t.p1')), 'Solo se califica una vez', 'ya fue calificado');
select t.ok((select string_agg(tipo, ',' order by fecha_creacion) from public.notificaciones)
            = 'pedido_revision,cotizacion_nueva,cotizacion_nueva,cotizacion_nueva,cambio_fecha,pedido_produccion,pedido_listo,pedido_entregado',
            'El cliente recibió una notificación por cada evento del personal, sin duplicados ni avisos de sus propias acciones');
select t.ok((select count(*) from public.historial_pedidos) = 10, 'Historial completo de 10 cambios');
select t.ok(public.marcar_notificaciones_leidas() = 8, 'Marcar todas como leídas');
select t.ok((public.resumen_dashboard() ->> 'no_leidas')::int = 0, 'Contador de no leídas en 0');
select t.falla($$update public.notificaciones set titulo = 'x'$$, 'Notificaciones no se editan directo', 'permission denied');

-- Repetir pedido con un servicio que ya no está activo
reset role;
update public.servicios set estado_activo = false where nombre = 'Edredones y cobijas';
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select set_config('t.rep', public.repetir_pedido(current_setting('t.p1')::uuid)::text, false);
select t.ok((current_setting('t.rep')::jsonb ->> 'copiados')::int = 1
            and (current_setting('t.rep')::jsonb -> 'omitidos') ? 'Edredones y cobijas', 'Repetir pedido revalida servicios activos');
select set_config('t.p2', current_setting('t.rep')::jsonb ->> 'pedido_id', false);
select t.falla(format($$select public.enviar_pedido(%L)$$, current_setting('t.p2')),
               'Pedido repetido a domicilio exige nueva fecha de recolección', 'fecha y hora de recolección');
select t.falla(format($$update public.pedidos set fecha_recoleccion = now() + interval '5 minutes' where id = %L$$, current_setting('t.p2'))
               || format($$; select public.enviar_pedido(%L)$$, current_setting('t.p2')),
               'Recolección con menos de 30 minutos se rechaza', '30 minutos');
update public.pedidos set fecha_recoleccion = now() + interval '2 days' where id = current_setting('t.p2')::uuid;
select t.pasa(format($$select public.enviar_pedido(%L)$$, current_setting('t.p2')), 'Pedido repetido se envía');
select t.pasa(format($$select public.cancelar_pedido(%L, 'Ya no lo necesito')$$, current_setting('t.p2')), 'Cliente cancela pedido recibido');
reset role;
select t.ok((select count(*) from public.notificaciones where pedido_id = current_setting('t.p2')::uuid and tipo = 'pedido_cancelado') = 1,
            'Cancelación del cliente notifica a administración');

-- Dispositivos
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select public.registrar_dispositivo('token-de-prueba-0123456789-abcdef', 'android');
select public.registrar_dispositivo('token-de-prueba-0123456789-abcdef', 'android');
select t.ok((select count(*) from public.dispositivos) = 1, 'Registrar el mismo token dos veces no duplica');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', false);
select public.registrar_dispositivo('token-de-prueba-0123456789-abcdef', 'android');
select t.ok((select count(*) from public.dispositivos) = 1, 'El token cambia de dueño al iniciar sesión con otra cuenta');
reset role;
select t.ok((select usuario_id = '00000000-0000-0000-0000-0000000000c2' from public.dispositivos), 'Token reasignado al usuario actual');

-- ---------------------------------------------------------------------
-- Administración
-- ---------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.ok((select count(*) from public.perfiles) = 5, 'Administrador ve a todos los usuarios');
select t.falla($$select public.admin_actualizar_usuario(auth.uid(), 'Ana', 'Admin', null, 3, 'activo')$$,
               'Administrador no puede cambiar su propio rol', 'propio rol');
select t.pasa(format($$select public.asignar_prioridad(%L, 'urgente')$$, current_setting('t.p1')), 'Administrador asigna prioridad');
select t.falla($$delete from public.roles where nombre = 'Cliente'$$, 'No se borran roles del sistema', 'sistema');
select t.falla($$delete from public.roles where nombre = 'Empleado'$$, 'No se borran roles del sistema/asignados', 'no se pueden eliminar');
select t.falla($$update public.roles set activo = false where nombre = 'Cliente'$$, 'No se desactiva el rol Cliente', 'sistema');
select t.pasa($$insert into public.roles (nombre, descripcion, nivel) values ('Planchador', 'Área de planchado', 'empleado')$$, 'Administrador crea un rol');
select t.pasa($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-0000000000e2', 'Beto', 'Empleado', '4189998877',
                (select id from public.roles where nombre = 'Planchador'), 'activo')$$, 'Administrador asigna el rol nuevo');
select t.falla($$delete from public.roles where nombre = 'Planchador'$$, 'No se borra un rol con usuarios', 'usuarios asignados');
select t.pasa($$insert into public.servicios (nombre, unidad) values ('Lavado de tenis', 'par')$$, 'Administrador crea servicio');
select t.ok(t.filas($$update public.servicios set descripcion = 'Tenis de tela' where nombre = 'Lavado de tenis'$$) = 1, 'Administrador edita servicio');
select t.ok(((public.reporte_pedidos(current_date - 1, current_date) -> 'resumen') ->> 'ventas_aprobadas')::numeric = 330,
            'Reporte: ventas aprobadas = solo pedidos con cotización aceptada (no cuenta cancelados ni cotizaciones)');
select t.ok(((public.reporte_pedidos(current_date - 1, current_date) -> 'resumen') ->> 'cobrado')::numeric = 0,
            'Reporte: cobrado = 0 porque no hay pagos confirmados');
select t.pasa($$select public.admin_actualizar_usuario('00000000-0000-0000-0000-0000000000c2', 'Hugo', '', null, 3, 'inactivo')$$,
              'Administrador desactiva un usuario');
select t.falla($$insert into public.pagos (pedido_id, monto) select id, 10 from public.pedidos limit 1$$,
               'Ni el administrador puede registrar pagos desde la app', 'permission denied');
reset role;

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c2","role":"authenticated"}', false);
select t.ok((select count(*) from public.servicios) = 0, 'Usuario inactivo no ve datos');
select t.falla($$insert into public.pedidos (comentarios) values ('x')$$, 'Usuario inactivo no crea pedidos', 'row-level security');
select t.falla($$select public.reporte_pedidos(current_date, current_date)$$, 'Cliente no ve reportes', 'administración');
reset role;

-- ---------------------------------------------------------------------
-- Métodos de pago (migración 6)
-- ---------------------------------------------------------------------
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok((select count(*) from public.metodos_pago where activo) = 3, 'Hay 3 métodos de pago activos (el pago en línea está inactivo)');
select t.falla($$insert into public.pedidos (comentarios, metodo_pago) values ('x', 'pago_en_linea')$$,
               'No se puede elegir un método inactivo', 'no está disponible');
insert into public.pedidos (comentarios, metodo_pago) values ('Pedido con transferencia', 'transferencia');
select set_config('t.p3', (select id::text from public.pedidos where comentarios = 'Pedido con transferencia'), false);
insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
  values (current_setting('t.p3')::uuid, (select id from public.servicios where nombre = 'Solo lavado'), 2);
select public.enviar_pedido(current_setting('t.p3')::uuid);
select t.falla(format($$select public.informar_pago(%L, 'ABC1234', 10)$$, current_setting('t.p3')),
               'No se paga antes de aceptar la cotización', 'aceptes la cotización');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select public.cambiar_estado_pedido(current_setting('t.p3')::uuid, 'en_revision');
select public.crear_cotizacion(current_setting('t.p3')::uuid,
  (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', 50)) from public.detalles_pedido where pedido_id = current_setting('t.p3')::uuid), null);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select public.responder_cotizacion((select id from public.cotizaciones where pedido_id = current_setting('t.p3')::uuid), true);
select t.falla(format($$select public.informar_pago(%L, 'ABC1234', 150)$$, current_setting('t.p3')),
               'No se informa más que el saldo', 'supera el saldo');
select t.falla(format($$select public.informar_pago(%L, 'AB', 60)$$, current_setting('t.p3')),
               'La transferencia exige referencia', 'referencia');
-- Comprobante de transferencia (imagen en el bucket privado "evidencias")
select t.falla(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                      current_setting('t.p3') || '/recoleccion-aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa.jpg'),
               'El cliente no sube fotos de recolección', 'row-level security');
select t.falla(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                      current_setting('t.p3') || '/captura.jpg'),
               'Solo se aceptan nombres de archivo generados por la app', 'row-level security');
select t.falla(format($$select public.informar_pago(%L, 'SPEI-778899', 60, %L)$$, current_setting('t.p3'),
                      current_setting('t.p3') || '/comprobante-bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb.jpg'),
               'No se informa con un comprobante que no se subió', 'comprobante');
select t.pasa(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                     current_setting('t.p3') || '/comprobante-bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb.jpg'),
              'Cliente sube la captura de su transferencia');
select t.pasa(format($$select public.informar_pago(%L, 'SPEI-778899', 60, %L)$$, current_setting('t.p3'),
                     current_setting('t.p3') || '/comprobante-bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb.jpg'),
              'Cliente informa una transferencia');
select t.ok((select comprobante_ruta like '%/comprobante-%' from public.pagos where pedido_id = current_setting('t.p3')::uuid),
            'El pago guarda la ruta del comprobante');
select t.ok((select estado = 'pendiente' from public.pagos where pedido_id = current_setting('t.p3')::uuid),
            'La transferencia queda pendiente (no se marca pagado sin confirmación)');
select t.ok(public.total_pagado(current_setting('t.p3')::uuid) = 0, 'Un pago pendiente no cuenta como pagado');
select t.falla(format($$select public.registrar_pago(%L, 'efectivo', 40)$$, current_setting('t.p3')),
               'El cliente no puede registrar pagos confirmados', 'empleado asignado');
select t.falla(format($$select public.cambiar_metodo_pago(%L, 'efectivo')$$, current_setting('t.p3')),
               'No se cambia el método con un pago en curso', 'ya hay un pago');
select t.falla(format($$insert into public.pagos (pedido_id, monto, estado) values (%L, 100, 'confirmado')$$, current_setting('t.p3')),
               'El cliente no puede insertar pagos directamente', 'permission denied');
select t.falla($$update public.pagos set estado = 'confirmado'$$, 'Nadie confirma pagos con UPDATE directo', 'permission denied');
reset role;
select t.ok((select count(*) from public.notificaciones where pedido_id = current_setting('t.p3')::uuid and tipo = 'pago_pendiente') = 2,
            'Pago por verificar notifica a administración y al empleado asignado');

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e2","role":"authenticated"}', false);
select t.falla(format($$select public.confirmar_pago((select id from public.pagos where pedido_id = %L))$$, current_setting('t.p3')),
               'Un empleado no asignado no confirma pagos', 'empleado asignado');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.pasa(format($$select public.rechazar_pago((select id from public.pagos where pedido_id = %L), 'No aparece en el banco')$$,
              current_setting('t.p3')), 'Empleado rechaza la transferencia');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select public.informar_pago(current_setting('t.p3')::uuid, 'SPEI-112233', 60);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.pasa(format($$select public.confirmar_pago((select id from public.pagos where pedido_id = %L and estado = 'pendiente'))$$,
              current_setting('t.p3')), 'Empleado confirma la transferencia');
select t.ok(public.total_pagado(current_setting('t.p3')::uuid) = 60, 'Pagado = 60 tras confirmar');
select t.falla(format($$select public.registrar_pago(%L, 'efectivo', 50)$$, current_setting('t.p3')),
               'No se registra más que el saldo', 'supera el saldo');
select t.falla(format($$select public.registrar_pago(%L, 'pago_en_linea', 40)$$, current_setting('t.p3')),
               'El pago en línea no se registra a mano', 'no válido');
select t.pasa(format($$select public.registrar_pago(%L, 'efectivo', 40, 'Recibido al entregar')$$, current_setting('t.p3')),
              'Empleado registra el resto en efectivo');
select t.ok(public.total_pagado(current_setting('t.p3')::uuid) = 100, 'Pedido pagado por completo');
reset role;
select t.ok((select string_agg(tipo, ',' order by fecha_creacion, id) from public.notificaciones
             where pedido_id = current_setting('t.p3')::uuid and usuario_id = '00000000-0000-0000-0000-0000000000c1'
               and tipo like 'pago%') like '%pago_rechazado%pago_confirmado%',
            'El cliente recibe aviso de pago rechazado y confirmado');
select t.ok((select titulo from public.notificaciones where clave_unica like 'pago:%:confirmado'
             order by fecha_creacion desc, id desc limit 1) in ('Pedido pagado', 'Pago recibido'), 'Aviso de pedido pagado');
select t.falla($$update public.pagos set referencia = 'x' where estado = 'confirmado'$$,
               'Un pago confirmado no se modifica (ni como superusuario)', 'ya no se puede modificar');
select t.falla($$delete from public.pagos$$, 'Los pagos no se eliminan', 'no se eliminan');
select t.falla($$update public.metodos_pago set activo = true where clave = 'pago_en_linea'$$,
               'El pago en línea no se activa sin integración real', 'configura PayPal');

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.ok((select (e ->> 'cobrado')::numeric from jsonb_array_elements(public.reporte_pagos(current_date - 1, current_date)) e
             where e ->> 'metodo' = 'Transferencia SPEI') = 60, 'Reporte: cobrado por transferencia = 60');
select t.ok(((public.reporte_pedidos(current_date - 1, current_date) -> 'resumen') ->> 'cobrado')::numeric = 100,
            'Reporte general: cobrado = solo pagos confirmados');
select t.pasa($$update public.metodos_pago set descripcion = 'Pago en sucursal o al entregar' where clave = 'efectivo'$$,
              'Administración edita la descripción de un método');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok(t.filas($$update public.metodos_pago set activo = false where clave = 'efectivo'$$) = 0, 'El cliente no edita métodos de pago');
reset role;

-- ---------------------------------------------------------------------
-- Recordatorios, agenda y satisfacción (migración 7)
-- ---------------------------------------------------------------------
set role authenticated;
-- Pedido 4: cotización que el cliente no responde.
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
insert into public.pedidos (comentarios) values ('Pedido sin responder');
select set_config('t.p4', (select id::text from public.pedidos where comentarios = 'Pedido sin responder'), false);
insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
  values (current_setting('t.p4')::uuid, (select id from public.servicios where nombre = 'Planchado'), 5);
select public.enviar_pedido(current_setting('t.p4')::uuid);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select public.cambiar_estado_pedido(current_setting('t.p4')::uuid, 'en_revision');
select public.crear_cotizacion(current_setting('t.p4')::uuid,
  (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', 15)) from public.detalles_pedido where pedido_id = current_setting('t.p4')::uuid), null);
-- Pedido 3: producción, listo y entrega mañana.
select public.cambiar_estado_pedido(current_setting('t.p3')::uuid, 'en_produccion');
select public.cambiar_estado_pedido(current_setting('t.p3')::uuid, 'listo');
select public.confirmar_fecha_entrega(current_setting('t.p3')::uuid, current_date + 1);
select t.falla($$select public.enviar_recordatorios()$$, 'La app no puede disparar recordatorios', 'permission denied');
select t.ok(((public.agenda_entregas(current_date, 7) -> 'dias') -> 1 -> 'pedidos' -> 0 ->> 'numero')::bigint
            = (select numero_pedido from public.pedidos where id = current_setting('t.p3')::uuid),
            'Agenda: el pedido aparece en su día de entrega');
select t.ok(((public.agenda_entregas(current_date, 7) -> 'dias') -> 1 ->> 'horas')::numeric = 2.5,
            'Agenda: horas estimadas del día (2 + 0.25 × 2)');
select t.falla($$select public.agenda_entregas(current_date, 100)$$, 'Agenda limitada a 62 días', '62');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.falla($$select public.agenda_entregas(current_date, 7)$$, 'El cliente no ve la agenda', 'personal');
select t.falla($$select public.resumen_satisfaccion(current_date - 30, current_date)$$, 'El cliente no ve la satisfacción', 'administración');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.ok((public.resumen_satisfaccion(current_date - 30, current_date) ->> 'promedio')::numeric = 5
            and (public.resumen_satisfaccion(current_date - 30, current_date) -> 'distribucion' ->> '5')::int = 1,
            'Satisfacción: promedio y distribución de estrellas');
reset role;

-- Simula el paso del tiempo (solo en la prueba).
select set_config('request.jwt.claims', '', false);
update public.cotizaciones set fecha_creacion = now() - interval '3 days' where pedido_id = current_setting('t.p4')::uuid;
alter table public.historial_pedidos disable trigger historial_proteger;
update public.historial_pedidos set fecha_cambio = now() - interval '2 days'
  where pedido_id = current_setting('t.p3')::uuid and estado_nuevo = 'listo';
alter table public.historial_pedidos enable trigger historial_proteger;
select set_config('t.r1', public.enviar_recordatorios()::text, false);
select t.ok(current_setting('t.r1')::int = 3,
            'Recordatorios: cotización sin responder, pedido listo y entrega de mañana (' || current_setting('t.r1') || ')');
select t.ok(public.enviar_recordatorios() = 0, 'Los recordatorios no se repiten en la siguiente ejecución');
select t.ok((select count(*) from public.notificaciones where tipo = 'recordatorio'
             and usuario_id = '00000000-0000-0000-0000-0000000000c1') = 2, 'El cliente recibe 2 recordatorios');
select t.ok((select count(*) from public.notificaciones where tipo = 'recordatorio'
             and usuario_id = '00000000-0000-0000-0000-0000000000e1' and titulo = 'Entrega mañana') = 1,
            'El empleado recibe el aviso de entrega de mañana');

-- ---------------------------------------------------------------------
-- Recolección y entrega a domicilio: repartidor, ruta y ubicación
-- ---------------------------------------------------------------------
reset role;
select set_config('request.jwt.claims', '', false);
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000d1', 'repartidor1@prueba.mx', '{"nombre":"Raúl","apellidos":"Ruta","telefono":"4189990001"}'),
  ('00000000-0000-0000-0000-0000000000d2', 'repartidor2@prueba.mx', '{"nombre":"Rosa","apellidos":"Ruta"}'),
  ('00000000-0000-0000-0000-0000000000c3', 'cliente3@prueba.mx', '{"nombre":"Iván","apellidos":"Tres"}')
on conflict do nothing;
update public.perfiles set rol_id = (select id from public.roles where nombre = 'Repartidor')
  where id in ('00000000-0000-0000-0000-0000000000d1', '00000000-0000-0000-0000-0000000000d2');
select t.ok((select nivel = 'repartidor' and es_sistema from public.roles where nombre = 'Repartidor'),
            'El rol Repartidor tiene nivel propio y es del sistema');

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.falla($$insert into public.direcciones (alias, direccion, colonia, ciudad, estado, codigo_postal, latitud, longitud)
               values ('Mala', 'Calle Falsa 123', 'Centro', 'Dolores', 'Gto', '37800', 100, 10)$$,
               'Latitud fuera de rango se rechaza', 'direcciones_coordenadas');
select t.falla($$insert into public.direcciones (alias, direccion, ciudad, estado, codigo_postal, latitud)
               values ('Mala', 'Calle Falsa 123', 'Dolores', 'Gto', '37800', 21.15)$$,
               'Latitud sin longitud se rechaza', 'direcciones_coordenadas');
select t.pasa($$insert into public.direcciones (alias, direccion, colonia, ciudad, estado, codigo_postal, latitud, longitud)
               values ('Trabajo', 'Av. Norte 210', 'San Cristóbal', 'Dolores Hidalgo', 'Guanajuato', '37800', 21.156123, -100.934567)$$,
              'Cliente guarda dirección con colonia y ubicación en mapa');
insert into public.pedidos (requiere_entrega, direccion_id, fecha_recoleccion, notas_repartidor)
values (true, (select id from public.direcciones where alias = 'Trabajo'), now() + interval '1 day', 'Dejar en recepción');
select set_config('t.p5', (select id::text from public.pedidos where notas_repartidor = 'Dejar en recepción'), false);
insert into public.detalles_pedido (pedido_id, servicio_id, cantidad)
values (current_setting('t.p5')::uuid, (select id from public.servicios where nombre = 'Solo lavado'), 4);
select t.pasa(format($$select public.enviar_pedido(%L)$$, current_setting('t.p5')), 'Cliente solicita recolección a domicilio');
select t.ok((select precio_estimado = 4 * (select precio_referencia from public.servicios where nombre = 'Solo lavado')
             from public.pedidos where id = current_setting('t.p5')::uuid),
            'Se copia el precio estimado al solicitar');
select t.ok((select latitud_entrega = 21.156123 and longitud_entrega = -100.934567 and direccion_entrega like '%San Cristóbal%'
             from public.pedidos where id = current_setting('t.p5')::uuid),
            'Se copian colonia y coordenadas de la dirección al pedido');
select t.falla(format($$update public.pedidos set precio_estimado = 1 where id = %L$$, current_setting('t.p5')),
               'Cliente no puede cambiar el precio estimado', 'permission denied');
select t.falla(format($$update public.pedidos set repartidor_id = '00000000-0000-0000-0000-0000000000d1' where id = %L$$, current_setting('t.p5')),
               'Cliente no puede asignarse repartidor', 'permission denied');

-- El repartidor no ve nada que no tenga asignado
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
select t.ok((select count(*) from public.pedidos) = 0, 'Repartidor sin asignaciones no ve pedidos');
select t.ok(public.mis_servicios() = '[]'::jsonb, 'Repartidor sin asignaciones no tiene servicios');
select t.ok((select count(*) from public.perfiles) = 1, 'Repartidor solo ve su propio perfil');
select t.ok((select count(*) from public.direcciones) = 0, 'Repartidor no lee la tabla de direcciones de clientes');
select t.falla(format($$select public.asignar_repartidor(%L, auth.uid())$$, current_setting('t.p5')),
               'Repartidor no puede asignarse servicios', 'Solo el personal');
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'en_recoleccion')$$, current_setting('t.p5')),
               'Repartidor no opera pedidos que no tiene asignados', 'otro repartidor');
select t.falla($$select public.resumen_satisfaccion(current_date - 30, current_date)$$,
               'Repartidor no ve reportes de administración');

-- Asignación por el personal
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.pasa($$select public.cambiar_disponibilidad('no_disponible', '00000000-0000-0000-0000-0000000000d2')$$,
              'Administración marca a un repartidor como no disponible');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.falla(format($$select public.asignar_repartidor(%L, '00000000-0000-0000-0000-0000000000c1')$$, current_setting('t.p5')),
               'Solo se asignan repartidores activos', 'no es un repartidor');
select t.falla(format($$select public.asignar_repartidor(%L, '00000000-0000-0000-0000-0000000000d2')$$, current_setting('t.p5')),
               'No se asigna un repartidor no disponible', 'no disponible');
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'en_recoleccion')$$, current_setting('t.p5')),
               'No se inicia la ruta sin repartidor', 'Asigna un repartidor');
select t.pasa(format($$select public.asignar_repartidor(%L, '00000000-0000-0000-0000-0000000000d1')$$, current_setting('t.p5')),
              'Empleado asigna repartidor');
select t.ok(jsonb_array_length(public.repartidores_resumen()) = 2
            and (select x->>'estado_operativo' from jsonb_array_elements(public.repartidores_resumen()) x
                 where x->>'id' = '00000000-0000-0000-0000-0000000000d2') = 'no_disponible',
            'Lista de repartidores con estado operativo');
reset role;
select t.ok((select count(*) from public.notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000d1'
             and titulo = 'Nuevo servicio asignado') = 1, 'El repartidor recibe aviso de su nuevo servicio');
set role authenticated;

-- Ruta de recolección
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
select t.ok((select count(*) from public.pedidos) = 1, 'Repartidor ve el pedido asignado');
select t.ok((select x->>'cliente_telefono' is not null and x->>'fase' = 'recoleccion' and x->>'notas_repartidor' = 'Dejar en recepción'
             from jsonb_array_elements(public.mis_servicios()) x),
            'Servicio del repartidor trae teléfono, fase y notas');
select t.ok((select count(*) from public.perfiles) = 1, 'Aun asignado, el repartidor no lee perfiles de clientes');
select t.falla(format($$select public.registrar_ubicacion(%L, 21.15, -100.93)$$, current_setting('t.p5')),
               'No se comparte ubicación antes de iniciar la ruta', 'en ruta');
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'en_revision')$$, current_setting('t.p5')),
               'Repartidor no hace cambios de sucursal', 'solo actualizas');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'en_recoleccion')$$, current_setting('t.p5')),
              'Repartidor inicia la recolección');
select t.ok(public.registrar_ubicacion(current_setting('t.p5')::uuid, 21.150001, -100.930002, 8) is not null,
            'Repartidor comparte su ubicación en ruta');
select t.ok(public.registrar_ubicacion(current_setting('t.p5')::uuid, 21.150101, -100.930102) is null,
            'Posiciones muy seguidas se ignoran (límite de frecuencia)');
select t.falla(format($$select public.registrar_ubicacion(%L, 95, -100.93)$$, current_setting('t.p5')),
               'Coordenadas inválidas se rechazan', 'no válidas');
select t.falla(format($$select public.crear_cotizacion(%L, '[]'::jsonb)$$, current_setting('t.p5')),
               'Repartidor no puede cotizar', 'Solo administración');
select t.falla(format($$select public.cancelar_pedido(%L, 'No llegué')$$, current_setting('t.p5')),
               'Repartidor no puede cancelar pedidos', 'permiso');
select t.falla($$insert into public.ubicaciones_repartidor (repartidor_id, pedido_id, latitud, longitud)
               values (auth.uid(), current_setting('t.p5')::uuid, 1, 1)$$,
               'Nadie inserta ubicaciones directo en la tabla', 'permission denied');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok((select (s->>'en_ruta')::boolean and (s->'ubicacion'->>'latitud')::numeric = 21.150001
                    and s->'repartidor'->>'telefono' = '4189990001'
             from (select public.seguimiento_pedido(current_setting('t.p5')::uuid) s) q),
            'Cliente ve ubicación y teléfono del repartidor mientras el pedido está en ruta');
select t.ok((select count(*) from public.ubicaciones_repartidor) = 1, 'Cliente lee la posición de su pedido en ruta');
select t.falla(format($$select public.cancelar_pedido(%L, 'Ya no quiero')$$, current_setting('t.p5')),
               'Cliente no cancela cuando el repartidor ya va en camino', 'no se puede cancelar');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c3","role":"authenticated"}', false);
select t.falla(format($$select public.seguimiento_pedido(%L)$$, current_setting('t.p5')),
               'Otro cliente no puede seguir el pedido', 'no encontrado');
select t.ok((select count(*) from public.ubicaciones_repartidor) = 0, 'Otro cliente no ve ubicaciones');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d2","role":"authenticated"}', false);
select t.falla(format($$select public.registrar_ubicacion(%L, 21.15, -100.93)$$, current_setting('t.p5')),
               'Otro repartidor no comparte ubicación en un pedido ajeno', 'en ruta');
select t.ok((select count(*) from public.ubicaciones_repartidor) = 0, 'Otro repartidor no ve ubicaciones ajenas');
select t.falla($$select public.cambiar_disponibilidad('disponible', '00000000-0000-0000-0000-0000000000d1')$$,
               'Repartidor no cambia la disponibilidad de otro', 'Solo administración');
select t.pasa($$select public.cambiar_disponibilidad('disponible')$$, 'Repartidor cambia su propia disponibilidad');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
-- Evidencia de recolección: sin foto no se deja la ropa en sucursal
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'en_revision')$$, current_setting('t.p5')),
               'Sin evidencia el repartidor no cierra la recolección', 'evidencia de recolección');
select t.falla(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                      current_setting('t.p5') || '/entrega-cccccccc-cccc-cccc-cccc-cccccccccccc.jpg'),
               'No se sube foto de entrega durante la recolección', 'row-level security');
select t.falla(format($$select public.registrar_evidencia(%L, 'recoleccion', %L)$$, current_setting('t.p5'),
                      current_setting('t.p5') || '/recoleccion-dddddddd-dddd-dddd-dddd-dddddddddddd.jpg'),
               'No se registra evidencia sin subir la foto', 'sube la foto');
select t.pasa(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                     current_setting('t.p5') || '/recoleccion-dddddddd-dddd-dddd-dddd-dddddddddddd.jpg'),
              'Repartidor sube la foto de recolección');
select t.pasa(format($$select public.registrar_evidencia(%L, 'recoleccion', %L, null, 12, 'Bolsa azul', 21.15, -100.93, 6)$$,
                     current_setting('t.p5'), current_setting('t.p5') || '/recoleccion-dddddddd-dddd-dddd-dddd-dddddddddddd.jpg'),
              'Repartidor registra la evidencia de recolección (foto, prendas, GPS)');
select t.falla($$insert into public.evidencias_reparto (pedido_id, tipo, repartidor_id, foto_ruta)
               values (current_setting('t.p5')::uuid, 'entrega', auth.uid(), 'x')$$,
               'Nadie inserta evidencias directo en la tabla', 'permission denied');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok((select count(*) = 1 and bool_and(prendas = 12) from public.evidencias_reparto), 'El cliente ve la evidencia de su pedido');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c3","role":"authenticated"}', false);
select t.ok((select count(*) from public.evidencias_reparto) = 0, 'Otro cliente no ve evidencias ajenas');
select t.ok((select count(*) from storage.objects where bucket_id = 'evidencias' and name like current_setting('t.p5') || '/%') = 0,
            'Otro cliente no ve las fotos de evidencia');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d2","role":"authenticated"}', false);
select t.falla(format($$select public.registrar_evidencia(%L, 'recoleccion', %L)$$, current_setting('t.p5'),
                      current_setting('t.p5') || '/recoleccion-dddddddd-dddd-dddd-dddd-dddddddddddd.jpg'),
               'Otro repartidor no registra evidencia en un servicio ajeno', 'no está asignado');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'en_produccion')$$, current_setting('t.p5')),
               'Sin cotización aceptada la ropa recolectada pasa a revisión', 'revisión');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'en_revision', 'Entregado en sucursal')$$, current_setting('t.p5')),
              'Repartidor entrega la ropa en sucursal');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok((select not (s->>'en_ruta')::boolean and s->'ubicacion' = 'null'::jsonb and s->'repartidor'->'telefono' = 'null'::jsonb
             from (select public.seguimiento_pedido(current_setting('t.p5')::uuid) s) q),
            'Fuera de ruta el cliente ya no ve ubicación ni teléfono');
select t.ok((select count(*) from public.ubicaciones_repartidor) = 0, 'Fuera de ruta el cliente no lee posiciones');

-- Revisión, cotización y entrega
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select t.falla(format($$select public.crear_cotizacion(%L, '[]'::jsonb)$$, current_setting('t.p5')),
               'Sin responsable nadie cotiza', 'asignado');
select t.pasa(format($$select public.tomar_pedido(%L)$$, current_setting('t.p5')), 'Empleado toma el pedido recolectado');
select t.falla(format($$select public.tomar_pedido(%L)$$, current_setting('t.p5')), 'No se toma un pedido con responsable', 'ya tiene responsable');
select t.pasa(format($$select public.crear_cotizacion(%L, (select jsonb_agg(jsonb_build_object('detalle_id', id, 'precio_unitario', 30))
                       from public.detalles_pedido where pedido_id = %L))$$, current_setting('t.p5'), current_setting('t.p5')),
              'Empleado cotiza el precio final tras pesar la ropa');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select public.responder_cotizacion((select id from public.cotizaciones where pedido_id = current_setting('t.p5')::uuid and estado = 'enviada'), true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000e1","role":"authenticated"}', false);
select public.cambiar_estado_pedido(current_setting('t.p5')::uuid, 'en_produccion');
select public.cambiar_estado_pedido(current_setting('t.p5')::uuid, 'listo');
select t.ok((select precio_estimado <> total and total = 120 from public.pedidos where id = current_setting('t.p5')::uuid),
            'El pedido conserva precio estimado y precio final por separado');
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'entregado')$$, current_setting('t.p5')),
               'Pedido a domicilio no se marca entregado sin pasar por "En camino"', 'En camino');
reset role;
select t.ok((select count(*) from public.notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000d1'
             and titulo = 'Pedido listo para entregar') = 1, 'El repartidor recibe aviso de pedido listo');
set role authenticated;

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
select t.ok((select x->>'fase' = 'entrega' and (x->>'saldo')::numeric = 120 from jsonb_array_elements(public.mis_servicios()) x),
            'El repartidor ve el pedido en fase de entrega con su saldo');
select t.falla(format($$select public.registrar_pago(%L, 'efectivo', 120)$$, current_setting('t.p5')),
               'Repartidor no cobra antes de salir a entregar', 'durante la recolección o la entrega');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'en_camino')$$, current_setting('t.p5')), 'Repartidor sale a entregar');
select t.falla(format($$select public.registrar_pago(%L, 'transferencia', 120)$$, current_setting('t.p5')),
               'Repartidor no registra transferencias', 'efectivo o con terminal');
select t.pasa(format($$select public.registrar_pago(%L, 'efectivo', 120, 'Cobrado en domicilio')$$, current_setting('t.p5')),
              'Repartidor cobra en efectivo contra entrega');
-- Evidencia de entrega y código del cliente
select t.falla(format($$select public.cambiar_estado_pedido(%L, 'entregado')$$, current_setting('t.p5')),
               'Sin evidencia el repartidor no confirma la entrega', 'evidencia');
select t.falla(format($$select public.codigo_entrega(%L)$$, current_setting('t.p5')),
               'El repartidor no puede leer el código de entrega', 'no encontrado');
select t.falla('select * from privado.codigos_entrega', 'Nadie lee la tabla de códigos', 'permission denied');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c3","role":"authenticated"}', false);
select t.falla(format($$select public.codigo_entrega(%L)$$, current_setting('t.p5')),
               'Otro cliente no lee el código de entrega', 'no encontrado');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select set_config('t.codigo', public.codigo_entrega(current_setting('t.p5')::uuid), false);
select t.ok(current_setting('t.codigo') ~ '^[0-9]{4}$', 'El cliente ve su código de entrega de 4 dígitos');
select t.ok(public.codigo_entrega(current_setting('t.p5')::uuid) = current_setting('t.codigo'), 'El código no cambia al volver a consultarlo');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000d1","role":"authenticated"}', false);
insert into storage.objects (bucket_id, name)
  values ('evidencias', current_setting('t.p5') || '/entrega-eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee.jpg');
select t.falla(format($$select public.registrar_evidencia(%L, 'entrega', %L)$$, current_setting('t.p5'),
                      current_setting('t.p5') || '/entrega-eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee.jpg'),
               'La entrega exige el nombre de quien recibe', 'quien recibió');
select t.falla(format($$select public.registrar_evidencia(%L, 'entrega', %L, 'Carla', null, null, null, null, null, %L)$$,
                      current_setting('t.p5'), current_setting('t.p5') || '/entrega-eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee.jpg',
                      case when current_setting('t.codigo') = '0000' then '1111' else '0000' end),
               'Un código de entrega incorrecto se rechaza', 'no coincide');
select t.pasa(format($$select public.registrar_evidencia(%L, 'entrega', %L, 'Carla Uno', 12, null, 21.15, -100.93, 5, %L)$$,
                     current_setting('t.p5'), current_setting('t.p5') || '/entrega-eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee.jpg',
                     current_setting('t.codigo')),
              'Repartidor registra la evidencia de entrega con el código del cliente');
select t.ok((select codigo_verificado and recibio = 'Carla Uno' from public.evidencias_reparto
             where pedido_id = current_setting('t.p5')::uuid and tipo = 'entrega'),
            'La entrega queda verificada con código');
select t.pasa(format($$select public.cambiar_estado_pedido(%L, 'entregado')$$, current_setting('t.p5')), 'Repartidor confirma la entrega');
select t.falla(format($$insert into storage.objects (bucket_id, name) values ('evidencias', %L)$$,
                      current_setting('t.p5') || '/entrega-ffffffff-ffff-ffff-ffff-ffffffffffff.jpg'),
               'Ya entregado no se suben más fotos de entrega', 'row-level security');
select t.ok(public.mis_servicios() = '[]'::jsonb, 'Los servicios entregados salen de la lista activa');
select t.ok((select x->>'cliente_telefono' is null from jsonb_array_elements(public.mis_servicios(true)) x),
            'En servicios terminados ya no se muestra el teléfono del cliente');
select t.ok(public.resumen_dashboard() ->> 'rol' = 'repartidor' and (public.resumen_dashboard() ->> 'entregados_hoy')::int = 1,
            'Tablero del repartidor');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.pasa(format($$select public.calificar_pedido(%L, 5, 'Muy puntual')$$, current_setting('t.p5')),
              'Cliente califica el servicio a domicilio');
select t.ok((select count(*) = 3 from public.historial_pedidos h
             where h.pedido_id = current_setting('t.p5')::uuid and h.estado_nuevo in ('en_recoleccion', 'en_camino', 'entregado')),
            'El historial registra la ruta completa');
select t.falla($$select public.repartidores_resumen()$$, 'Cliente no ve la lista de repartidores', 'Solo el personal');
select t.falla($$select public.mis_servicios()$$, 'Cliente no usa la vista del repartidor', 'solo para repartidores');
select t.falla($$select public.purgar_ubicaciones()$$, 'La app no puede purgar ubicaciones', 'permission denied');

-- Pedido en sucursal no usa estados de ruta; retención de 7 días
reset role;
select set_config('request.jwt.claims', '', false);
insert into public.ubicaciones_repartidor (repartidor_id, pedido_id, latitud, longitud, fecha)
values ('00000000-0000-0000-0000-0000000000d1', current_setting('t.p5')::uuid, 21, -100, now() - interval '8 days');
select t.ok(public.purgar_ubicaciones() = 1, 'Las ubicaciones de más de 7 días se borran');
select t.ok((select count(*) from public.ubicaciones_repartidor) = 1, 'Las ubicaciones recientes se conservan');
select t.ok(not public.transicion_valida('recibido', 'en_camino') and not public.transicion_valida('en_camino', 'listo')
            and public.transicion_valida('en_camino', 'cancelado'), 'Transiciones de ruta válidas e inválidas');

-- ---------------------------------------------------------------------
-- Registro eligiendo tipo de usuario (solicitudes de rol)
-- ---------------------------------------------------------------------
reset role;
select set_config('request.jwt.claims', '', false);
insert into auth.users (id, email, raw_user_meta_data) values
  ('00000000-0000-0000-0000-0000000000f1', 'quiererepartir@prueba.mx', '{"nombre":"Quique","rol_solicitado":"repartidor","acepto_terminos":true}'),
  ('00000000-0000-0000-0000-0000000000f2', 'quiereadmin@prueba.mx', '{"nombre":"Ada","rol_solicitado":"administrador","rol_id":1,"nivel":"administrador"}'),
  ('00000000-0000-0000-0000-0000000000f3', 'raro@prueba.mx', '{"nombre":"Raro","rol_solicitado":"superusuario"}')
on conflict do nothing;
select t.ok((select bool_and(r.nivel = 'cliente') from public.perfiles p join public.roles r on r.id = p.rol_id
             where p.id in ('00000000-0000-0000-0000-0000000000f1', '00000000-0000-0000-0000-0000000000f2', '00000000-0000-0000-0000-0000000000f3')),
            'Quien pide ser repartidor o administrador entra como Cliente hasta que lo aprueben');
select t.ok((select rol_solicitado from public.perfiles where id = '00000000-0000-0000-0000-0000000000f2') = 'administrador'
            and (select rol_solicitado from public.perfiles where id = '00000000-0000-0000-0000-0000000000f3') is null,
            'Se guarda la solicitud válida y se ignora un rol inventado');
select t.ok((select count(*) from public.notificaciones where clave_unica = 'solicitud:00000000-0000-0000-0000-0000000000f1') = 1,
            'Administración recibe aviso de la nueva solicitud');

set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000f2","role":"authenticated"}', false);
select t.falla($$select public.resolver_solicitud_rol(auth.uid(), true)$$,
               'Nadie aprueba su propia solicitud', 'Solo administración');
select t.falla($$update public.perfiles set rol_solicitado = null where id = auth.uid()$$,
               'El usuario no modifica su solicitud directamente', 'permission denied');
select t.falla($$select public.solicitudes_rol()$$, 'Un cliente no ve las solicitudes', 'Solo administración');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.ok(jsonb_array_length(public.solicitudes_rol()) = 2, 'Administración ve las solicitudes pendientes');
select t.ok(public.resolver_solicitud_rol('00000000-0000-0000-0000-0000000000f1', true) = 'aprobada', 'Administración aprueba un repartidor');
select t.ok(public.resolver_solicitud_rol('00000000-0000-0000-0000-0000000000f2', false) = 'rechazada', 'Administración rechaza un administrador');
select t.falla($$select public.resolver_solicitud_rol('00000000-0000-0000-0000-0000000000f1', true)$$,
               'Una solicitud no se resuelve dos veces', 'ya fue resuelta');
reset role;
select t.ok((select r.nivel from public.perfiles p join public.roles r on r.id = p.rol_id
             where p.id = '00000000-0000-0000-0000-0000000000f1') = 'repartidor', 'El aprobado queda como Repartidor');
select t.ok((select r.nivel from public.perfiles p join public.roles r on r.id = p.rol_id
             where p.id = '00000000-0000-0000-0000-0000000000f2') = 'cliente', 'El rechazado sigue como Cliente');
select t.ok((select count(*) from public.notificaciones where usuario_id = '00000000-0000-0000-0000-0000000000f1'
             and titulo = 'Solicitud aprobada') = 1, 'Se avisa a la persona que su solicitud fue aprobada');

-- ---------------------------------------------------------------------
-- Pago en línea (PayPal): solo el servidor registra el resultado
-- ---------------------------------------------------------------------
reset role;
select set_config('request.jwt.claims', '', false);
select set_config('t.pl', (select id::text from public.pedidos where numero_pedido = 1001), false);
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.falla(format($$select public.datos_pago_en_linea(%L)$$, current_setting('t.pl')),
               'Sin método en línea activo no se puede iniciar un pago', 'no está disponible');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.falla($$update public.metodos_pago set activo = true where clave = 'pago_en_linea'$$,
               'Administración no activa el pago en línea sin configurar PayPal', 'configura PayPal');
reset role;
insert into privado.ajustes (clave, valor) values ('pago_en_linea', 'paypal')
on conflict (clave) do update set valor = excluded.valor;
set role authenticated;
select t.pasa($$update public.metodos_pago set activo = true where clave = 'pago_en_linea'$$,
              'Con PayPal configurado, administración activa el pago en línea');

select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c1","role":"authenticated"}', false);
select t.ok((public.datos_pago_en_linea(current_setting('t.pl')::uuid) ->> 'saldo')::numeric = 330,
            'El cliente obtiene el saldo real para pagar en línea');
select t.falla(format($$select public.datos_pago_en_linea(%L)$$, (select id from public.pedidos where numero_pedido = 1007)),
               'No se cobra en línea un pedido ya pagado', 'ya está pagado');
select t.falla(format($$select public.registrar_pago_proveedor(%L, 330, 'paypal', '999', 'confirmado')$$, current_setting('t.pl')),
               'La app no puede marcar un pago en línea como aprobado', 'permission denied');
select t.falla($$insert into public.pagos (pedido_id, monto, metodo, estado) values (current_setting('t.pl')::uuid, 330, 'pago_en_linea', 'confirmado')$$,
               'Nadie inserta pagos directo en la tabla', 'permission denied');
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000c3","role":"authenticated"}', false);
select t.falla(format($$select public.datos_pago_en_linea(%L)$$, current_setting('t.pl')),
               'Otro cliente no puede pagar (ni ver) un pedido ajeno', 'no encontrado');

-- Lo que hace la Edge Function webhook-pago al capturar (rol service_role)
reset role;
set role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select t.pasa(format($$select public.registrar_pago_proveedor(%L, 330, 'paypal', 'PP-1', 'pendiente', '{"status":"PENDING"}')$$, current_setting('t.pl')),
              'El servidor registra un pago en proceso');
reset role;
select t.ok(public.total_pagado(current_setting('t.pl')::uuid) = 0, 'Un pago en proceso no cuenta como pagado');
set role authenticated;
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-0000000000a1","role":"authenticated"}', false);
select t.falla($$select public.confirmar_pago((select id from public.pagos where referencia_externa = 'PP-1'))$$,
               'El personal no confirma a mano un pago en línea', 'PayPal');
reset role;
set role service_role;
select t.pasa(format($$select public.registrar_pago_proveedor(%L, 330, 'paypal', 'PP-1', 'confirmado', '{"status":"COMPLETED"}')$$, current_setting('t.pl')),
              'PayPal completa el cobro');
select t.pasa(format($$select public.registrar_pago_proveedor(%L, 330, 'paypal', 'PP-1', 'confirmado')$$, current_setting('t.pl')),
              'Un aviso repetido no duplica el pago');
select t.falla(format($$select public.registrar_pago_proveedor(%L, 1, 'paypal', 'PP-1', 'confirmado')$$, current_setting('t.pl')),
               'Un aviso con otro monto se rechaza', 'no coincide');
reset role;
select t.ok((select count(*) from public.pagos where referencia_externa = 'PP-1') = 1
            and public.total_pagado(current_setting('t.pl')::uuid) = 330, 'El pedido queda pagado una sola vez');
select t.ok((select count(*) from public.notificaciones where clave_unica like 'pago:%:confirmado'
             and usuario_id = '00000000-0000-0000-0000-0000000000c1'
             and mensaje like '%PayPal%') = 1, 'El cliente recibe aviso del pago en línea');
select t.ok((select count(*) from public.notificaciones where titulo = 'Pago por verificar'
             and pedido_id = current_setting('t.pl')::uuid) = 0, 'Un pago en línea no se presenta como transferencia por verificar');
set role service_role;
select t.pasa(format($$select public.registrar_pago_proveedor(%L, 330, 'paypal', 'PP-1', 'reembolsado')$$, current_setting('t.pl')),
              'Un reembolso actualiza el pago');
reset role;
select t.ok(public.total_pagado(current_setting('t.pl')::uuid) = 0, 'Un pago reembolsado deja de contar');
select set_config('request.jwt.claims', '', false);

-- Siempre queda al menos un administrador (desde el editor SQL, sin sesión)
select set_config('request.jwt.claims', '', false);
select t.falla($$update public.perfiles set estado = 'inactivo' where id = '00000000-0000-0000-0000-0000000000a1'$$,
               'Debe quedar al menos un administrador activo', 'al menos un administrador');

-- Deduplicación de notificaciones
select privado.notificar('00000000-0000-0000-0000-0000000000c1', null, null, 'Prueba', 'x', 'prueba', 'dup-1');
select privado.notificar('00000000-0000-0000-0000-0000000000c1', null, null, 'Prueba', 'x', 'prueba', 'dup-1');
select t.ok((select count(*) from public.notificaciones where clave_unica = 'dup-1') = 1, 'La misma notificación no se inserta dos veces');

-- ---------------------------------------------------------------------
-- Resumen
-- ---------------------------------------------------------------------
\pset tuples_only off
select n, case when ok then 'OK   ' else 'FALLA' end as resultado, prueba, coalesce(detalle, '') as detalle
from t.resultados order by n;
select count(*) filter (where ok) as aprobadas, count(*) filter (where not ok) as fallidas from t.resultados;
do $$
begin
  if exists (select 1 from t.resultados where not ok) then
    raise exception 'Hay pruebas fallidas';
  end if;
end $$;
