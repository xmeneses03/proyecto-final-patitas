-- =====================================================================
-- Roles con permisos mínimos
--   n8n_patitas : lo usa n8n (canal Telegram, agente y recordatorios)
--   mcp_patitas : lo usa el servidor MCP (personal en Claude Desktop)
-- Ninguno puede leer la tabla duenos directamente (teléfono y dirección):
-- solo acceden por vistas y funciones que enmascaran esos datos.
-- Ninguno puede hacer DELETE ni cambiar el esquema.
--
-- ANTES DE EJECUTAR: reemplaza las dos contraseñas por unas largas y
-- aleatorias. Guárdalas SOLO en los .env (nunca en el repositorio).
-- Si vuelves a correr el script, cambia "create role" por "alter role".
-- =====================================================================

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'n8n_patitas') then
    create role n8n_patitas login password 'XMene_n8n';
  end if;
  if not exists (select 1 from pg_roles where rolname = 'mcp_patitas') then
    create role mcp_patitas login password 'XMene_mcp';
  end if;
end $$;

-- Nadie más (ni anon ni authenticated de Supabase) usa este esquema
revoke all on schema clinica from public;
revoke all on all tables    in schema clinica from public;
revoke all on all functions in schema clinica from public;
revoke all on all sequences in schema clinica from public;

-- ---------------- n8n ----------------
grant usage on schema clinica to n8n_patitas;
grant execute on function
  clinica.ahora(), clinica.hoy(),
  clinica.registrar_solicitud(bigint, text, text),
  clinica.rechazar_solicitud(text, text),
  clinica.vincular_telegram(text, text, bigint),
  clinica.mis_mascotas(bigint),
  clinica.disponibilidad(date),
  clinica.agendar_cita_telegram(bigint, text, date, time, text, text),
  clinica.cancelar_cita_telegram(bigint, int),
  clinica.registrar_decision(text, text, jsonb, text[], text, text),
  clinica.citas_por_recordar(),
  clinica.marcar_recordatorio_cita(int, text),
  clinica.vacunas_por_recordar(int),
  clinica.marcar_recordatorio_vacuna(text, text, date, text)
to n8n_patitas;
grant select on clinica.faq, clinica.plan_vacunacion to n8n_patitas;

-- ---------------- MCP (personal de la clínica) ----------------
grant usage on schema clinica to mcp_patitas;
grant select on clinica.v_ficha_mascota, clinica.v_estado_vacunas, clinica.v_mascotas_estado_vacunas,
                clinica.v_ind_citas_por_semana, clinica.v_ind_inasistencia, clinica.v_ind_vacunas,
                clinica.v_ind_recordatorios, clinica.veterinarios, clinica.vacunas_aplicadas,
                clinica.citas, clinica.mascotas, clinica.plan_vacunacion
to mcp_patitas;
grant execute on function
  clinica.ahora(), clinica.hoy(),
  clinica.buscar_mascota(text),
  clinica.disponibilidad(date),
  clinica.agendar_cita(text, date, time, text, text, text),
  clinica.cancelar_cita(int, int),
  clinica.indicadores(int),
  clinica.nuevo_radicado()
to mcp_patitas;
grant usage on sequence clinica.radicado_seq to mcp_patitas;

-- Tiempo máximo por consulta para ambos roles
alter role n8n_patitas set statement_timeout = '10s';
alter role mcp_patitas set statement_timeout = '10s';

-- Vistas del personal (sin teléfono ni dirección)
grant select on clinica.v_citas, clinica.v_solicitudes to mcp_patitas;
