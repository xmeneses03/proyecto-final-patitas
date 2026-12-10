// Genera datos/reporte_indicadores.html con los 4 indicadores calculados en la base.
//   cd mcp && npm run reporte
// Usa la misma conexión (y el mismo rol de solo lectura) que el servidor MCP.
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import fs from 'node:fs';
import { q, pool } from '../src/db.js';

const SALIDA = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../datos/reporte_indicadores.html');
const [{ r }] = await q('select clinica.indicadores(8) as r');
await pool.end();

const esc = (s) => String(s ?? '').replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const semanas = r.citas_por_semana;
const max = Math.max(1, ...semanas.map((s) => s.citas));
const fmtSemana = (d) => { const [, m, dd] = d.split('-'); return `${dd}/${m}`; };
const rec = Object.fromEntries(r.recordatorios.map((x) => [x.tipo, x]));
const cerradas = semanas.filter((s) => s.atendidas + s.inasistencias > 0);
const promedio = cerradas.length ? (cerradas.reduce((a, s) => a + s.citas, 0) / cerradas.length).toFixed(1) : 0;
const enviados = r.recordatorios.reduce((a, x) => a + x.enviados, 0);

// Barras SVG (una sola serie: citas no canceladas por semana)
const W = 640, H = 220, PADL = 32, PADB = 28, PADT = 16;
const bw = (W - PADL) / semanas.length;
const y = (v) => PADT + (H - PADT - PADB) * (1 - v / max);
const barras = semanas.map((s, i) => {
  const x = PADL + i * bw + 6, w = bw - 12, top = y(s.citas), base = H - PADB, h = Math.max(0, base - top);
  const rr = Math.min(4, w / 2, h);
  const d = `M${x},${base} V${top + rr} Q${x},${top} ${x + rr},${top} H${x + w - rr} Q${x + w},${top} ${x + w},${top + rr} V${base} Z`;
  const tip = `Semana del ${fmtSemana(s.semana)}: ${s.citas} citas · ${s.atendidas} atendidas · ${s.inasistencias} inasistencias · ${s.pendientes} pendientes`;
  return `<g class="bar" tabindex="0" data-tip="${esc(tip)}"><rect x="${PADL + i * bw}" y="${PADT}" width="${bw}" height="${H - PADT - PADB}" fill="transparent"/>
    <path d="${d}"/><text x="${x + w / 2}" y="${H - 8}" class="eje" text-anchor="middle">${fmtSemana(s.semana)}</text></g>`;
}).join('');
const grid = [0, 0.5, 1].map((f) => {
  const v = Math.round(max * f), yy = y(v);
  return `<line x1="${PADL}" x2="${W}" y1="${yy}" y2="${yy}" class="grid"/><text x="${PADL - 6}" y="${yy + 4}" class="eje" text-anchor="end">${v}</text>`;
}).join('');

const html = `<!DOCTYPE html>
<html lang="es"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Indicadores · Clínica Veterinaria Patitas</title>
<style>
:root{--bg:#fff;--surface:#fff;--text:#191919;--muted:#666;--line:#e6e6e6;--serie:#257de0;--good:#0aac23;--crit:#dc3c3d;color-scheme:light dark}
@media (prefers-color-scheme:dark){:root{--bg:#111;--surface:#191919;--text:#efefef;--muted:#9c9c9c;--line:#333;--serie:#338ced;--good:#0aac23;--crit:#eb6263}}
body{margin:0;background:var(--bg);color:var(--text);font:15px/1.5 system-ui,-apple-system,"Segoe UI",sans-serif}
main{max-width:760px;margin:0 auto;padding:32px 20px 48px}
h1{font-size:22px;margin:0 0 4px}h2{font-size:16px;margin:32px 0 8px}
.sub{color:var(--muted);margin:0 0 24px}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(160px,1fr));gap:12px}
.tile{background:var(--surface);border:1px solid var(--line);border-radius:10px;padding:14px 16px}
.tile .n{font-size:30px;font-weight:600;font-variant-numeric:tabular-nums}
.tile .l{color:var(--muted);font-size:13px}
.chip{display:inline-block;font-size:12px;padding:1px 8px;border-radius:99px;border:1px solid var(--line);margin-left:4px}
svg{width:100%;height:auto;display:block}
.bar path{fill:var(--serie)}.bar:hover path,.bar:focus path{opacity:.8}.bar{outline:none;cursor:default}
.grid{stroke:var(--line);stroke-width:1}.eje{fill:var(--muted);font-size:11px}
#tip{position:fixed;pointer-events:none;background:var(--surface);color:var(--text);border:1px solid var(--line);border-radius:6px;padding:6px 10px;font-size:13px;box-shadow:0 2px 8px #0002;display:none;max-width:280px}
table{border-collapse:collapse;width:100%;font-variant-numeric:tabular-nums;font-size:14px}
th,td{text-align:right;padding:6px 8px;border-bottom:1px solid var(--line)}th:first-child,td:first-child{text-align:left}
th{color:var(--muted);font-weight:500}
details{margin-top:12px}summary{cursor:pointer;color:var(--muted)}
.nota{color:var(--muted);font-size:13px}
</style></head><body><main>
<h1>Indicadores · Clínica Veterinaria Patitas</h1>
<p class="sub">Generado el ${esc(r.generado_en)} (hora de Colombia) desde la base de datos. Datos ficticios.</p>

<div class="tiles">
  <div class="tile"><div class="n">${promedio}</div><div class="l">Citas por semana (promedio de ${cerradas.length} semanas)</div></div>
  <div class="tile"><div class="n">${r.inasistencia.porcentaje_inasistencia ?? 0} %</div><div class="l">Inasistencia (${r.inasistencia.inasistencias} de ${r.inasistencia.citas_cerradas} citas cerradas)</div></div>
  <div class="tile"><div class="n">${r.vacunas.al_dia} / ${r.vacunas.vencidas}</div><div class="l">Mascotas con vacunas al día / vencidas (${r.vacunas.porcentaje_al_dia} % al día)</div></div>
  <div class="tile"><div class="n">${enviados}</div><div class="l">Recordatorios enviados (${rec.cita_24h?.enviados ?? 0} de citas · ${rec.vacuna_7d?.enviados ?? 0} de vacunas)</div></div>
</div>

<h2>1 · Citas por semana</h2>
<p class="nota">Citas no canceladas, semana que empieza el lunes indicado. Pasa el cursor por una barra para ver el detalle.</p>
<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="Citas por semana">${grid}${barras}</svg>
<details><summary>Ver tabla</summary><table><tr><th>Semana</th><th>Citas</th><th>Atendidas</th><th>Inasistencias</th><th>Canceladas</th><th>Pendientes</th></tr>
${semanas.map((s) => `<tr><td>${s.semana}</td><td>${s.citas}</td><td>${s.atendidas}</td><td>${s.inasistencias}</td><td>${s.canceladas}</td><td>${s.pendientes}</td></tr>`).join('')}
</table></details>

<h2>2 · Porcentaje de inasistencia</h2>
<table><tr><th>Citas cerradas</th><th>Inasistencias</th><th>% inasistencia</th></tr>
<tr><td>${r.inasistencia.citas_cerradas}</td><td>${r.inasistencia.inasistencias}</td><td>${r.inasistencia.porcentaje_inasistencia} %</td></tr></table>
<p class="nota">Inasistencias ÷ (atendidas + inasistencias). Las canceladas no cuentan porque el dueño avisó.</p>

<h2>3 · Mascotas con vacunas al día frente a vencidas</h2>
<table><tr><th>Mascotas</th><th>Al día <span class="chip">✓</span></th><th>Vencidas <span class="chip">!</span></th><th>% al día</th></tr>
<tr><td>${r.vacunas.mascotas}</td><td>${r.vacunas.al_dia}</td><td>${r.vacunas.vencidas}</td><td>${r.vacunas.porcentaje_al_dia} %</td></tr></table>
<p class="nota">Una mascota está vencida si al menos una vacuna de su plan debió aplicarse antes de hoy.</p>

<h2>4 · Recordatorios enviados</h2>
<table><tr><th>Tipo</th><th>Enviados</th><th>Fallidos</th><th>Sin Telegram</th></tr>
${r.recordatorios.map((x) => `<tr><td>${x.tipo === 'cita_24h' ? 'Cita (24 h antes)' : x.tipo === 'vacuna_7d' ? 'Vacuna (7 días antes)' : esc(x.tipo)}</td><td>${x.enviados}</td><td>${x.fallidos}</td><td>${x.sin_telegram}</td></tr>`).join('')}
</table>

<h2>Solicitudes por Telegram</h2>
<table><tr><th>Total</th><th>Escaladas a una persona</th><th>Rechazadas por validación</th></tr>
<tr><td>${r.solicitudes.total}</td><td>${r.solicitudes.escaladas}</td><td>${r.solicitudes.rechazadas}</td></tr></table>
<div id="tip" role="tooltip"></div>
</main>
<script>
const tip=document.getElementById('tip');
document.querySelectorAll('.bar').forEach(b=>{
  const show=(x,y)=>{tip.textContent=b.dataset.tip;tip.style.display='block';tip.style.left=Math.min(x+12,innerWidth-300)+'px';tip.style.top=(y+12)+'px'};
  b.addEventListener('mousemove',e=>show(e.clientX,e.clientY));
  b.addEventListener('focus',()=>{const r=b.getBoundingClientRect();show(r.left,r.top)});
  b.addEventListener('mouseleave',()=>tip.style.display='none');b.addEventListener('blur',()=>tip.style.display='none');
});
</script></body></html>`;

fs.writeFileSync(SALIDA, html);
console.error(`Reporte generado: ${SALIDA}`);
