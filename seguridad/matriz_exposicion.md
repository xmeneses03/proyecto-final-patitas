# Matriz de exposición · Clínica Veterinaria Patitas

Principio: **cada pieza ve solo lo que necesita**. La regla del caso, «el teléfono y la dirección de un
dueño nunca se muestran a otro usuario», se cumple en la base de datos, no solo en el prompt.

## Qué ve cada actor

| Dato | Dueño por Telegram (agente) | Personal en Claude Desktop (MCP) | Grupo del personal (alertas) | Rol `n8n_patitas` | Rol `mcp_patitas` |
|------|-----------------------------|----------------------------------|------------------------------|-------------------|-------------------|
| Nombre de la mascota, especie, raza | Solo las suyas | Todas | La del caso escalado | Por funciones, filtrado por chat | Vista `v_ficha_mascota` |
| Nombre del dueño | Solo el suyo | Sí | Sí (para atender el caso) | Por funciones | Vista |
| **Teléfono del dueño** | ❌ Nunca | ⚠️ Enmascarado `******2233` | ❌ | ❌ Sin permiso en `duenos` | ❌ Sin permiso en `duenos` |
| **Dirección del dueño** | ❌ Nunca | ❌ Nunca | ❌ | ❌ | ❌ |
| Documento del dueño | ❌ (lo escribe él al vincularse; no se guarda en la bitácora) | Sí (sirve para buscar) | ❌ | Solo para verificar la vinculación | Vista |
| Vacunas y próximas dosis | Solo de sus mascotas | Todas | ❌ | Por funciones | Vistas |
| Citas | Solo las suyas | Todas | La del caso | Por funciones | Lectura de `citas` |
| Crear o cancelar citas | Solo para sus mascotas | Sí | ❌ | Solo por funciones `*_telegram` | Solo por funciones `agendar_cita` / `cancelar_cita` |
| Borrar registros | ❌ | ❌ | ❌ | ❌ Sin `DELETE` | ❌ Sin `DELETE` |
| Solicitudes de Telegram y decisión del agente | ❌ | Texto, estado y motivo (vista `v_solicitudes`) | El caso escalado | Solo insertar por función | Solo la vista |
| Prompt del sistema y herramientas | ❌ (el prompt prohíbe revelarlos) | — | — | — | — |
| Claves (bot, Gemini, Postgres) | ❌ | ❌ | ❌ | Credenciales cifradas en n8n | `mcp/.env` fuera del repo |

## Por qué

| Decisión | Razón |
|----------|-------|
| Esquema `clinica` en vez de `public` | Supabase publica `public` por la API REST con la clave `anon`; `clinica` no queda expuesto a internet. |
| `revoke all ... from public` + 2 roles propios | Si se filtra una clave, solo sirve para lo mínimo: no hay `DELETE`, no hay cambios de esquema y no se leen teléfonos. |
| Las tablas no se leen directamente: se usan vistas y funciones `security definer` | La vista `v_ficha_mascota` enmascara el teléfono y omite la dirección; las funciones validan antes de escribir. |
| El `chat_id` lo pone n8n, no el modelo | Aunque una inyección de instrucciones engañe al modelo, las herramientas solo operan sobre las mascotas de quien escribe. |
| Vincular Telegram exige documento **y** los últimos 4 dígitos del teléfono | Con solo el documento, cualquiera podría suplantar a un dueño y ver sus mascotas. |
| Filtro de urgencias y bloqueo de dosis en código | Las reglas críticas del caso no dependen de que el modelo obedezca. |
| Teléfono enmascarado también en el MCP | Lo que Claude Desktop recibe viaja a un proveedor de IA externo: se manda lo mínimo. |
| SQL parametrizado en n8n y en el MCP, validación zod en el MCP | Evita la inyección SQL y los datos malformados (ver `05_pruebas.sql`, prueba 30). |
| `statement_timeout = 10s` por rol | Una consulta costosa no tumba la base. |
| Puerto de n8n solo en `127.0.0.1` | El editor de n8n no queda expuesto; Telegram entra solo por el webhook vía ngrok. |
| Secretos en `.env` y en las credenciales de n8n; `.env` en `.gitignore` | Ninguna clave entra al repositorio (los JSON exportados solo nombran la credencial). |

## Secretos

| Secreto | Dónde vive | En el repositorio |
|---------|------------|-------------------|
| Token del bot de Telegram | Credencial `Telegram Patitas` en n8n | ❌ |
| API key de Gemini | Credencial `Gemini API` en n8n | ❌ |
| Contraseña de `n8n_patitas` | Credencial `Supabase n8n_patitas` en n8n | ❌ (`03_roles.sql` trae un marcador `CAMBIAR_...`) |
| Contraseña de `mcp_patitas` | `mcp/.env` | ❌ (`.env.example` sin valores) |
| ngrok authtoken, clave de cifrado de n8n, chat del personal | `automatizacion/.env` | ❌ |

Verificación antes de entregar: `git ls-files | grep -i env` solo debe mostrar archivos `.env.example`, y
`git log -p | grep -iE "AIza|bot[0-9]{8,}:|ngrok_|postgres(ql)?://[^<]*:[^<@]*@"` no debe encontrar nada.
