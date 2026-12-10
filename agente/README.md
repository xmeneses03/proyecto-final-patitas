# Agente de IA · Clínica Veterinaria Patitas

Nodo **AI Agent** de n8n con el modelo **Gemini 3.5 Flash** (gratis desde Google AI Studio), dentro del flujo
`automatizacion/01_canal_telegram_agente.json`.

| Archivo | Contenido |
|---------|-----------|
| `prompt_sistema.md` | Prompt del sistema (el mismo del nodo; las partes `{{ }}` son expresiones de n8n) |
| `esquema_salida.json` | Esquema JSON fijo de la salida (nodo Structured Output Parser) |
| `casos_prueba.md` | Mensajes de prueba con la clasificación esperada y la obtenida |
| `exportar_bitacora.sql` | Consulta para exportar la bitácora a `bitacora/` |
| `bitacora/` | Bitácora de decisiones exportada después de las pruebas |

## Arquitectura del agente

```
mensaje validado ─► [filtro de urgencias determinista] ─► urgencia: responde "llama ya", escala, no agenda
                               │ no
                               ▼
            AI Agent (Gemini 3.5 Flash, temperatura 0.2, máx. 8 iteraciones)
              ├─ Memoria por chat (últimos 6 mensajes)
              ├─ Herramientas: consultar_faq · consultar_mis_mascotas · consultar_disponibilidad · agendar_cita · cancelar_cita
              └─ Structured Output Parser (esquema fijo)
                               ▼
            Reglas de escalamiento (código) ─► bitácora ─► respuesta ─► ¿escalar? ─► grupo del personal
```

## Herramientas (5; el mínimo es 3)

| Herramienta | Qué hace | Seguridad |
|-------------|----------|-----------|
| `consultar_faq` | Horarios, precios, ubicación, preparación para cirugía, plan de vacunas | Solo lectura de la tabla `faq` |
| `consultar_mis_mascotas` | Mascotas, vacunas y próximas citas del dueño | El `chat_id` lo pone n8n desde el Trigger, **no el modelo** |
| `consultar_disponibilidad` | Horarios libres de una fecha | Solo lectura |
| `agendar_cita` | Reserva si está libre (la base impide la doble reserva) | Solo mascotas del chat que escribe |
| `cancelar_cita` | Cancela una cita futura | Solo citas propias |

El modelo solo decide los parámetros marcados con `$fromAI` (mascota, fecha, hora, motivo, número de cita).
Quién es el dueño (`chat_id`) y el radicado los fija n8n, así que una instrucción maliciosa no puede
hacer que el agente consulte o modifique datos de otra persona.

## Salida estructurada (esquema fijo)

```json
{
  "intencion": "agendar | cancelar | consultar_citas | vacunas | faq | urgencia | consulta_medica | otro",
  "prioridad": "alta | media | baja",
  "urgencia": false,
  "escalar": false,
  "motivo_escalamiento": "",
  "confianza": 0.92,
  "accion_realizada": "ninguna | cita_agendada | cita_cancelada | informacion_entregada | pide_datos",
  "datos_cita": { "mascota": "Canela", "fecha": "2026-12-22", "hora": "10:00", "motivo": "Vacuna", "cita_id": 130 },
  "respuesta_usuario": "¡Listo! Canela tiene cita el 22/12 a las 10:00 con la Dra. Sofía Restrepo."
}
```

## Reglas de escalamiento a una persona

Las decide el modelo **y** las verifica el nodo Code `Reglas de escalamiento` (defensa en profundidad):

| Regla | Quién la aplica | Resultado |
|-------|-----------------|-----------|
| Convulsiones, veneno, sangrado, no respira, atropellado | Filtro determinista **antes** del modelo | Llama ya + alerta + no agenda, prioridad alta |
| Urgencia detectada por el modelo | Modelo + código | Escala, prioridad alta |
| Pide diagnóstico, medicamento o dosis | Modelo + código | No responde la parte médica; escala |
| La respuesta contiene una dosis (mg, ml, gotas, tabletas...) | Código | Reemplaza la respuesta y escala |
| Confianza < 0.7 | Código | Escala |
| Queja, pide una persona o intento de manipulación | Modelo | Escala |
| El modelo falla o la salida no cumple el esquema | Código | Respuesta segura y escala |

## Bitácora de decisiones

Cada solicitud deja una fila en `clinica.bitacora_agente`: radicado, entrada, intención, prioridad, urgencia,
escalado, motivo, confianza, herramientas usadas, salida JSON completa, modelo y origen
(`agente` o `filtro_urgencias`). La solicitud queda `resuelta` o `escalada`.
