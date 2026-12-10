// Prueba de punta a punta del servidor MCP: lo lanza igual que Claude Desktop
// (stdio), lista las herramientas y llama cada una con casos normales y de error.
//   npm run probar            (usa mcp/.env)
// La agenda que crea la cancela al final, así que no deja basura.
import { Client } from '@modelcontextprotocol/sdk/client/index.js';
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const servidor = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../src/index.js');
const client = new Client({ name: 'probador', version: '1.0.0' });
await client.connect(new StdioClientTransport({ command: process.execPath, args: [servidor], stderr: 'ignore' }));

const { tools } = await client.listTools();
console.log(`Herramientas (${tools.length}): ${tools.map((t) => t.name).join(', ')}\n`);

// Próximo martes (día hábil futuro)
const d = new Date();
d.setDate(d.getDate() + ((9 - d.getDay()) % 7) + 7);
const martes = d.toISOString().slice(0, 10);

let ok = 0, fallas = 0;
async function probar(titulo, nombre, args, esperaError, revisar = () => true) {
  const r = await client.callTool({ name: nombre, arguments: args });
  const texto = r.content?.[0]?.text ?? '';
  const paso = Boolean(r.isError) === esperaError && revisar(texto);
  paso ? ok++ : fallas++;
  console.log(`${paso ? 'OK   ' : 'FALLA'} ${titulo}\n      → ${texto.replace(/\s+/g, ' ').slice(0, 220)}`);
  return texto;
}

await probar('buscar_mascota por nombre', 'buscar_mascota', { texto: 'rocky' }, false, (t) => t.includes('******'));
await probar('buscar_mascota por documento', 'buscar_mascota', { texto: '1010101010' }, false, (t) => t.includes('Canela'));
await probar('buscar_mascota sin resultados', 'buscar_mascota', { texto: 'Godzilla' }, false, (t) => t.includes('No encontré'));
await probar('buscar_mascota con 1 carácter (zod)', 'buscar_mascota', { texto: 'a' }, true);
await probar('buscar_mascota no expone dirección', 'buscar_mascota', { texto: 'Carolina' }, false, (t) => !t.includes('Cra 66') && !t.includes('3001112233'));
await probar('disponibilidad del martes', 'disponibilidad', { fecha: martes }, false, (t) => t.includes('horarios'));
await probar('disponibilidad con fecha inexistente (zod)', 'disponibilidad', { fecha: '2026-02-30' }, true);
await probar('disponibilidad con fecha pasada', 'disponibilidad', { fecha: '2025-01-10' }, true);
const agendada = await probar('agendar_cita libre', 'agendar_cita', { mascota_id: 'm-013', fecha: martes, hora: '16:00', motivo: 'Control de peso' }, false, (t) => t.includes('"ok": true'));
const agendada2 = await probar('agendar_cita 2.º veterinario misma hora', 'agendar_cita', { mascota_id: 'M-014', fecha: martes, hora: '16:00', motivo: 'Vacunación' }, false);
await probar('agendar_cita 3.ª en franja llena → ocupado', 'agendar_cita', { mascota_id: 'M-018', fecha: martes, hora: '16:00', motivo: 'Consulta' }, true, (t) => t.includes('ocupado'));
await probar('agendar_cita hora 9:15 (zod)', 'agendar_cita', { mascota_id: 'M-013', fecha: martes, hora: '09:15', motivo: 'Consulta' }, true);
await probar('agendar_cita código inválido (zod)', 'agendar_cita', { mascota_id: 'Lola', fecha: martes, hora: '09:00', motivo: 'Consulta' }, true);
await probar('agendar_cita mascota inexistente', 'agendar_cita', { mascota_id: 'M-999', fecha: martes, hora: '09:00', motivo: 'Consulta' }, true);
await probar('agendar_cita 19:00 fuera de horario', 'agendar_cita', { mascota_id: 'M-013', fecha: martes, hora: '19:00', motivo: 'Consulta' }, true);
await probar('historial_vacunas por nombre', 'historial_vacunas', { mascota: 'Canela' }, false, (t) => t.includes('refuerzo anual'));
await probar('historial_vacunas inexistente', 'historial_vacunas', { mascota: 'Godzilla' }, true);
await probar('vacunas_proximas 7 días', 'vacunas_proximas', { dias: 7 }, false, (t) => t.includes('Canela'));
await probar('vacunas_proximas 200 días (zod)', 'vacunas_proximas', { dias: 200 }, true);
await probar('vacunas_vencidas este mes', 'vacunas_vencidas', { solo_este_mes: true }, false, (t) => t.includes('Rocky'));
await probar('vacunas_vencidas todas', 'vacunas_vencidas', {}, false, (t) => t.includes('Luna'));
await probar('vacunas_vencidas mes inválido (zod)', 'vacunas_vencidas', { mes: '2026-13' }, true);
await probar('indicadores', 'indicadores', {}, false, (t) => t.includes('porcentaje_inasistencia'));
await probar('consultar_citas de la mascota recién agendada', 'consultar_citas', { mascota: 'Lola' }, false, (t) => t.includes('Control de peso') && t.includes('"canal": "mcp"'));
await probar('consultar_citas por fecha', 'consultar_citas', { fecha: martes }, false, (t) => t.includes('16:00'));
await probar('consultar_citas sin filtros (próximas)', 'consultar_citas', {}, false, (t) => t.includes('id_cita'));
await probar('consultar_citas fecha inválida (zod)', 'consultar_citas', { fecha: '22/12/2026' }, true);
await probar('solicitudes_recientes', 'solicitudes_recientes', {}, false);
await probar('solicitudes_recientes estado inválido (zod)', 'solicitudes_recientes', { estado: 'borrada' }, true);

// Limpieza: cancela las dos citas creadas
const ids = [agendada, agendada2].map((t) => t.match(/"id": (\d+)/)).filter(Boolean).map((m) => Number(m[1]));
for (const id of ids) {
  await probar(`cancelar_cita ${id}`, 'cancelar_cita', { id_cita: id }, false);
  await probar(`cancelar_cita ${id} otra vez`, 'cancelar_cita', { id_cita: id }, true, (t) => t.includes('ya estaba cancelada'));
}
await probar('cancelar_cita id negativo (zod)', 'cancelar_cita', { id_cita: -4 }, true);
console.log(`\nResultado: ${ok} OK, ${fallas} fallas`);
await client.close();
process.exit(fallas ? 1 : 0);
