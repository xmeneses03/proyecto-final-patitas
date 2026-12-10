// Esquemas zod compartidos. Validan ANTES de tocar la base: formato, rangos y
// longitudes. Las reglas de negocio (horario libre, domingo, fecha pasada) las
// vuelve a validar la base de datos, que es la fuente de verdad.
import { z } from 'zod';

const esFechaReal = (s) => {
  const [a, m, d] = s.split('-').map(Number);
  const f = new Date(Date.UTC(a, m - 1, d));
  return f.getUTCFullYear() === a && f.getUTCMonth() === m - 1 && f.getUTCDate() === d;
};

export const fecha = z
  .string()
  .trim()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'La fecha debe tener formato AAAA-MM-DD, por ejemplo 2026-12-15')
  .refine(esFechaReal, 'Esa fecha no existe en el calendario')
  .describe('Fecha en formato AAAA-MM-DD (hora de Colombia)');

export const hora = z
  .string()
  .trim()
  .regex(/^([01]\d|2[0-3]):(00|30)$/, 'La hora debe ser HH:MM en franjas de 30 minutos, por ejemplo 09:00 o 14:30')
  .describe('Hora de inicio HH:MM en franjas de 30 minutos (08:00 a 17:30)');

export const mascotaId = z
  .string()
  .trim()
  .toUpperCase()
  .regex(/^M-\d{3,4}$/, 'El código de mascota tiene la forma M-001. Si no lo sabes, usa primero buscar_mascota')
  .describe('Código de la mascota, por ejemplo M-001');

export const textoBusqueda = z
  .string()
  .trim()
  .min(2, 'Escribe al menos 2 caracteres')
  .max(60, 'Máximo 60 caracteres');

export const motivo = z
  .string()
  .trim()
  .min(3, 'El motivo debe tener al menos 3 caracteres')
  .max(200, 'El motivo puede tener máximo 200 caracteres')
  .describe('Motivo de la consulta, por ejemplo "Vacuna de rabia" o "Control de peso"');

export const mes = z
  .string()
  .trim()
  .regex(/^\d{4}-(0[1-9]|1[0-2])$/, 'El mes debe tener formato AAAA-MM, por ejemplo 2026-12')
  .describe('Mes en formato AAAA-MM');

/** Convierte un error de zod en un mensaje corto en español. */
export function mensajeZod(error) {
  return error.issues.map((i) => `${i.path.join('.') || 'dato'}: ${i.message}`).join('; ');
}
