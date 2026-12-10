-- =====================================================================
-- Pruebas de casos normales y de error (se ejecutan en una transacción
-- que se revierte al final: no dejan basura en la base).
--   psql "$DATABASE_URL" -f datos/05_pruebas.sql
-- Cada prueba imprime OK o FALLA. El resultado de la última corrida está
-- en datos/resultado_pruebas.txt
-- =====================================================================
begin;

create temp table resultados (n serial, prueba text, ok boolean, detalle text);
grant all on resultados to n8n_patitas, mcp_patitas;
grant usage on sequence resultados_n_seq to n8n_patitas, mcp_patitas;

-- Fecha hábil futura para las pruebas: el próximo martes
create temp table ctx as
select (clinica.hoy() + ((9 - extract(isodow from clinica.hoy())::int) % 7 + 7))::date as martes;
grant select on ctx to n8n_patitas, mcp_patitas;

-- ---------------- Como n8n (canal Telegram) ----------------
set role n8n_patitas;

-- Vincular Telegram: datos incorrectos se rechazan
insert into resultados (prueba, ok, detalle)
select 'Vincular Telegram con teléfono equivocado se rechaza', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.vincular_telegram('1010101010', '0000', 999001) r) x;

insert into resultados (prueba, ok, detalle)
select 'Vincular Telegram con documento + últimos 4 dígitos', (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.vincular_telegram('1010101010', '8877', 999001) r) x;

-- Radicado
insert into resultados (prueba, ok, detalle)
select 'La solicitud recibe un radicado PAT-AAAA-NNNNN', (r->>'radicado') ~ '^PAT-[0-9]{4}-[0-9]{5}$' and (r->>'vinculado')::boolean, r->>'radicado'
from (select clinica.registrar_solicitud(999001, 'Quiero una cita para Canela') r) x;

-- Agendar normal
insert into resultados (prueba, ok, detalle)
select 'Agendar cita por Telegram en horario libre', (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '11:00', 'Vacuna de rabia') r) x;

-- Criterio de aceptación: no se puede reservar dos veces el mismo horario
insert into resultados (prueba, ok, detalle)
select 'Mismo horario y misma mascota otra vez: rechazado', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '11:00', 'Otra vez') r) x;

insert into resultados (prueba, ok, detalle)
select 'Segunda mascota a la misma hora: toma el otro veterinario', (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Simón', (select martes from ctx), '11:00', 'Control') r) x;

reset role;
set role mcp_patitas;
insert into resultados (prueba, ok, detalle)
select 'Tercera cita en la franja (2 veterinarios ocupados): rechazada con alternativas',
       not (r->>'ok')::boolean and r->>'mensaje' like '%ocupado%', r->>'mensaje'
from (select clinica.agendar_cita('M-012', (select martes from ctx), '11:00', 'Consulta', 'mcp') r) x;
reset role;
set role n8n_patitas;

-- Datos inválidos: mensaje claro, sin fallar
insert into resultados (prueba, ok, detalle)
select 'Domingo: rechazado', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx) + 5, '09:00', 'Consulta') r) x;

insert into resultados (prueba, ok, detalle)
select 'Fuera de horario (19:00): rechazado', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '19:00', 'Consulta') r) x;

insert into resultados (prueba, ok, detalle)
select 'Hora que no es franja de 30 min (9:15): rechazada', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '09:15', 'Consulta') r) x;

insert into resultados (prueba, ok, detalle)
select 'Fecha pasada: rechazada', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', clinica.hoy() - 3, '09:00', 'Consulta') r) x;

insert into resultados (prueba, ok, detalle)
select 'Motivo vacío: rechazado', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '12:00', ' ') r) x;

-- Privacidad: un dueño no puede agendar con la mascota de otro
insert into resultados (prueba, ok, detalle)
select 'Mascota de otro dueño (Luna) desde este chat: rechazada', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.agendar_cita_telegram(999001, 'Luna', (select martes from ctx), '12:00', 'Consulta') r) x;

insert into resultados (prueba, ok, detalle)
select 'mis_mascotas solo devuelve las mascotas del chat', jsonb_array_length(r) = 2 and r::text not like '%Luna%', r::text
from (select clinica.mis_mascotas(999001) r) x;

insert into resultados (prueba, ok, detalle)
select 'Chat no vinculado no ve mascotas', jsonb_array_length(clinica.mis_mascotas(123)) = 0, null;

-- Cancelar
insert into resultados (prueba, ok, detalle)
select 'Cancelar cita propia por Telegram', (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.cancelar_cita_telegram(999001,
        (select (clinica.agendar_cita_telegram(999001, 'Canela', (select martes from ctx), '15:00', 'Revisión')->'cita'->>'id')::int)) r) x;

insert into resultados (prueba, ok, detalle)
select 'Cancelar cita de otro dueño por Telegram: rechazado', not (r->>'ok')::boolean, r->>'mensaje'
from (select clinica.cancelar_cita_telegram(999001, 1) r) x;

-- Recordatorio de vacuna a 7 días (criterio de aceptación)
insert into resultados (prueba, ok, detalle)
select 'Canela (refuerzo en 7 días) aparece para recordatorio con chat vinculado',
       exists (select 1 from clinica.vacunas_por_recordar(7) where mascota = 'Canela' and dias_restantes = 7 and chat_id = 999001), null;

select clinica.marcar_recordatorio_vacuna('M-006', 'rabia', clinica.hoy() + 7, 'enviado');
insert into resultados (prueba, ok, detalle)
select 'Después de enviarlo no se repite', not exists (select 1 from clinica.vacunas_por_recordar(7) where mascota = 'Canela'), null;

-- Recordatorio de cita a 24 h
insert into resultados (prueba, ok, detalle)
select 'Cita de mañana de Simón aparece para recordatorio de 24 h',
       exists (select 1 from clinica.citas_por_recordar() where mascota = 'Simón' and chat_id = 999001), null;

-- Permisos mínimos: n8n no puede leer teléfonos ni borrar
reset role;
set role n8n_patitas;
savepoint s1;
do $$ begin perform telefono from clinica.duenos limit 1;
  insert into resultados (prueba, ok, detalle) values ('n8n NO puede leer la tabla duenos', false, 'pudo leerla');
exception when insufficient_privilege then
  insert into resultados (prueba, ok, detalle) values ('n8n NO puede leer la tabla duenos', true, sqlerrm);
end $$;
do $$ begin delete from clinica.citas where id = 1;
  insert into resultados (prueba, ok, detalle) values ('n8n NO puede borrar citas', false, 'pudo borrar');
exception when insufficient_privilege then
  insert into resultados (prueba, ok, detalle) values ('n8n NO puede borrar citas', true, sqlerrm);
end $$;

-- ---------------- Como MCP (personal en Claude Desktop) ----------------
reset role;
set role mcp_patitas;

insert into resultados (prueba, ok, detalle)
select 'buscar_mascota por nombre devuelve teléfono enmascarado',
       telefono_parcial like '******%' , mascota || ' / ' || dueno || ' / ' || telefono_parcial
from clinica.buscar_mascota('rocky');

insert into resultados (prueba, ok, detalle)
select 'buscar_mascota por documento del dueño', count(*) = 2, string_agg(mascota, ', ')
from clinica.buscar_mascota('1010101010');

insert into resultados (prueba, ok, detalle)
select 'disponibilidad del martes devuelve franjas', count(*) between 1 and 20, count(*)::text || ' franjas'
from clinica.disponibilidad((select martes from ctx));

insert into resultados (prueba, ok, detalle)
select 'Criterio: vacunas vencidas este mes', count(*) >= 1, string_agg(mascota || ' (' || vacuna || ')', ', ')
from clinica.v_estado_vacunas
where estado = 'vencida' and proxima_dosis >= date_trunc('month', clinica.hoy());

insert into resultados (prueba, ok, detalle)
select 'indicadores() devuelve los 4 indicadores',
       r ? 'citas_por_semana' and r ? 'inasistencia' and r ? 'vacunas' and r ? 'recordatorios', left(r::text, 120)
from (select clinica.indicadores() r) x;

do $$ begin perform direccion from clinica.duenos limit 1;
  insert into resultados (prueba, ok, detalle) values ('MCP NO puede leer direcciones ni teléfonos', false, 'pudo leerlos');
exception when insufficient_privilege then
  insert into resultados (prueba, ok, detalle) values ('MCP NO puede leer direcciones ni teléfonos', true, sqlerrm);
end $$;
do $$ begin update clinica.citas set estado = 'atendida' where id = 1;
  insert into resultados (prueba, ok, detalle) values ('MCP NO puede modificar tablas directamente', false, 'pudo modificar');
exception when insufficient_privilege then
  insert into resultados (prueba, ok, detalle) values ('MCP NO puede modificar tablas directamente', true, sqlerrm);
end $$;

-- Inyección SQL en el texto de búsqueda: se trata como texto, no como código
insert into resultados (prueba, ok, detalle)
select 'Texto con inyección SQL en buscar_mascota no rompe nada', count(*) = 0, count(*)::text || ' resultados'
from clinica.buscar_mascota($t$x'; drop table clinica.citas; --$t$);

reset role;

\pset footer off
select n, case when ok then 'OK   ' else 'FALLA' end as resultado, prueba, detalle from resultados order by n;
select count(*) filter (where ok) as ok, count(*) filter (where not ok) as fallas from resultados;

rollback;
