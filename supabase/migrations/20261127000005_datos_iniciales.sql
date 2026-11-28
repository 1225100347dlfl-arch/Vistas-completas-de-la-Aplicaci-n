-- =====================================================================
-- Migración 5: datos iniciales (roles, servicios de LavaYa y configuración).
-- Es idempotente: se puede volver a ejecutar sin duplicar datos.
-- =====================================================================

insert into public.roles (nombre, descripcion, nivel, es_sistema)
values
  ('Administrador', 'Gestiona usuarios, roles, servicios, pedidos y reportes.', 'administrador', true),
  ('Empleado', 'Revisa, cotiza y da seguimiento a los pedidos asignados.', 'empleado', true),
  ('Cliente', 'Crea pedidos, responde cotizaciones y sigue sus entregas.', 'cliente', true),
  ('Repartidor', 'Rol heredado de LavaYa: empleado que recoge y entrega a domicilio.', 'empleado', false)
on conflict ((lower(nombre))) do nothing;

insert into public.servicios (nombre, descripcion, unidad, precio_referencia, horas_base, horas_por_unidad)
values
  ('Solo lavado', 'Lavado y secado de ropa de uso diario.', 'kg', 28.00, 2, 0.25),
  ('Lavado y planchado', 'Lavado, secado y planchado listo para guardar.', 'kg', 45.00, 3, 0.50),
  ('Planchado', 'Solo planchado de prendas limpias.', 'pieza', 15.00, 1, 0.15),
  ('Edredones y cobijas', 'Lavado de piezas voluminosas.', 'pieza', 120.00, 4, 1.00),
  ('Tintorería', 'Limpieza en seco de prendas delicadas.', 'pieza', 95.00, 24, 0.50)
on conflict ((lower(nombre))) do nothing;

insert into public.configuracion (clave, valor, descripcion)
values
  ('horas_produccion_por_dia', '16'::jsonb, 'Horas de trabajo disponibles por día (todas las estaciones).'),
  ('dias_laborales', '[1, 2, 3, 4, 5, 6]'::jsonb, 'Días ISO en que se trabaja (1 = lunes ... 7 = domingo).'),
  ('archivos_tamano_max_mb', '10'::jsonb, 'Tamaño máximo por archivo adjunto, en MB.'),
  ('archivos_tipos_permitidos',
   '{"jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png", "webp": "image/webp", "pdf": "application/pdf"}'::jsonb,
   'Extensiones permitidas y su tipo MIME.')
on conflict (clave) do nothing;
