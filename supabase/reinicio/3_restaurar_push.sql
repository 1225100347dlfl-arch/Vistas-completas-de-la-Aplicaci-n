-- Restaura la conexión de notificaciones push guardada por 1_borrar_todo.sql
do $$
begin
  if to_regclass('public._respaldo_ajustes') is not null then
    insert into privado.ajustes (clave, valor)
    select clave, valor from public._respaldo_ajustes
    on conflict (clave) do update set valor = excluded.valor;
    drop table public._respaldo_ajustes;
  end if;
end $$;

select clave, case when clave = 'push_secret' then '(guardado)' else valor end as valor
from privado.ajustes order by clave;
