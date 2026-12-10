#!/usr/bin/env node
// Servidor MCP de la Clínica Veterinaria Patitas (transporte stdio para Claude Desktop).
// Importante: en stdio, stdout es el canal del protocolo; los registros van a stderr.
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js';
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js';
import { pool } from './db.js';
import { registrarHerramientas } from './herramientas.js';

const server = new McpServer(
  { name: 'clinica-patitas', version: '1.0.0' },
  {
    instructions:
      'Herramientas para el personal de la Clínica Veterinaria Patitas (Cali). Responde en español. ' +
      'No diagnostiques ni recomiendes medicamentos o dosis. Los datos de contacto de los dueños se muestran enmascarados. ' +
      'Las fechas están en hora de Colombia (AAAA-MM-DD).',
  },
);

registrarHerramientas(server);

const transport = new StdioServerTransport();
await server.connect(transport);
console.error('[mcp-patitas] Servidor listo (stdio)');

const cerrar = async () => {
  await pool.end().catch(() => {});
  process.exit(0);
};
process.on('SIGINT', cerrar);
process.on('SIGTERM', cerrar);
