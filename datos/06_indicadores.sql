-- =====================================================================
-- Consultas de los indicadores (las vistas están definidas en 02_logica.sql)
--   psql "$DATABASE_URL" -f datos/06_indicadores.sql
-- El reporte HTML se genera con:  cd mcp && npm run reporte
-- =====================================================================

-- 1) Citas por semana (últimas 8 semanas y las próximas)
--    citas = todas menos canceladas. Semana = lunes de inicio.
select semana, citas, atendidas, inasistencias, canceladas, pendientes
from clinica.v_ind_citas_por_semana
where semana >= date_trunc('week', clinica.hoy())::date - 7 * 7
order by semana;

-- 2) Porcentaje de inasistencia
--    inasistencias / (atendidas + inasistencias) de citas ya cerradas.
--    Las canceladas no cuentan: el dueño avisó.
select citas_cerradas, inasistencias, porcentaje_inasistencia
from clinica.v_ind_inasistencia;

-- 3) Mascotas con vacunas al día frente a vencidas
--    Una mascota está "vencida" si al menos una vacuna de su plan tiene la
--    próxima dosis antes de hoy.
select mascotas, al_dia, vencidas, porcentaje_al_dia
from clinica.v_ind_vacunas;

-- 4) Recordatorios enviados (24 h antes de la cita y 7 días antes de la vacuna)
select tipo, enviados, fallidos, sin_telegram
from clinica.v_ind_recordatorios;

-- Extra (criterio de aceptación): mascotas con vacunas vencidas este mes
select mascota_id, mascota, vacuna, siguiente, proxima_dosis, -dias_restantes as dias_vencida
from clinica.v_estado_vacunas
where estado = 'vencida'
  and proxima_dosis >= date_trunc('month', clinica.hoy())
order by proxima_dosis;
