// Nodo Code "Preparar contexto": une el mensaje validado con el radicado creado en la base.
const n = $('Normalizar mensaje').first().json;
const r = $input.first().json.r ?? {};
return [{
  json: {
    ...n,
    radicado: r.radicado,
    vinculado: Boolean(r.vinculado),
    dueno_id: r.dueno_id ?? null,
    dueno: r.dueno ?? n.nombre,
  },
}];
