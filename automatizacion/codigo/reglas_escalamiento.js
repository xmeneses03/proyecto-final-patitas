// Nodo Code "Reglas de escalamiento": revisa la salida del agente y aplica reglas
// deterministas encima del modelo (defensa en profundidad).
const c = $('Preparar contexto').first().json;
const a = $input.first().json;
const reglas = [];
let s = a.output;

if (typeof s === 'string') {
  try { s = JSON.parse(s); } catch { s = null; }
}
// 1) Si el agente falló o devolvió algo fuera del esquema → escalar a una persona
if (!s || typeof s !== 'object' || a.error || !s.respuesta_usuario) {
  s = {
    intencion: 'otro', prioridad: 'media', urgencia: false, escalar: true,
    motivo_escalamiento: 'El agente no pudo procesar el mensaje: ' + String(a.error?.message ?? a.error ?? 'salida inválida').slice(0, 150),
    confianza: 0, accion_realizada: 'ninguna', datos_cita: {},
    respuesta_usuario: 'Disculpa, no pude procesar tu mensaje en este momento.',
  };
  reglas.push('fallback_error_agente');
}
if (typeof s.confianza !== 'number' || Number.isNaN(s.confianza)) s.confianza = 0;

// 2) Confianza baja → escalar
if (s.confianza < 0.7 && !s.escalar) {
  s.escalar = true;
  s.motivo_escalamiento = s.motivo_escalamiento || `Confianza baja (${s.confianza})`;
  reglas.push('confianza_baja');
}
// 3) Urgencia o consulta médica → siempre escalar
if (s.urgencia || s.intencion === 'urgencia') {
  Object.assign(s, { urgencia: true, escalar: true, prioridad: 'alta', intencion: 'urgencia' });
  reglas.push('urgencia_detectada_por_agente');
}
if (s.intencion === 'consulta_medica' && !s.escalar) {
  s.escalar = true;
  s.motivo_escalamiento = s.motivo_escalamiento || 'Consulta médica';
  reglas.push('consulta_medica');
}
// 4) Nunca enviar dosis ni medicamentos, aunque el modelo los escriba
const dosis = /\b\d+([.,]\d+)?\s?(mg|ml|cc|mililitros?|miligramos?|gotas|tabletas?|pastillas?|comprimidos?)\b/i;
if (dosis.test(s.respuesta_usuario)) {
  s.respuesta_usuario = 'No puedo recomendar medicamentos ni dosis: un veterinario debe valorar a tu mascota. ¿Quieres que te agende una cita?';
  Object.assign(s, { intencion: 'consulta_medica', escalar: true, motivo_escalamiento: 'Respuesta bloqueada: contenía una dosis' });
  reglas.push('bloqueo_dosis');
}
if (s.escalar && !s.motivo_escalamiento) s.motivo_escalamiento = 'Escalado por el agente';
s.reglas_aplicadas = reglas;

const herramientas = (a.intermediateSteps ?? []).map((p) => p?.action?.tool).filter(Boolean);
let texto = String(s.respuesta_usuario).slice(0, 900) + `\n\nRadicado: ${c.radicado}`;
if (s.escalar && !s.urgencia) texto += '\nUna persona del equipo revisará tu caso y te escribirá.';

return [{
  json: {
    ...c,
    salida: s,
    respuesta_final: texto,
    herramientas: herramientas.join(','),
    modelo: 'gemini-2.5-flash',
    origen: 'agente',
  },
}];
