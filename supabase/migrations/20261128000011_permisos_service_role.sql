-- =====================================================================
-- Permisos del servidor (service_role) sobre las tablas de LavaYa.
--
-- Las funciones del servidor (admin-usuarios, enviar-push, webhook-pago)
-- usan la clave service_role. En proyectos nuevos de Supabase las tablas
-- creadas desde el SQL Editor ya no reciben permisos automáticos para ese
-- rol, y entonces esas funciones no pueden leer ni escribir (por ejemplo,
-- "El rol elegido no existe o está inactivo" al crear un repartidor).
--
-- service_role solo existe en el servidor; la app nunca lo usa.
-- =====================================================================
grant usage on schema public to service_role;
grant select, insert, update, delete on all tables in schema public to service_role;
grant usage, select on all sequences in schema public to service_role;

-- Tablas que se creen después también quedan accesibles para el servidor.
alter default privileges in schema public grant select, insert, update, delete on tables to service_role;
alter default privileges in schema public grant usage, select on sequences to service_role;
