-- Exporta la bitácora del agente (después de las pruebas) a agente/bitacora/bitacora_agente.csv
--   psql "$DATABASE_URL_ADMIN" -f agente/exportar_bitacora.sql
-- O en Supabase: ejecuta el SELECT en el SQL Editor y usa "Download CSV".
\copy (select b.id, b.creado_en at time zone 'America/Bogota' as fecha, b.radicado, b.entrada, b.intencion, b.prioridad, b.urgencia, b.escalado, b.motivo_escalamiento, b.confianza, array_to_string(b.herramientas, ',') as herramientas, b.origen, b.modelo, b.salida::text as salida_json from clinica.bitacora_agente b order by b.id) to 'agente/bitacora/bitacora_agente.csv' with csv header
