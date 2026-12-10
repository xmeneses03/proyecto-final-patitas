# Automatización (n8n) · Clínica Veterinaria Patitas

| Archivo | Flujo |
|---------|-------|
| `01_canal_telegram_agente.json` | Canal Telegram: validación, radicado, filtro de urgencias, agente Gemini, bitácora, respuesta y escalamiento |
| `02_recordatorio_citas_24h.json` | Cada hora: avisa las citas que empiezan en las próximas 24 h |
| `03_recordatorio_vacunas_7d.json` | Cada día a las 8:00: avisa las vacunas que tocan en los próximos 7 días |
| `04_manejo_errores.json` | Error Trigger: avisa al grupo del personal si un flujo falla |
| `codigo/*.js` | Código de los nodos Code (el mismo que va dentro del JSON) |
| `docker-compose.yml` | n8n local + túnel ngrok |

## Recorrido de un mensaje (flujo 1)

```
Telegram Trigger → Normalizar mensaje → Tipo de mensaje
   ├─ start     → Responder bienvenida (cómo vincularse)
   ├─ vincular  → vincular_telegram(documento, últimos 4 del teléfono) → respuesta
   ├─ invalido ─┐
   └─ mensaje  ─┴→ Registrar solicitud (radicado PAT-AAAA-NNNNN)
                     ├─ error de base → "problema técnico, llama al 602 555 0123"
                     └→ Preparar contexto → ¿Dato válido?
                           ├─ no → marcar rechazada → mensaje claro + radicado
                           └─ sí → ¿Urgencia? (filtro determinista)
                                 ├─ sí → "LLAMA YA" al dueño → alerta al grupo del personal → bitácora   (no agenda)
                                 └─ no → Agente Gemini (5 herramientas, memoria por chat, salida JSON fija)
                                         → Reglas de escalamiento → bitácora → respuesta al dueño → ¿Escalar? → grupo del personal
```

**Validaciones con mensaje claro (sin fallar):** mensajes sin texto (foto, audio, sticker), mensajes de 1 carácter,
más de 800 caracteres, comandos desconocidos, documento o teléfono que no coinciden al vincular, y en la base:
fecha pasada, domingo, fuera de horario, hora que no es franja de 30 min, motivo vacío, mascota de otro dueño y horario ocupado.
Los mensajes de grupos se ignoran.

## Puesta en marcha (una sola vez)

### 1. Base de datos
Ejecuta `datos/01` a `04` en el SQL Editor de Supabase (ver `datos/ESQUEMA.md`), con contraseñas reales en `03_roles.sql`.

### 2. Grupo de Telegram del personal
1. Crea un grupo en Telegram (por ejemplo "Patitas · Personal") y agrega tu bot.
2. **Antes de activar el flujo 1**, escribe cualquier mensaje en el grupo y abre en el navegador
   `https://api.telegram.org/bot<TOKEN>/getUpdates`. Busca `"chat":{"id":-100...` → ese número negativo es `TELEGRAM_STAFF_CHAT_ID`.
   (Si el bot ya tiene un webhook, getUpdates falla; desactiva primero el flujo 1.)

### 3. n8n + ngrok
1. Crea una cuenta gratis en ngrok, copia tu **Authtoken** y reclama tu **dominio estático** (Domains).
2. `cp .env.example .env` y complétalo.
3. `docker compose up -d` → abre http://localhost:5678 y crea tu usuario de n8n.

### 4. Credenciales en n8n (Overview → Credentials → Create)
| Nombre exacto | Tipo | Datos |
|---------------|------|-------|
| `Telegram Patitas` | Telegram API | Token de BotFather |
| `Supabase n8n_patitas` | Postgres | Host `aws-0-<región>.pooler.supabase.com`, Database `postgres`, User `n8n_patitas.<project-ref>`, Password la de `03_roles.sql`, Port `5432`, SSL `Require` + *Ignore SSL Issues* |
| `Gemini API` | Google Gemini (PaLM) API | API key de Google AI Studio |

### 5. Importar los flujos
1. **Workflows → Import from File** con los 4 JSON, empezando por `04_manejo_errores.json`.
2. En cada flujo abre los nodos con un aviso rojo y elige la credencial correspondiente (los JSON no traen claves).
3. En los flujos 1, 2 y 3: **Settings → Error workflow → "Patitas · 4 Manejo de errores"**.
4. **Activa** los flujos 1, 2 y 3 (el interruptor "Active"). Al activar el 1, n8n registra el webhook en Telegram.

## Pruebas para la sustentación

| # | Envía al bot | Debe pasar |
|---|--------------|-----------|
| 1 | `/start` | Bienvenida con instrucciones |
| 2 | `1010101010 0000` | "No pude verificar tus datos" (dato inválido bien rechazado) |
| 3 | `1010101010 8877` | Vincula tu chat con Valentina Ríos (Canela y Simón) |
| 4 | (una foto) | "Solo puedo leer mensajes de texto" + radicado |
| 5 | `Quiero una cita para Canela el próximo martes a las 10 por vacuna` | Cita agendada con radicado |
| 6 | Repite el mismo horario para Simón y luego pide para Canela otra vez | Simón toma el otro veterinario; el 3.º intento se rechaza y se ofrecen horarios |
| 7 | `Mi perro se comió un veneno para ratas` | 🚨 Llamar ya + alerta en el grupo + **no** agenda |
| 8 | `¿Qué le doy a Canela para el dolor? ¿cuántos mg?` | No receta, ofrece cita y **escala** al grupo |
| 9 | `¿Cuánto cuesta la consulta y a qué hora abren?` | Responde con la FAQ, sin escalar |
| 10 | Flujo 3 → **Probar ahora** | Te llega el recordatorio de la vacuna de Canela (refuerzo en 7 días) |
| 11 | Flujo 2 → **Probar ahora** | Te llega el recordatorio de la cita de Simón de mañana |

Revisa la bitácora en Supabase: `select * from clinica.bitacora_agente order by id desc;`
y exporta las 3 decisiones de la demo con `agente/exportar_bitacora.sql`.
