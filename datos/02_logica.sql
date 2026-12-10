-- =====================================================================
-- Clínica Veterinaria Patitas · Vistas, funciones de negocio e indicadores
-- Las reglas (horario, doble reserva, plan de vacunas, privacidad) viven aquí
-- para que n8n, el agente y el servidor MCP apliquen exactamente lo mismo.
-- Errores de negocio: las funciones devuelven jsonb {ok:false, mensaje:"..."}
-- en vez de lanzar excepciones, para que n8n y el MCP respondan con un mensaje
-- claro en lugar de fallar.
-- =====================================================================

-- ---------- Ficha de mascota SIN datos sensibles del dueño ----------
-- Teléfono enmascarado y sin dirección: ninguna herramienta expone los datos
-- de contacto completos (ver /seguridad/matriz_exposicion.md).
create view clinica.v_ficha_mascota as
select m.id              as mascota_id,
       m.nombre          as mascota,
       m.especie,
       m.raza,
       m.fecha_nacimiento,
       date_part('year', age(clinica.hoy(), m.fecha_nacimiento))::int * 12
         + date_part('month', age(clinica.hoy(), m.fecha_nacimiento))::int as edad_meses,
       d.id              as dueno_id,
       d.nombre          as dueno,
       d.documento       as documento_dueno,
       '******' || right(d.telefono, 4) as telefono_parcial,
       (d.telegram_chat_id is not null) as tiene_telegram
from clinica.mascotas m
join clinica.duenos d on d.id = m.dueno_id
where m.activo;

-- ---------- Estado de vacunas por mascota y vacuna ----------
create view clinica.v_estado_vacunas as
with base as (
  select m.id as mascota_id, m.nombre as mascota, m.especie, m.fecha_nacimiento, m.dueno_id,
         p.vacuna, p.dosis_serie, p.intervalo_serie_dias, p.edad_inicio_dias, p.refuerzo_dias,
         count(v.id)::int        as dosis_aplicadas,
         max(v.fecha_aplicacion) as ultima_aplicacion
  from clinica.mascotas m
  join clinica.plan_vacunacion p on p.especie = m.especie
  left join clinica.vacunas_aplicadas v on v.mascota_id = m.id and v.vacuna = p.vacuna
  where m.activo
  group by m.id, m.nombre, m.especie, m.fecha_nacimiento, m.dueno_id,
           p.vacuna, p.dosis_serie, p.intervalo_serie_dias, p.edad_inicio_dias, p.refuerzo_dias
), calc as (
  select b.*,
         case when dosis_aplicadas = 0           then fecha_nacimiento + edad_inicio_dias
              when dosis_aplicadas < dosis_serie then ultima_aplicacion + intervalo_serie_dias
              else ultima_aplicacion + refuerzo_dias end as proxima_dosis,
         case when dosis_aplicadas = 0 and dosis_serie > 1 then 'dosis 1 de ' || dosis_serie
              when dosis_aplicadas = 0                     then 'primera dosis'
              when dosis_aplicadas < dosis_serie           then 'dosis ' || (dosis_aplicadas + 1) || ' de ' || dosis_serie
              else 'refuerzo anual' end as siguiente
  from base b
)
select mascota_id, mascota, especie, dueno_id, vacuna, dosis_aplicadas, ultima_aplicacion,
       siguiente, proxima_dosis,
       (proxima_dosis - clinica.hoy()) as dias_restantes,
       case when proxima_dosis <  clinica.hoy()      then 'vencida'
            when proxima_dosis <= clinica.hoy() + 30 then 'proxima'
            else 'al_dia' end as estado
from calc;

-- ---------- Estado consolidado por mascota ----------
create view clinica.v_mascotas_estado_vacunas as
select mascota_id, mascota, especie, dueno_id,
       case when bool_or(estado = 'vencida') then 'vencida' else 'al_dia' end as estado,
       min(proxima_dosis) as proxima_dosis,
       count(*) filter (where estado = 'vencida')::int as vacunas_vencidas
from clinica.v_estado_vacunas
group by mascota_id, mascota, especie, dueno_id;

-- =====================================================================
-- FUNCIONES DE NEGOCIO
-- =====================================================================

-- Horarios libres de un día (franjas de 30 min, 2 veterinarios)
create function clinica.disponibilidad(p_fecha date)
returns table (hora text, cupos_libres int, veterinarios_libres text[])
language sql stable security definer set search_path = clinica, pg_temp as $$
  with franjas as (
    select t as inicio
    from generate_series(p_fecha + time '08:00', p_fecha + time '17:30', interval '30 minutes') t
    where extract(isodow from p_fecha) between 1 and 6
  )
  select to_char(f.inicio, 'HH24:MI'),
         count(v.id)::int,
         array_agg(v.nombre order by v.id) filter (where v.id is not null)
  from franjas f
  left join clinica.veterinarios v
         on v.activo
        and not exists (select 1 from clinica.citas c
                        where c.veterinario_id = v.id and c.inicio = f.inicio and c.estado <> 'cancelada')
  where f.inicio > clinica.ahora()
  group by f.inicio
  having count(v.id) > 0
  order by f.inicio
$$;

-- Agenda una cita: valida, asigna el veterinario libre y garantiza que no haya doble reserva.
create function clinica.agendar_cita(
  p_mascota_id text, p_fecha date, p_hora time, p_motivo text,
  p_canal text default 'telegram', p_radicado text default null)
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare
  v_inicio   timestamp := p_fecha + p_hora;
  v_mascota  clinica.mascotas;
  v_vet      record;
  v_cita_id  int;
  v_radicado text;
  v_libres   text;
begin
  select * into v_mascota from clinica.mascotas where id = upper(p_mascota_id) and activo;
  if not found then
    return jsonb_build_object('ok', false, 'mensaje', 'No encontré la mascota ' || coalesce(p_mascota_id, '(vacío)') || '.');
  end if;
  if p_motivo is null or length(trim(p_motivo)) < 3 then
    return jsonb_build_object('ok', false, 'mensaje', 'Indica el motivo de la cita (mínimo 3 caracteres).');
  end if;
  if length(p_motivo) > 200 then
    return jsonb_build_object('ok', false, 'mensaje', 'El motivo es muy largo (máximo 200 caracteres).');
  end if;
  if v_inicio <= clinica.ahora() then
    return jsonb_build_object('ok', false, 'mensaje', 'Esa fecha y hora ya pasaron. Elige un horario futuro.');
  end if;
  if extract(isodow from p_fecha) = 7 then
    return jsonb_build_object('ok', false, 'mensaje', 'Los domingos no atendemos. Horario: lunes a sábado de 8:00 a 18:00.');
  end if;
  if p_hora < time '08:00' or p_hora > time '17:30' then
    return jsonb_build_object('ok', false, 'mensaje', 'Ese horario está fuera de atención. Las citas van de 8:00 a 17:30 (la última termina a las 18:00).');
  end if;
  if extract(minute from p_hora) not in (0, 30) or extract(second from p_hora) <> 0 then
    return jsonb_build_object('ok', false, 'mensaje', 'Las citas son en franjas de 30 minutos: usa horas en punto o y media (ej. 9:00 o 9:30).');
  end if;
  if exists (select 1 from clinica.citas where mascota_id = v_mascota.id and inicio = v_inicio and estado <> 'cancelada') then
    return jsonb_build_object('ok', false, 'mensaje', v_mascota.nombre || ' ya tiene una cita a esa hora.');
  end if;

  -- Si la solicitud ya generó una cita, la nueva recibe su propio radicado
  v_radicado := case when p_radicado is null or exists (select 1 from clinica.citas where radicado = p_radicado)
                     then clinica.nuevo_radicado() else p_radicado end;
  -- Prueba cada veterinario (el de menos citas ese día primero). El índice único
  -- cita_unica_por_veterinario impide la doble reserva aunque haya concurrencia.
  for v_vet in
    select v.id, v.nombre
    from clinica.veterinarios v
    where v.activo
    order by (select count(*) from clinica.citas c
              where c.veterinario_id = v.id and c.inicio::date = p_fecha and c.estado <> 'cancelada'), v.id
  loop
    begin
      insert into clinica.citas (radicado, mascota_id, veterinario_id, inicio, motivo, canal)
      values (v_radicado, v_mascota.id, v_vet.id, v_inicio, trim(p_motivo), p_canal)
      returning id into v_cita_id;
      return jsonb_build_object(
        'ok', true,
        'mensaje', 'Cita agendada para ' || v_mascota.nombre || ' el ' || to_char(v_inicio, 'DD/MM/YYYY') ||
                   ' a las ' || to_char(v_inicio, 'HH24:MI') || ' con ' || v_vet.nombre || '. Radicado ' || v_radicado || '.',
        'cita', jsonb_build_object('id', v_cita_id, 'radicado', v_radicado, 'mascota_id', v_mascota.id,
                                   'mascota', v_mascota.nombre, 'veterinario', v_vet.nombre,
                                   'fecha', p_fecha, 'hora', to_char(v_inicio, 'HH24:MI'), 'motivo', trim(p_motivo)));
    exception when unique_violation then
      null; -- ese veterinario ya tiene la franja: probar el siguiente
    end;
  end loop;

  select string_agg(hora, ', ') into v_libres
  from (select hora from clinica.disponibilidad(p_fecha) limit 6) x;
  return jsonb_build_object('ok', false,
    'mensaje', 'El horario ' || to_char(v_inicio, 'DD/MM/YYYY HH24:MI') || ' ya está ocupado. ' ||
               coalesce('Horarios libres ese día: ' || v_libres || '.', 'No quedan horarios libres ese día.'));
end $$;

-- Cancela una cita. Si p_dueno_id viene (canal Telegram), solo puede cancelar sus propias citas.
create function clinica.cancelar_cita(p_cita_id int, p_dueno_id int default null)
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v record;
begin
  select c.*, m.nombre as mascota, m.dueno_id into v
  from clinica.citas c join clinica.mascotas m on m.id = c.mascota_id
  where c.id = p_cita_id;
  if not found or (p_dueno_id is not null and v.dueno_id <> p_dueno_id) then
    return jsonb_build_object('ok', false, 'mensaje', 'No encontré la cita ' || p_cita_id || '.');
  end if;
  if v.estado = 'cancelada' then
    return jsonb_build_object('ok', false, 'mensaje', 'La cita ' || p_cita_id || ' ya estaba cancelada.');
  end if;
  if v.estado in ('atendida','inasistencia') or v.inicio <= clinica.ahora() then
    return jsonb_build_object('ok', false, 'mensaje', 'La cita ' || p_cita_id || ' ya pasó; no se puede cancelar.');
  end if;
  update clinica.citas set estado = 'cancelada', cancelada_en = now() where id = p_cita_id;
  return jsonb_build_object('ok', true,
    'mensaje', 'Cita ' || p_cita_id || ' de ' || v.mascota || ' (' || to_char(v.inicio, 'DD/MM/YYYY HH24:MI') ||
               ') cancelada. El horario quedó libre.');
end $$;

-- Busca mascotas por nombre, id (M-001) o documento del dueño
create function clinica.buscar_mascota(p_texto text)
returns setof clinica.v_ficha_mascota
language sql stable as $$
  select * from clinica.v_ficha_mascota
  where mascota_id = upper(trim(p_texto))
     or documento_dueno = trim(p_texto)
     or lower(mascota) like '%' || lower(trim(p_texto)) || '%'
     or lower(dueno)   like '%' || lower(trim(p_texto)) || '%'
  order by mascota
  limit 20
$$;

-- =====================================================================
-- FUNCIONES DEL CANAL TELEGRAM (usadas por n8n y las herramientas del agente)
-- El chat_id siempre lo pone n8n desde el Trigger, nunca el modelo: así un
-- usuario no puede leer ni modificar datos de otro dueño.
-- =====================================================================

-- Registra la solicitud entrante y devuelve su radicado
create function clinica.registrar_solicitud(p_chat_id bigint, p_texto text, p_canal text default 'telegram')
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v_dueno clinica.duenos; v_radicado text;
begin
  select * into v_dueno from clinica.duenos where telegram_chat_id = p_chat_id;
  insert into clinica.solicitudes (canal, chat_id, dueno_id, texto)
  values (p_canal, p_chat_id, v_dueno.id, left(coalesce(p_texto, ''), 2000))
  returning radicado into v_radicado;
  return jsonb_build_object('radicado', v_radicado, 'vinculado', v_dueno.id is not null,
                            'dueno_id', v_dueno.id, 'dueno', v_dueno.nombre);
end $$;

-- Marca una solicitud como rechazada por validación
create function clinica.rechazar_solicitud(p_radicado text, p_motivo text)
returns void
language sql volatile security definer set search_path = clinica, pg_temp as $$
  update clinica.solicitudes set estado = 'rechazada', motivo_rechazo = p_motivo, actualizada_en = now()
  where radicado = p_radicado
$$;

-- Vincula el chat de Telegram con un dueño: documento + últimos 4 dígitos del teléfono
create function clinica.vincular_telegram(p_documento text, p_ultimos4 text, p_chat_id bigint)
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v_dueno clinica.duenos; v_mascotas text;
begin
  select * into v_dueno from clinica.duenos
  where documento = trim(p_documento) and right(telefono, 4) = trim(p_ultimos4);
  if not found then
    return jsonb_build_object('ok', false, 'mensaje',
      'No pude verificar tus datos. Revisa el documento y los últimos 4 dígitos del teléfono registrado en la clínica.');
  end if;
  update clinica.duenos set telegram_chat_id = null where telegram_chat_id = p_chat_id and id <> v_dueno.id;
  update clinica.duenos set telegram_chat_id = p_chat_id where id = v_dueno.id;
  select string_agg(nombre || ' (' || id || ')', ', ') into v_mascotas from clinica.mascotas where dueno_id = v_dueno.id and activo;
  return jsonb_build_object('ok', true, 'mensaje',
    '¡Hola, ' || split_part(v_dueno.nombre, ' ', 1) || '! Tu Telegram quedó vinculado. Mascotas registradas: ' ||
    coalesce(v_mascotas, 'ninguna') || '. Ya puedes pedir citas y recibirás los recordatorios aquí.');
end $$;

-- Mascotas, vacunas y próximas citas del dueño que escribe (herramienta del agente)
create function clinica.mis_mascotas(p_chat_id bigint)
returns jsonb
language sql stable security definer set search_path = clinica, pg_temp as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'mascota_id', m.id, 'nombre', m.nombre, 'especie', m.especie, 'raza', m.raza,
           'vacunas', (select jsonb_agg(jsonb_build_object('vacuna', e.vacuna, 'siguiente', e.siguiente,
                                                           'proxima_dosis', e.proxima_dosis, 'estado', e.estado))
                       from clinica.v_estado_vacunas e where e.mascota_id = m.id),
           'proximas_citas', (select jsonb_agg(jsonb_build_object('cita_id', c.id, 'fecha', to_char(c.inicio, 'YYYY-MM-DD HH24:MI'),
                                                                  'motivo', c.motivo, 'estado', c.estado) order by c.inicio)
                              from clinica.citas c where c.mascota_id = m.id and c.inicio > clinica.ahora()
                                and c.estado in ('agendada','confirmada'))
         ) order by m.nombre), '[]'::jsonb)
  from clinica.mascotas m
  join clinica.duenos d on d.id = m.dueno_id
  where d.telegram_chat_id = p_chat_id and m.activo
$$;

-- Agenda desde Telegram: la mascota tiene que ser del dueño que escribe
create function clinica.agendar_cita_telegram(
  p_chat_id bigint, p_mascota text, p_fecha date, p_hora time, p_motivo text, p_radicado text default null)
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v_id text; v_n int;
begin
  select count(*), min(m.id) into v_n, v_id
  from clinica.mascotas m join clinica.duenos d on d.id = m.dueno_id
  where d.telegram_chat_id = p_chat_id and m.activo
    and (m.id = upper(trim(p_mascota)) or lower(m.nombre) = lower(trim(p_mascota)));
  if v_n = 0 then
    return jsonb_build_object('ok', false, 'mensaje',
      'No encontré a "' || coalesce(p_mascota, '') || '" entre tus mascotas registradas. Si es nueva, regístrala en la clínica.');
  elsif v_n > 1 then
    return jsonb_build_object('ok', false, 'mensaje', 'Tienes varias mascotas con ese nombre; indícame el código (ej. M-001).');
  end if;
  return clinica.agendar_cita(v_id, p_fecha, p_hora, p_motivo, 'telegram', p_radicado);
end $$;

-- Cancelar desde Telegram (solo citas propias)
create function clinica.cancelar_cita_telegram(p_chat_id bigint, p_cita_id int)
returns jsonb
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v_dueno int;
begin
  select id into v_dueno from clinica.duenos where telegram_chat_id = p_chat_id;
  if v_dueno is null then
    return jsonb_build_object('ok', false, 'mensaje', 'Primero vincula tu Telegram con /start.');
  end if;
  return clinica.cancelar_cita(p_cita_id, v_dueno);
end $$;

-- Guarda la decisión del agente (o del filtro de urgencias) en la bitácora
create function clinica.registrar_decision(
  p_radicado text, p_entrada text, p_salida jsonb, p_herramientas text[] default '{}',
  p_modelo text default null, p_origen text default 'agente')
returns int
language plpgsql volatile security definer set search_path = clinica, pg_temp as $$
declare v_id int; v_escalar boolean := coalesce((p_salida->>'escalar')::boolean, false);
begin
  insert into clinica.bitacora_agente (radicado, entrada, intencion, prioridad, urgencia, escalado,
                                       motivo_escalamiento, confianza, herramientas, salida, modelo, origen)
  values (p_radicado, p_entrada, p_salida->>'intencion', p_salida->>'prioridad',
          coalesce((p_salida->>'urgencia')::boolean, false), v_escalar,
          nullif(p_salida->>'motivo_escalamiento', ''), (p_salida->>'confianza')::numeric,
          p_herramientas, p_salida, p_modelo, p_origen)
  returning id into v_id;
  update clinica.solicitudes
     set estado = case when v_escalar then 'escalada' else 'resuelta' end,
         intencion = p_salida->>'intencion', prioridad = p_salida->>'prioridad', actualizada_en = now()
   where radicado = p_radicado;
  return v_id;
end $$;

-- =====================================================================
-- RECORDATORIOS (flujos programados de n8n)
-- =====================================================================

-- Citas que empiezan en las próximas 24 h y aún no tienen recordatorio
create function clinica.citas_por_recordar()
returns table (cita_id int, chat_id bigint, dueno text, mascota text, inicio text, veterinario text, motivo text)
language sql stable security definer set search_path = clinica, pg_temp as $$
  select c.id, d.telegram_chat_id, split_part(d.nombre, ' ', 1), m.nombre,
         to_char(c.inicio, 'DD/MM/YYYY HH24:MI'), v.nombre, c.motivo
  from clinica.citas c
  join clinica.mascotas m on m.id = c.mascota_id
  join clinica.duenos d on d.id = m.dueno_id
  join clinica.veterinarios v on v.id = c.veterinario_id
  where c.estado in ('agendada','confirmada')
    and not c.recordatorio_24h_enviado
    and c.inicio >  clinica.ahora()
    and c.inicio <= clinica.ahora() + interval '24 hours'
  order by c.inicio
$$;

create function clinica.marcar_recordatorio_cita(p_cita_id int, p_estado text)
returns void
language sql volatile security definer set search_path = clinica, pg_temp as $$
  insert into clinica.recordatorios (tipo, cita_id, mascota_id, chat_id, estado)
  select 'cita_24h', c.id, c.mascota_id, d.telegram_chat_id, p_estado
  from clinica.citas c join clinica.mascotas m on m.id = c.mascota_id join clinica.duenos d on d.id = m.dueno_id
  where c.id = p_cita_id
  on conflict do nothing;
  update clinica.citas set recordatorio_24h_enviado = true where id = p_cita_id;
$$;

-- Vacunas que tocan dentro de p_dias (7 por defecto) y aún no se avisaron
create function clinica.vacunas_por_recordar(p_dias int default 7)
returns table (mascota_id text, mascota text, vacuna text, siguiente text, proxima_dosis date,
               dias_restantes int, chat_id bigint, dueno text)
language sql stable security definer set search_path = clinica, pg_temp as $$
  select e.mascota_id, e.mascota, e.vacuna, e.siguiente, e.proxima_dosis, e.dias_restantes,
         d.telegram_chat_id, split_part(d.nombre, ' ', 1)
  from clinica.v_estado_vacunas e
  join clinica.duenos d on d.id = e.dueno_id
  where e.proxima_dosis between clinica.hoy() and clinica.hoy() + p_dias
    and not exists (select 1 from clinica.recordatorios r
                    where r.tipo = 'vacuna_7d' and r.mascota_id = e.mascota_id
                      and r.vacuna = e.vacuna and r.fecha_objetivo = e.proxima_dosis
                      and r.estado = 'enviado')
  order by e.proxima_dosis
$$;

create function clinica.marcar_recordatorio_vacuna(p_mascota_id text, p_vacuna text, p_fecha date, p_estado text)
returns void
language sql volatile security definer set search_path = clinica, pg_temp as $$
  insert into clinica.recordatorios (tipo, mascota_id, vacuna, fecha_objetivo, chat_id, estado)
  select 'vacuna_7d', m.id, p_vacuna, p_fecha, d.telegram_chat_id, p_estado
  from clinica.mascotas m join clinica.duenos d on d.id = m.dueno_id
  where m.id = p_mascota_id
  on conflict (tipo, mascota_id, vacuna, fecha_objetivo) where vacuna is not null
  do update set estado = excluded.estado, enviado_en = now()
$$;

-- =====================================================================
-- INDICADORES
-- =====================================================================

-- 1) Citas por semana (semana = lunes de inicio)
create view clinica.v_ind_citas_por_semana as
select date_trunc('week', inicio)::date as semana,
       count(*) filter (where estado <> 'cancelada')::int as citas,
       count(*) filter (where estado = 'atendida')::int     as atendidas,
       count(*) filter (where estado = 'inasistencia')::int as inasistencias,
       count(*) filter (where estado = 'cancelada')::int    as canceladas,
       count(*) filter (where estado in ('agendada','confirmada'))::int as pendientes
from clinica.citas
group by 1
order by 1;

-- 2) Porcentaje de inasistencia (sobre citas ya cerradas: atendidas + inasistencias)
create view clinica.v_ind_inasistencia as
select count(*) filter (where estado in ('atendida','inasistencia'))::int as citas_cerradas,
       count(*) filter (where estado = 'inasistencia')::int            as inasistencias,
       round(100.0 * count(*) filter (where estado = 'inasistencia')
             / nullif(count(*) filter (where estado in ('atendida','inasistencia')), 0), 1) as porcentaje_inasistencia
from clinica.citas;

-- 3) Mascotas con vacunas al día vs vencidas
create view clinica.v_ind_vacunas as
select count(*)::int as mascotas,
       count(*) filter (where estado = 'al_dia')::int  as al_dia,
       count(*) filter (where estado = 'vencida')::int as vencidas,
       round(100.0 * count(*) filter (where estado = 'al_dia') / nullif(count(*), 0), 1) as porcentaje_al_dia
from clinica.v_mascotas_estado_vacunas;

-- 4) Recordatorios enviados por tipo
create view clinica.v_ind_recordatorios as
select tipo,
       count(*) filter (where estado = 'enviado')::int      as enviados,
       count(*) filter (where estado = 'fallido')::int      as fallidos,
       count(*) filter (where estado = 'sin_telegram')::int as sin_telegram
from clinica.recordatorios
group by tipo
order by tipo;

-- Todos los indicadores en un solo JSON (lo usa la herramienta MCP "indicadores")
create function clinica.indicadores(p_semanas int default 8)
returns jsonb
language sql stable security definer set search_path = clinica, pg_temp as $$
  select jsonb_build_object(
    'generado_en', to_char(clinica.ahora(), 'YYYY-MM-DD HH24:MI'),
    'citas_por_semana', (select coalesce(jsonb_agg(to_jsonb(s) order by s.semana), '[]')
                         from clinica.v_ind_citas_por_semana s
                         where s.semana >= date_trunc('week', clinica.hoy())::date - 7 * (p_semanas - 1)),
    'inasistencia',     (select to_jsonb(i) from clinica.v_ind_inasistencia i),
    'vacunas',          (select to_jsonb(v) from clinica.v_ind_vacunas v),
    'recordatorios',    (select coalesce(jsonb_agg(to_jsonb(r)), '[]') from clinica.v_ind_recordatorios r),
    'solicitudes',      (select jsonb_build_object(
                           'total', count(*),
                           'escaladas', count(*) filter (where estado = 'escalada'),
                           'rechazadas', count(*) filter (where estado = 'rechazada'))
                         from clinica.solicitudes)
  )
$$;

-- =====================================================================
-- VISTAS PARA EL PERSONAL (MCP)
-- =====================================================================

-- Citas con datos legibles (sin contacto del dueño)
create view clinica.v_citas as
select c.id as id_cita, c.radicado, c.mascota_id, m.nombre as mascota, d.nombre as dueno,
       v.nombre as veterinario, to_char(c.inicio, 'YYYY-MM-DD') as fecha, to_char(c.inicio, 'HH24:MI') as hora,
       c.inicio, c.motivo, c.estado, c.canal, c.recordatorio_24h_enviado
from clinica.citas c
join clinica.mascotas m on m.id = c.mascota_id
join clinica.duenos d on d.id = m.dueno_id
join clinica.veterinarios v on v.id = c.veterinario_id;

-- Solicitudes que entraron por el canal y la última decisión del agente
create view clinica.v_solicitudes as
select s.radicado, to_char(s.creada_en at time zone 'America/Bogota', 'YYYY-MM-DD HH24:MI') as recibida,
       s.creada_en, s.canal, d.nombre as dueno, s.texto, s.estado, s.intencion, s.prioridad, s.motivo_rechazo,
       b.motivo_escalamiento, b.confianza, b.origen as decidido_por
from clinica.solicitudes s
left join clinica.duenos d on d.id = s.dueno_id
left join lateral (select * from clinica.bitacora_agente b where b.radicado = s.radicado order by b.id desc limit 1) b on true;
