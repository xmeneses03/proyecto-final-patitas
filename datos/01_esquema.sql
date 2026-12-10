-- =====================================================================
-- Clínica Veterinaria Patitas · Esquema de base de datos (PostgreSQL / Supabase)
-- Todo vive en el esquema "clinica", que NO expone la API REST de Supabase
-- (PostgREST solo publica "public" por defecto). n8n y el servidor MCP se
-- conectan por Postgres directo con roles de permisos mínimos (02_roles.sql).
-- La hora de la clínica es America/Bogota; Supabase corre en UTC, por eso
-- toda regla de fechas usa clinica.ahora() / clinica.hoy() y nunca now().
-- =====================================================================

drop schema if exists clinica cascade;
create schema clinica;

-- ---------- Utilidades de tiempo ----------
create function clinica.ahora() returns timestamp
language sql stable as $$ select (now() at time zone 'America/Bogota')::timestamp $$;

create function clinica.hoy() returns date
language sql stable as $$ select clinica.ahora()::date $$;

-- Lunes a sábado (para datos de prueba relativos a hoy): si cae domingo, pasa al lunes.
create function clinica.dia_habil(desfase int) returns date
language sql stable as $$
  select case when extract(isodow from clinica.hoy() + desfase) = 7
              then clinica.hoy() + desfase + 1
              else clinica.hoy() + desfase end
$$;

-- ---------- Catálogos ----------
create table clinica.veterinarios (
  id        smallserial primary key,
  nombre    text not null,
  activo    boolean not null default true
);

create table clinica.duenos (
  id               serial primary key,
  documento        varchar(15) not null unique check (documento ~ '^[0-9]{6,12}$'),
  nombre           text not null check (length(trim(nombre)) >= 3),
  telefono         varchar(10) not null check (telefono ~ '^3[0-9]{9}$'),
  direccion        text,
  telegram_chat_id bigint unique,          -- se llena cuando el dueño se vincula con /start
  creado_en        timestamptz not null default now()
);

create table clinica.mascotas (
  id               varchar(6) primary key check (id ~ '^M-[0-9]{3,4}$'),
  nombre           text not null,
  especie          text not null check (especie in ('perro','gato')),
  raza             text not null default 'Criollo',
  fecha_nacimiento date not null,
  dueno_id         int not null references clinica.duenos(id),
  activo           boolean not null default true,
  creado_en        timestamptz not null default now()
);
create index on clinica.mascotas (dueno_id);
create index on clinica.mascotas (lower(nombre));

-- ---------- Plan de vacunación (simplificado, solo para el ejercicio) ----------
-- dosis_serie: dosis iniciales; intervalo_serie_dias: separación entre ellas;
-- edad_inicio_dias: edad de la 1.ª dosis; refuerzo_dias: refuerzo tras la serie.
-- Supuesto del equipo: el PDF no fija la edad de la 1.ª dosis de rabia ni de la
-- triple felina; usamos 12 y 8 semanas.
create table clinica.plan_vacunacion (
  especie              text not null check (especie in ('perro','gato')),
  vacuna               text not null,
  dosis_serie          smallint not null check (dosis_serie >= 1),
  intervalo_serie_dias smallint,
  edad_inicio_dias     smallint not null,
  refuerzo_dias        smallint not null,
  primary key (especie, vacuna)
);
insert into clinica.plan_vacunacion values
  ('perro','multiple',      3, 21, 42, 365),  -- 3 dosis c/21 días desde las 6 semanas, luego anual
  ('perro','rabia',         1, null, 84, 365),
  ('gato', 'triple_felina', 1, null, 56, 365),
  ('gato', 'rabia',         1, null, 84, 365);

create table clinica.vacunas_aplicadas (
  id               serial primary key,
  mascota_id       varchar(6) not null references clinica.mascotas(id),
  vacuna           text not null check (vacuna in ('multiple','rabia','triple_felina')),
  dosis            smallint not null default 1 check (dosis >= 1),
  fecha_aplicacion date not null,
  veterinario_id   smallint references clinica.veterinarios(id),
  creado_en        timestamptz not null default now()
);
create index on clinica.vacunas_aplicadas (mascota_id, vacuna, fecha_aplicacion desc);

-- ---------- Solicitudes (radicado) ----------
create sequence clinica.radicado_seq;

create function clinica.nuevo_radicado() returns text
language sql volatile as $$
  select 'PAT-' || to_char(clinica.hoy(), 'YYYY') || '-' || lpad(nextval('clinica.radicado_seq')::text, 5, '0')
$$;

create table clinica.solicitudes (
  radicado     text primary key default clinica.nuevo_radicado(),
  canal        text not null default 'telegram' check (canal in ('telegram','formulario','mcp','telefono')),
  chat_id      bigint,
  dueno_id     int references clinica.duenos(id),
  texto        text not null,
  estado       text not null default 'recibida'
               check (estado in ('recibida','rechazada','resuelta','escalada')),
  motivo_rechazo text,
  intencion    text,
  prioridad    text check (prioridad in ('alta','media','baja')),
  creada_en    timestamptz not null default now(),
  actualizada_en timestamptz not null default now()
);
create index on clinica.solicitudes (creada_en desc);

-- ---------- Citas ----------
create table clinica.citas (
  id             serial primary key,
  radicado       text unique,
  mascota_id     varchar(6) not null references clinica.mascotas(id),
  veterinario_id smallint not null references clinica.veterinarios(id),
  inicio         timestamp not null,              -- hora local de la clínica
  fin            timestamp generated always as (inicio + interval '30 minutes') stored,
  motivo         text not null check (length(trim(motivo)) between 3 and 200),
  estado         text not null default 'agendada'
                 check (estado in ('agendada','confirmada','atendida','inasistencia','cancelada')),
  canal          text not null default 'telegram' check (canal in ('telegram','formulario','mcp','telefono')),
  recordatorio_24h_enviado boolean not null default false,
  creada_en      timestamptz not null default now(),
  cancelada_en   timestamptz,
  -- Reglas de agenda: franjas de 30 min, lunes a sábado, 8:00 a 18:00 (última cita 17:30)
  constraint cita_franja_30   check (extract(minute from inicio) in (0,30) and extract(second from inicio) = 0),
  constraint cita_dia_habil   check (extract(isodow from inicio) between 1 and 6),
  constraint cita_horario     check (inicio::time between time '08:00' and time '17:30')
);
-- Regla anti doble reserva EN LA BASE: un veterinario no puede tener dos citas
-- activas a la misma hora. Aunque dos peticiones lleguen al mismo tiempo, la
-- segunda falla aquí.
create unique index cita_unica_por_veterinario
  on clinica.citas (veterinario_id, inicio) where estado <> 'cancelada';
-- Una mascota tampoco puede tener dos citas activas a la misma hora.
create unique index cita_unica_por_mascota
  on clinica.citas (mascota_id, inicio) where estado <> 'cancelada';
create index on clinica.citas (inicio);

-- ---------- Recordatorios enviados ----------
create table clinica.recordatorios (
  id             serial primary key,
  tipo           text not null check (tipo in ('confirmacion_cita','cita_24h','vacuna_7d')),
  cita_id        int references clinica.citas(id),
  mascota_id     varchar(6) references clinica.mascotas(id),
  vacuna         text,
  fecha_objetivo date,
  chat_id        bigint,
  estado         text not null check (estado in ('enviado','fallido','sin_telegram')),
  enviado_en     timestamptz not null default now()
);
-- Evita enviar dos veces el mismo recordatorio
create unique index recordatorio_cita_unico on clinica.recordatorios (tipo, cita_id) where cita_id is not null;
create unique index recordatorio_vacuna_unico on clinica.recordatorios (tipo, mascota_id, vacuna, fecha_objetivo) where vacuna is not null;

-- ---------- Bitácora del agente ----------
create table clinica.bitacora_agente (
  id                  serial primary key,
  radicado            text references clinica.solicitudes(radicado),
  entrada             text not null,
  intencion           text,
  prioridad           text,
  urgencia            boolean not null default false,
  escalado            boolean not null default false,
  motivo_escalamiento text,
  confianza           numeric(3,2),
  herramientas        text[],
  salida              jsonb not null,
  modelo              text,
  origen              text not null default 'agente' check (origen in ('agente','filtro_urgencias','validacion')),
  creado_en           timestamptz not null default now()
);
create index on clinica.bitacora_agente (creado_en desc);

-- ---------- Preguntas frecuentes ----------
create table clinica.faq (
  id        serial primary key,
  categoria text not null check (categoria in ('horario','precio','cirugia','vacunas','general')),
  tema      text not null,
  respuesta text not null
);
