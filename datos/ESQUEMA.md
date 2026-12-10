# Modelo de datos · Clínica Veterinaria Patitas

Base: **PostgreSQL en Supabase**, esquema `clinica` (no expuesto por la API REST de Supabase).
n8n y el servidor MCP se conectan a la **misma base** con roles distintos de permisos mínimos.

## Cómo cargarla

En Supabase → *SQL Editor*, ejecuta en orden (o con `psql "$DATABASE_URL" -f ...`):

| # | Archivo | Qué hace |
|---|---------|----------|
| 1 | `01_esquema.sql` | Tablas, restricciones e índices |
| 2 | `02_logica.sql` | Vistas, funciones de negocio, recordatorios e indicadores |
| 3 | `03_roles.sql` | Roles `n8n_patitas` y `mcp_patitas` (**cambia las contraseñas antes**) |
| 4 | `04_datos_prueba.sql` | 24 dueños, 32 mascotas, ~270 vacunas y ~120 citas ficticias |
| 5 | `05_pruebas.sql` | 30 pruebas de casos normales y de error (no deja cambios) |
| 6 | `06_indicadores.sql` | Consultas de los 4 indicadores |

`04_datos_prueba.sql` se regenera con `python3 generar_datos_prueba.py > 04_datos_prueba.sql`.
Las fechas son **relativas al día de carga**, así los escenarios de la demo siempre se cumplen:
vuelve a ejecutar el archivo 4 el día de la sustentación.

## Diagrama entidad-relación

```mermaid
erDiagram
  duenos ||--o{ mascotas : tiene
  mascotas ||--o{ vacunas_aplicadas : recibe
  mascotas ||--o{ citas : agenda
  veterinarios ||--o{ citas : atiende
  veterinarios ||--o{ vacunas_aplicadas : aplica
  plan_vacunacion ||--o{ vacunas_aplicadas : "regla por especie"
  duenos ||--o{ solicitudes : envia
  solicitudes ||--o{ bitacora_agente : "decisiones"
  citas ||--o{ recordatorios : "24 h"
  mascotas ||--o{ recordatorios : "vacuna 7 d"
```

## Tablas

| Tabla | Campos clave | Reglas |
|-------|--------------|--------|
| `duenos` | documento (único), nombre, telefono, direccion, telegram_chat_id | Teléfono celular colombiano de 10 dígitos. **Teléfono y dirección solo se leen enmascarados** (vista `v_ficha_mascota`). |
| `mascotas` | id `M-001`, nombre, especie (perro/gato), raza, fecha_nacimiento, dueno_id | |
| `veterinarios` | id, nombre, activo | 2 veterinarios |
| `plan_vacunacion` | especie, vacuna, dosis_serie, intervalo_serie_dias, edad_inicio_dias, refuerzo_dias | Plan del enunciado como datos (ver abajo) |
| `vacunas_aplicadas` | mascota_id, vacuna, dosis, fecha_aplicacion, veterinario_id | |
| `citas` | id, radicado, mascota_id, veterinario_id, inicio, fin (calculado), motivo, estado, canal, recordatorio_24h_enviado | Franjas de 30 min, lunes a sábado, de 8:00 a 17:30. **Índice único (veterinario, inicio) para citas no canceladas: la doble reserva es imposible incluso con peticiones simultáneas.** |
| `solicitudes` | radicado `PAT-2026-00001`, canal, chat_id, texto, estado, intencion, prioridad | Todo mensaje que entra por Telegram queda radicado |
| `bitacora_agente` | radicado, entrada, intencion, prioridad, urgencia, escalado, motivo_escalamiento, confianza, herramientas, salida (jsonb), origen | Cada decisión del agente o del filtro de urgencias |
| `recordatorios` | tipo (confirmacion_cita / cita_24h / vacuna_7d), cita_id, mascota_id, vacuna, fecha_objetivo, estado | Índices únicos para no enviar dos veces el mismo recordatorio |
| `faq` | categoria, tema, respuesta | Horarios, precios y preparación para cirugía (datos ficticios) |

Estados de cita: `agendada → confirmada → atendida | inasistencia`, o `cancelada`.

## Plan de vacunación (solo para el ejercicio, no es guía médica)

| Especie | Vacuna | Serie inicial | Refuerzo |
|---------|--------|---------------|----------|
| Perro | múltiple | 3 dosis cada 21 días desde las 6 semanas | anual |
| Perro | rabia | 1 dosis a las 12 semanas* | anual |
| Gato | triple felina | 1 dosis a las 8 semanas* | anual |
| Gato | rabia | 1 dosis a las 12 semanas* | anual |

\* Supuesto del equipo: el enunciado no fija la edad de la primera dosis.

**Próxima dosis** (vista `v_estado_vacunas`): si no tiene dosis → nacimiento + edad de inicio;
si la serie está incompleta → última + 21 días; si la serie está completa → última + 365 días.
Estado: `vencida` (antes de hoy), `proxima` (≤ 30 días) o `al_dia`.

## Funciones (la lógica vive en la base y la comparten n8n y el MCP)

| Función | Usada por | Qué hace |
|---------|-----------|----------|
| `disponibilidad(fecha)` | MCP, agente | Franjas libres con cupos por veterinario |
| `agendar_cita(mascota, fecha, hora, motivo, canal, radicado)` | MCP | Valida y reserva; si está ocupado, sugiere horarios libres |
| `cancelar_cita(id, dueno?)` | MCP | Cancela y libera el horario |
| `buscar_mascota(texto)` | MCP | Por nombre, código o documento; teléfono enmascarado |
| `indicadores()` | MCP, reporte | Los 4 indicadores en JSON |
| vistas `v_citas`, `v_solicitudes` | MCP | Citas y solicitudes de Telegram para el personal, sin teléfono ni dirección |
| `registrar_solicitud(chat, texto)` | n8n | Crea el radicado |
| `vincular_telegram(documento, ultimos4, chat)` | n8n | Vincula el chat con el dueño (verificación con 2 datos) |
| `mis_mascotas(chat)` | agente | Solo las mascotas del chat que escribe |
| `agendar_cita_telegram / cancelar_cita_telegram` | agente | Igual que arriba, restringido a las mascotas del chat |
| `registrar_decision(radicado, entrada, salida, herramientas, modelo, origen)` | n8n | Bitácora del agente y estado de la solicitud |
| `citas_por_recordar() / marcar_recordatorio_cita` | n8n | Recordatorio 24 h antes |
| `vacunas_por_recordar(7) / marcar_recordatorio_vacuna` | n8n | Aviso 7 días antes de la dosis |

Los errores de negocio se devuelven como `{"ok": false, "mensaje": "..."}`: n8n y el MCP
le muestran al usuario un mensaje claro en vez de fallar.

## Escenarios de la demo incluidos en los datos

| Escenario | Datos |
|-----------|-------|
| Dueña demo para vincular tu Telegram | **Valentina Ríos**, documento `1010101010`, últimos 4 del teléfono `8877` |
| Refuerzo en 7 días (criterio de aceptación) | **Canela (M-006)**, rabia, de Valentina. También Bambam (M-029) |
| Recordatorio 24 h | **Simón (M-007)** de Valentina tiene cita mañana a las 9:00 |
| Doble reserva | Mañana a las 10:00 los dos veterinarios ya están ocupados |
| Vacunas vencidas este mes | 7 mascotas (Rocky, Max, Mía, Zeus, Nube, Hachi, Coco) |
| Registros del enunciado | M-001 a M-005 con sus fechas originales |
