-- =====================================================================
-- Row Level Security: activo en todas las tablas del esquema clinica.
-- Solo los roles del sistema leen, y solo las tablas que consultan
-- directamente. Las funciones security definer y las vistas corren como
-- dueño de las tablas (postgres) y no se ven afectadas por RLS.
-- =====================================================================
do $$
declare t text;
begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'clinica' and c.relkind = 'r'
  loop
    execute format('alter table clinica.%I enable row level security', t);
  end loop;
end $$;

-- n8n: herramienta consultar_faq y plan de vacunación
drop policy if exists n8n_lee_faq on clinica.faq;
create policy n8n_lee_faq on clinica.faq for select to n8n_patitas using (true);
drop policy if exists n8n_lee_plan on clinica.plan_vacunacion;
create policy n8n_lee_plan on clinica.plan_vacunacion for select to n8n_patitas using (true);

-- MCP: tablas que el servidor lee directamente (las vistas ya funcionan)
drop policy if exists mcp_lee_veterinarios on clinica.veterinarios;
create policy mcp_lee_veterinarios on clinica.veterinarios for select to mcp_patitas using (true);
drop policy if exists mcp_lee_vacunas on clinica.vacunas_aplicadas;
create policy mcp_lee_vacunas on clinica.vacunas_aplicadas for select to mcp_patitas using (true);
drop policy if exists mcp_lee_citas on clinica.citas;
create policy mcp_lee_citas on clinica.citas for select to mcp_patitas using (true);
drop policy if exists mcp_lee_mascotas on clinica.mascotas;
create policy mcp_lee_mascotas on clinica.mascotas for select to mcp_patitas using (true);
drop policy if exists mcp_lee_plan on clinica.plan_vacunacion;
create policy mcp_lee_plan on clinica.plan_vacunacion for select to mcp_patitas using (true);