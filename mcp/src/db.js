// Conexión a Postgres (Supabase). Las credenciales salen SOLO de variables de
// entorno, cargadas desde mcp/.env con ruta absoluta (Claude Desktop lanza el
// servidor desde otra carpeta, así que una ruta relativa no funcionaría).
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import dotenv from 'dotenv';
import pg from 'pg';

const RAIZ = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// quiet: dotenv no debe escribir en stdout (stdout es el canal del protocolo MCP)
dotenv.config({ path: path.join(RAIZ, '.env'), quiet: true });

if (!process.env.DATABASE_URL) {
  console.error('[mcp-patitas] Falta DATABASE_URL. Copia mcp/.env.example a mcp/.env y complétalo.');
  process.exit(1);
}

function configurarSSL() {
  if (process.env.DB_SSL === 'false') return false;            // solo para Postgres local
  if (process.env.DB_CA_CERT) {                                // verificación completa con el certificado de Supabase
    return { ca: fs.readFileSync(path.resolve(RAIZ, process.env.DB_CA_CERT), 'utf8') };
  }
  return { rejectUnauthorized: false };                        // cifrado sin verificar la CA
}

// Fechas y horas de la clínica como texto (sin conversión a la zona horaria del equipo)
pg.types.setTypeParser(1082, (v) => v); // date
pg.types.setTypeParser(1114, (v) => v); // timestamp sin zona

export const pool = new pg.Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: configurarSSL(),
  max: 3,
  idleTimeoutMillis: 30_000,
  connectionTimeoutMillis: 10_000,
  application_name: 'mcp-patitas',
});

pool.on('error', (e) => console.error('[mcp-patitas] Error de conexión:', e.message));

/** Consulta SIEMPRE parametrizada ($1, $2...): el texto del usuario nunca se concatena en el SQL. */
export async function q(sql, params = []) {
  const { rows } = await pool.query(sql, params);
  return rows;
}
