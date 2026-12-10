// Nodo Code "Normalizar mensaje": valida y clasifica el mensaje que llega de Telegram.
// tipo: ignorar | start | vincular | invalido | mensaje
// El filtro de urgencias es determinista (no depende del modelo): si detecta
// convulsiones, veneno o sangrado, el mensaje NUNCA llega al agendamiento.
const msg = $input.first().json.message ?? {};
const chatId = msg.chat?.id ?? null;
const texto = typeof msg.text === 'string' ? msg.text.trim() : '';
const sinTildes = (s) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase();

const r = {
  chat_id: chatId,
  nombre: (msg.from?.first_name ?? '').slice(0, 40),
  texto,
  texto_guardar: texto,
  tipo: 'mensaje',
  motivo_rechazo: null,
  urgencia: false,
  palabras_urgencia: [],
  documento: null,
  ultimos4: null,
};

let m;
if (!chatId) {
  r.tipo = 'ignorar';
} else if (msg.chat.type !== 'private') {
  r.tipo = 'ignorar'; // el bot no atiende grupos (por ejemplo, el grupo del personal)
} else if (!msg.text) {
  r.tipo = 'invalido';
  r.texto_guardar = `[${msg.photo ? 'foto' : msg.voice ? 'nota de voz' : msg.sticker ? 'sticker' : msg.document ? 'archivo' : 'mensaje sin texto'}]`;
  r.motivo_rechazo = 'Por ahora solo puedo leer mensajes de texto. Escríbeme tu solicitud, por ejemplo: "Quiero una cita para Luna el lunes a las 9".';
} else if (/^\/(start|ayuda|help)\b/i.test(texto)) {
  r.tipo = 'start';
} else if ((m = texto.match(/^(\d{6,12})\s+(\d{4})$/))) {
  r.tipo = 'vincular';
  r.documento = m[1];
  r.ultimos4 = m[2];
  r.texto_guardar = '[vinculación]'; // el documento no se guarda en la bitácora
} else if (texto.startsWith('/')) {
  r.tipo = 'invalido';
  r.motivo_rechazo = 'No conozco ese comando. Escribe /start para ver cómo usar el asistente.';
} else if (texto.length < 2) {
  r.tipo = 'invalido';
  r.motivo_rechazo = 'Tu mensaje es muy corto. Cuéntame qué necesitas, por ejemplo: "¿Cuánto cuesta la consulta?".';
} else if (texto.length > 800) {
  r.tipo = 'invalido';
  r.texto_guardar = texto.slice(0, 800);
  r.motivo_rechazo = 'Tu mensaje es muy largo (máximo 800 caracteres). Escríbelo de forma más corta, por favor.';
}

if (r.tipo === 'mensaje') {
  // "examen de sangre" no es una urgencia
  const t = sinTildes(texto).replace(/(examen|analisis|prueba|muestra|toma|perfil) de sangre/g, '');
  const patrones = {
    convulsiones: /convuls|ataque epilep|epilepsia/,
    envenenamiento: /venen|veneno|raticida|mata ?ratas|intoxic|\btoxico/,
    sangrado: /sangr|hemorrag/,
    'dificultad para respirar': /no respira|no puede respirar|se (esta )?ahoga/,
    atropellamiento: /atropell/,
    inconsciencia: /inconscien|desmay|no reacciona/,
  };
  r.palabras_urgencia = Object.entries(patrones).filter(([, re]) => re.test(t)).map(([k]) => k);
  r.urgencia = r.palabras_urgencia.length > 0;
}

return [{ json: r }];
