// Herramientas MCP de la Clínica Veterinaria Patitas.
// Consultas (solo lectura): buscar_mascota, disponibilidad, historial_vacunas,
//   vacunas_proximas, vacunas_vencidas, indicadores
// Modifican datos: agendar_cita, cancelar_cita
// Cada herramienta valida con zod, usa SQL parametrizado y devuelve errores
// controlados en español (isError: true) en vez de lanzar excepciones.
import { z } from 'zod';
import { q } from './db.js';
import * as v from './validacion.js';

const ok = (datos) => ({
  content: [{ type: 'text', text: typeof datos === 'string' ? datos : JSON.stringify(datos, null, 2) }],
});
const error = (mensaje) => ({ content: [{ type: 'text', text: mensaje }], isError: true });

/** Envuelve el manejador: cualquier fallo inesperado se registra en stderr y se responde con un mensaje claro. */
const seguro = (nombre, fn) => async (args) => {
  try {
    return await fn(args);
  } catch (e) {
    console.error(`[mcp-patitas] ${nombre}:`, e.message);
    if (e.code === '57014') return error('La consulta tardó demasiado. Intenta con un filtro más específico.');
    if (e.code === 'ECONNREFUSED' || e.code === 'ENOTFOUND' || e.code === 'ETIMEDOUT')
      return error('No pude conectarme a la base de datos de la clínica. Revisa la conexión a internet o la DATABASE_URL.');
    return error('Ocurrió un error interno consultando la base de datos. El detalle quedó en el registro del servidor.');
  }
};

const LECTURA = { readOnlyHint: true, destructiveHint: false, idempotentHint: true, openWorldHint: false };

/** Busca mascotas por código o nombre; devuelve lista. */
async function resolverMascota(texto) {
  const t = texto.trim();
  if (/^m-\d{3,4}$/i.test(t)) return q('select mascota_id, mascota, especie, dueno from clinica.v_ficha_mascota where mascota_id = $1', [t.toUpperCase()]);
  return q('select mascota_id, mascota, especie, dueno from clinica.v_ficha_mascota where lower(mascota) = lower($1) order by mascota_id', [t]);
}

export const herramientas = [
  {
    nombre: 'buscar_mascota',
    config: {
      title: 'Buscar mascota',
      description:
        'Busca la ficha de una mascota y de su dueño por nombre de la mascota, código (M-001), nombre del dueño o número de documento del dueño. ' +
        'Devuelve especie, raza, edad, dueño y teléfono ENMASCARADO (solo últimos 4 dígitos). Nunca devuelve dirección ni teléfono completo. ' +
        'Úsala primero cuando necesites el código de una mascota para agendar o ver vacunas.',
      inputSchema: { texto: v.textoBusqueda.describe('Nombre de la mascota, código M-001, nombre o documento del dueño') },
      annotations: LECTURA,
    },
    manejador: async ({ texto }) => {
      const filas = await q('select * from clinica.buscar_mascota($1)', [texto]);
      if (filas.length === 0) return ok(`No encontré mascotas que coincidan con "${texto}".`);
      return ok({ resultados: filas.length, mascotas: filas });
    },
  },
  {
    nombre: 'disponibilidad',
    config: {
      title: 'Horarios libres del día',
      description:
        'Lista los horarios libres de un día para citas de 30 minutos, con cuántos veterinarios están libres en cada franja. ' +
        'La clínica atiende de lunes a sábado de 8:00 a 18:00 (hora de Colombia); los domingos no hay citas.',
      inputSchema: { fecha: v.fecha },
      annotations: LECTURA,
    },
    manejador: async ({ fecha }) => {
      const [{ hoy, dow }] = await q("select clinica.hoy()::text as hoy, extract(isodow from $1::date)::int as dow", [fecha]);
      if (fecha < hoy) return error(`La fecha ${fecha} ya pasó (hoy es ${hoy}).`);
      if (dow === 7) return ok(`El ${fecha} es domingo: la clínica no atiende. Horario: lunes a sábado de 8:00 a 18:00.`);
      const filas = await q('select * from clinica.disponibilidad($1)', [fecha]);
      if (filas.length === 0) return ok(`No quedan horarios libres el ${fecha}.`);
      return ok({ fecha, franjas_libres: filas.length, horarios: filas });
    },
  },
  {
    nombre: 'agendar_cita',
    config: {
      title: 'Agendar cita',
      description:
        'Reserva una cita de 30 minutos para una mascota si el horario está libre; asigna automáticamente el veterinario disponible y genera un radicado. ' +
        'Si el horario está ocupado, NO reserva y sugiere horarios libres de ese día. Requiere el código de la mascota (usa buscar_mascota si no lo tienes). ' +
        'Si el motivo describe una urgencia (convulsiones, envenenamiento, sangrado) no agendes: indica que llamen de inmediato a la clínica.',
      inputSchema: { mascota_id: v.mascotaId, fecha: v.fecha, hora: v.hora, motivo: v.motivo },
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: false },
    },
    manejador: async ({ mascota_id, fecha, hora, motivo }) => {
      const [{ r }] = await q("select clinica.agendar_cita($1, $2::date, $3::time, $4, 'mcp') as r", [mascota_id, fecha, hora, motivo]);
      return r.ok ? ok(r) : error(r.mensaje);
    },
  },
  {
    nombre: 'cancelar_cita',
    config: {
      title: 'Cancelar cita',
      description:
        'Cancela una cita futura por su número (id_cita) y libera el horario para otra mascota. No se pueden cancelar citas que ya pasaron. ' +
        'Confirma con el usuario antes de cancelar.',
      inputSchema: { id_cita: z.number().int('Debe ser un número entero').positive('Debe ser mayor que 0').describe('Número de la cita') },
      annotations: { readOnlyHint: false, destructiveHint: true, idempotentHint: true, openWorldHint: false },
    },
    manejador: async ({ id_cita }) => {
      const [{ r }] = await q('select clinica.cancelar_cita($1) as r', [id_cita]);
      return r.ok ? ok(r) : error(r.mensaje);
    },
  },
  {
    nombre: 'historial_vacunas',
    config: {
      title: 'Historial de vacunas',
      description:
        'Muestra las vacunas aplicadas a una mascota (fecha, dosis, veterinario) y la próxima dosis de cada vacuna de su plan, con su estado: ' +
        'vencida, proxima (30 días o menos) o al_dia. Acepta el código (M-001) o el nombre exacto de la mascota.',
      inputSchema: { mascota: v.textoBusqueda.describe('Código M-001 o nombre de la mascota') },
      annotations: LECTURA,
    },
    manejador: async ({ mascota }) => {
      const encontradas = await resolverMascota(mascota);
      if (encontradas.length === 0) return error(`No encontré la mascota "${mascota}". Usa buscar_mascota para ver opciones.`);
      if (encontradas.length > 1)
        return ok({ aviso: 'Hay varias mascotas con ese nombre; repite la consulta con el código.', opciones: encontradas });
      const m = encontradas[0];
      const aplicadas = await q(
        `select va.vacuna, va.dosis, va.fecha_aplicacion::text as fecha, ve.nombre as veterinario
           from clinica.vacunas_aplicadas va left join clinica.veterinarios ve on ve.id = va.veterinario_id
          where va.mascota_id = $1 order by va.fecha_aplicacion desc limit 30`, [m.mascota_id]);
      const proximas = await q(
        `select vacuna, siguiente, proxima_dosis::text, dias_restantes, estado
           from clinica.v_estado_vacunas where mascota_id = $1 order by proxima_dosis`, [m.mascota_id]);
      return ok({ mascota: m, proximas_dosis: proximas, aplicadas });
    },
  },
  {
    nombre: 'vacunas_proximas',
    config: {
      title: 'Vacunas próximas',
      description:
        'Lista las mascotas que tienen una dosis de vacuna programada entre hoy y los próximos N días (por defecto 7), ' +
        'e indica si el dueño tiene Telegram vinculado para recibir el recordatorio.',
      inputSchema: { dias: z.number().int().min(1, 'Mínimo 1 día').max(90, 'Máximo 90 días').default(7).describe('Cuántos días hacia adelante (1 a 90)') },
      annotations: LECTURA,
    },
    manejador: async ({ dias }) => {
      const filas = await q(
        `select e.mascota_id, e.mascota, e.especie, e.vacuna, e.siguiente, e.proxima_dosis::text, e.dias_restantes,
                f.dueno, f.tiene_telegram
           from clinica.v_estado_vacunas e join clinica.v_ficha_mascota f on f.mascota_id = e.mascota_id
          where e.proxima_dosis between clinica.hoy() and clinica.hoy() + $1::int
          order by e.proxima_dosis, e.mascota`, [dias]);
      return ok({ dias, total: filas.length, vacunas: filas });
    },
  },
  {
    nombre: 'vacunas_vencidas',
    config: {
      title: 'Vacunas vencidas',
      description:
        'Lista las mascotas con vacunas vencidas (la próxima dosis ya debió aplicarse). ' +
        'Para preguntas como "¿qué mascotas tienen vacunas vencidas este mes?" usa solo_este_mes=true (vencieron entre el día 1 del mes y hoy). ' +
        'Con mes=AAAA-MM devuelve las que vencieron en ese mes. Sin parámetros devuelve todas las vencidas.',
      inputSchema: {
        solo_este_mes: z.boolean().optional().describe('true = solo las que vencieron este mes'),
        mes: v.mes.optional(),
      },
      annotations: LECTURA,
    },
    manejador: async ({ solo_este_mes, mes }) => {
      let filtro = '';
      const params = [];
      let alcance = 'todas las vencidas';
      if (mes) {
        filtro = "and to_char(e.proxima_dosis, 'YYYY-MM') = $1";
        params.push(mes);
        alcance = `vencidas en ${mes}`;
      } else if (solo_este_mes) {
        filtro = "and e.proxima_dosis >= date_trunc('month', clinica.hoy())";
        alcance = 'vencidas este mes';
      }
      const filas = await q(
        `select e.mascota_id, e.mascota, e.especie, e.vacuna, e.siguiente, e.proxima_dosis::text as debia_aplicarse,
                -e.dias_restantes as dias_de_retraso, f.dueno, f.telefono_parcial
           from clinica.v_estado_vacunas e join clinica.v_ficha_mascota f on f.mascota_id = e.mascota_id
          where e.estado = 'vencida' ${filtro}
          order by e.proxima_dosis desc, e.mascota`, params);
      const [{ hoy }] = await q('select clinica.hoy()::text as hoy');
      return ok({ alcance, hoy, total_vacunas: filas.length, mascotas: new Set(filas.map((f) => f.mascota_id)).size, vencidas: filas });
    },
  },
  {
    nombre: 'consultar_citas',
    config: {
      title: 'Consultar citas',
      description:
        'Lista citas con su número (id_cita), radicado, mascota, dueño, veterinario, fecha, hora, motivo, estado y canal (telegram, mcp, telefono). ' +
        'Filtra por fecha (AAAA-MM-DD) y/o mascota (código M-001 o nombre). Sin filtros devuelve las próximas citas desde hoy. ' +
        'Úsala para ver citas pedidas por Telegram o para obtener el id_cita antes de cancelar.',
      inputSchema: {
        fecha: v.fecha.optional(),
        mascota: v.textoBusqueda.optional().describe('Código M-001 o nombre de la mascota'),
        incluir_canceladas: z.boolean().default(false).describe('true para incluir citas canceladas'),
      },
      annotations: LECTURA,
    },
    manejador: async ({ fecha, mascota, incluir_canceladas }) => {
      const cond = [];
      const params = [];
      if (fecha) { params.push(fecha); cond.push(`inicio::date = $${params.length}::date`); }
      if (mascota) {
        params.push(mascota.trim());
        cond.push(`(mascota_id = upper($${params.length}) or lower(mascota) = lower($${params.length}))`);
      }
      if (!fecha && !mascota) cond.push('inicio >= clinica.hoy()');
      if (!incluir_canceladas) cond.push("estado <> 'cancelada'");
      const orden = !fecha && mascota ? 'inicio desc' : 'inicio';
      const filas = await q(
        `select id_cita, radicado, mascota_id, mascota, dueno, veterinario, fecha, hora, motivo, estado, canal
           from clinica.v_citas where ${cond.join(' and ')} order by ${orden} limit 40`, params);
      if (filas.length === 0) return ok('No encontré citas con esos filtros.');
      return ok({ total: filas.length, citas: filas });
    },
  },
  {
    nombre: 'solicitudes_recientes',
    config: {
      title: 'Solicitudes recibidas por Telegram',
      description:
        'Lista las solicitudes que entraron por Telegram con su radicado, dueño, texto, estado (recibida, resuelta, escalada, rechazada), ' +
        'intención, prioridad y motivo de escalamiento. Úsala para ver qué casos escaló el agente a una persona o qué pidieron hoy los dueños.',
      inputSchema: {
        estado: z.enum(['recibida', 'resuelta', 'escalada', 'rechazada']).optional().describe('Filtra por estado'),
        limite: z.number().int().min(1).max(50).default(15).describe('Cuántas solicitudes devolver (1 a 50)'),
      },
      annotations: LECTURA,
    },
    manejador: async ({ estado, limite }) => {
      const filas = await q(
        `select radicado, recibida, dueno, texto, estado, intencion, prioridad, motivo_rechazo, motivo_escalamiento, decidido_por
           from clinica.v_solicitudes where ($1::text is null or estado = $1) order by creada_en desc limit $2`,
        [estado ?? null, limite]);
      if (filas.length === 0) return ok(estado ? `No hay solicitudes en estado "${estado}".` : 'Aún no han llegado solicitudes por Telegram.');
      return ok({ total: filas.length, solicitudes: filas });
    },
  },
  {
    nombre: 'indicadores',
    config: {
      title: 'Indicadores de la clínica',
      description:
        'Calcula los indicadores de la clínica: citas por semana, porcentaje de inasistencia, mascotas con vacunas al día frente a vencidas, ' +
        'recordatorios enviados (24 h antes de la cita y 7 días antes de la vacuna) y solicitudes recibidas/escaladas por Telegram.',
      inputSchema: { semanas: z.number().int().min(1).max(26).default(8).describe('Semanas de historia para citas por semana (1 a 26)') },
      annotations: LECTURA,
    },
    manejador: async ({ semanas }) => {
      const [{ r }] = await q('select clinica.indicadores($1) as r', [semanas]);
      return ok(r);
    },
  },
];

export function registrarHerramientas(server) {
  for (const h of herramientas) server.registerTool(h.nombre, h.config, seguro(h.nombre, h.manejador));
}
