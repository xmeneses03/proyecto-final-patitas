# Clínica Veterinaria Patitas · Proyecto final SDA

Sistema que recibe solicitudes de los dueños de mascotas por **Telegram**, las valida y radica en **n8n**, las
clasifica y atiende con un **agente de IA (Gemini)**, las guarda en **Postgres (Supabase)**, mide **indicadores** y
deja que el personal consulte y gestione todo desde **Claude Desktop** mediante un **servidor MCP propio**.

**Caso 2 · Clínica veterinaria** (Clínica Veterinaria Patitas, Cali, ficticia): 2 veterinarios, de lunes a sábado
de 8:00 a 18:00, citas de 30 minutos, recordatorios de citas y vacunas, y detección de urgencias.

## Integrantes y roles

| Integrante | Rol | Carpeta |
|------------|-----|---------|
| Ximena Meneses (líder) | Integración y automatización | `/automatizacion` |
| Ximena Meneses | Agente de IA | `/agente` |
| Ximena Meneses | Servidor MCP | `/mcp` |
| Ximena Meneses | Datos, calidad y documentación | `/datos`, `/seguridad`, este README |

## Arquitectura

```mermaid
flowchart LR
  U[Dueño en Telegram] -->|mensaje| T[Telegram Trigger]
  subgraph n8n [n8n local + ngrok]
    T --> V[Validar y radicar]
    V -->|dato inválido| R1[Mensaje claro]
    V --> F{Filtro de urgencias}
    F -->|convulsiones / veneno / sangrado| URG[Llamar ya + alerta]
    F -->|no| A[AI Agent Gemini]
    A <--> H[5 herramientas]
    A --> E[Reglas de escalamiento + bitácora]
    S1[Cada hora: citas en 24 h] --> REC[Recordatorios]
    S2[Cada día: vacunas en 7 días] --> REC
  end
  E -->|respuesta + radicado| U
  E -->|escalar| P[Grupo del personal]
  URG --> P
  REC --> U
  H <--> DB[(Supabase Postgres<br/>esquema clinica)]
  V <--> DB
  REC <--> DB
  DB <--> MCP[Servidor MCP propio<br/>Node + SDK + zod]
  MCP <--> CD[Claude Desktop<br/>personal de la clínica]
  DB --> IND[Indicadores<br/>reporte HTML]
```

| Pieza | Herramienta | Dónde |
|-------|-------------|-------|
| 1. Automatización | n8n (Docker) + Telegram + ngrok | `/automatizacion` |
| 2. Agente de IA | Nodo AI Agent + Gemini 2.5 Flash, 5 herramientas, salida JSON fija | `/agente` |
| 3. Servidor MCP | Node.js + `@modelcontextprotocol/sdk` + zod + pg, 10 herramientas (8 de consulta, 2 que modifican) | `/mcp` |
| 4. Datos e indicadores | Supabase Postgres, 32 mascotas ficticias, 4 indicadores | `/datos` |
| 5. Seguridad | Roles mínimos, enmascarado, `.env`, prueba de inyección | `/seguridad` y en cada pieza |

n8n y el MCP usan **la misma base**: una cita pedida por Telegram aparece al instante en Claude Desktop.

## Instalación y ejecución

Requisitos: cuenta de Supabase, Docker, Node.js 18+, Claude Desktop, bot de Telegram (BotFather),
API key de Gemini (Google AI Studio) y cuenta gratis de ngrok.

1. **Base de datos** · Supabase → SQL Editor → ejecuta `datos/01_esquema.sql`, `02_logica.sql`, `03_roles.sql`
   (con contraseñas reales) y `04_datos_prueba.sql`. Detalle en [`datos/ESQUEMA.md`](datos/ESQUEMA.md).
2. **Servidor MCP** · `cd mcp && npm install && cp .env.example .env` (DATABASE_URL de `mcp_patitas`) →
   `npm run probar` → `npm run inspector` → registra en Claude Desktop. Detalle en [`mcp/README.md`](mcp/README.md).
3. **n8n** · `cd automatizacion && cp .env.example .env && docker compose up -d` → credenciales → importa
   los 4 flujos → actívalos. Detalle en [`automatizacion/README.md`](automatizacion/README.md).
4. **Indicadores** · `cd mcp && npm run reporte` → abre `datos/reporte_indicadores.html`.
5. **Día de la demo** · vuelve a ejecutar `datos/04_datos_prueba.sql` (las fechas son relativas al día de carga) y
   vuelve a vincular tu Telegram con `1010101010 8877`.

## Criterios de aceptación (lista de chequeo de la demostración)

| Criterio | Cómo se cumple | Evidencia |
|----------|----------------|-----------|
| Una cita pedida por Telegram queda registrada y no se puede reservar dos veces el mismo horario | `agendar_cita_telegram` + índice único `(veterinario, inicio)` en la base; con la franja llena devuelve horarios libres | Pruebas 4 a 7 de `datos/05_pruebas.sql`; demo en vivo |
| «Mi perro se comió un veneno para ratas» activa el mensaje de urgencia y no agenda una cita normal | Filtro determinista en `Normalizar mensaje` → rama de urgencia, sin pasar por el agente ni por `agendar_cita` | `automatizacion/codigo/normalizar_mensaje.js`; bitácora con `origen=filtro_urgencias` |
| Una mascota con refuerzo en 7 días recibe su recordatorio | Flujo 3 + `vacunas_por_recordar(7)`; Canela (M-006) tiene la rabia en 7 días | Pruebas 18 y 19; demo con «Probar ahora» |
| Desde Claude Desktop se responde «¿qué mascotas tienen vacunas vencidas este mes?» | Herramienta MCP `vacunas_vencidas(solo_este_mes=true)` | `mcp/resultado_pruebas.txt`; demo en vivo |

## Pruebas automatizadas

| Suite | Comando | Resultado |
|-------|---------|-----------|
| Base de datos (reglas, permisos, privacidad, inyección SQL) | `psql "$DATABASE_URL" -f datos/05_pruebas.sql` | 30/30 OK · `datos/resultado_pruebas.txt` |
| Servidor MCP por stdio (10 herramientas, casos normales y de error) | `cd mcp && npm run probar` | 34/34 OK · `mcp/resultado_pruebas.txt` |
| Agente (12 mensajes con clasificación esperada) | manual por Telegram | `agente/casos_prueba.md` |