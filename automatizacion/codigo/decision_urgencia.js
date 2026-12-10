// Nodo Code "Decisión de urgencia": salida con el MISMO esquema JSON del agente,
// generada sin modelo (regla determinista). No se agenda ninguna cita.
const c = $input.first().json;
const salida = {
  intencion: 'urgencia',
  prioridad: 'alta',
  urgencia: true,
  escalar: true,
  motivo_escalamiento: 'Filtro de urgencias: ' + c.palabras_urgencia.join(', '),
  confianza: 1,
  accion_realizada: 'ninguna',
  datos_cita: {},
  respuesta_usuario:
    '🚨 Esto puede ser una URGENCIA. Llama YA a la línea de urgencias de la clínica: 602 555 0123 y dirígete a la clínica (Cl 10 # 40-15, San Fernando). ' +
    'No esperes una cita normal. Ya avisamos al equipo veterinario.',
  reglas_aplicadas: ['filtro_urgencias'],
};
return [{
  json: {
    ...c,
    salida,
    respuesta_final: `${salida.respuesta_usuario}\n\nRadicado: ${c.radicado}`,
    herramientas: '',
    modelo: 'filtro_determinista',
    origen: 'filtro_urgencias',
  },
}];
