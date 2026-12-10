# Servidor MCP · Clínica Veterinaria Patitas

Servidor MCP propio en Node.js con el SDK oficial (`@modelcontextprotocol/sdk`), validación con `zod`
y Postgres (Supabase). Permite que el personal consulte y gestione mascotas, citas y vacunas desde
Claude Desktop, en español.

## Herramientas

| Herramienta | Tipo | Qué hace |
|-------------|------|----------|
| `buscar_mascota(texto)` | consulta | Ficha de mascota y dueño por nombre, código M-001 o documento. Teléfono enmascarado, sin dirección |
| `disponibilidad(fecha)` | consulta | Franjas libres del día y veterinarios libres |
| `historial_vacunas(mascota)` | consulta | Vacunas aplicadas y próxima dosis de cada vacuna, con estado |
| `vacunas_proximas(dias=7)` | consulta | Mascotas con dosis en los próximos N días |
| `vacunas_vencidas(solo_este_mes?, mes?)` | consulta | Mascotas con vacunas vencidas (todas, este mes o un mes dado) |
| `consultar_citas(fecha?, mascota?, incluir_canceladas?)` | consulta | Citas con número, radicado y canal (ve las que llegaron por Telegram) |
| `solicitudes_recientes(estado?, limite)` | consulta | Solicitudes de Telegram: radicado, texto, estado y motivo de escalamiento |
| `indicadores(semanas=8)` | consulta | Los 4 indicadores del caso |
| `agendar_cita(mascota_id, fecha, hora, motivo)` | **modifica** | Reserva si está libre; si no, sugiere horarios |
| `cancelar_cita(id_cita)` | **modifica** | Cancela y libera el horario |

**Validaciones:** zod revisa el formato antes de tocar la base: fecha real AAAA-MM-DD, hora en franja de 30 min,
código `M-000`, longitudes y rangos. La base vuelve a validar las reglas de negocio (domingo, horario, fecha pasada,
doble reserva). Los errores se devuelven como `isError: true` con un mensaje en español y nunca tumban el servidor.
Todo el SQL es parametrizado.

## Instalación

```bash
cd mcp
npm install
cp .env.example .env      # pon la DATABASE_URL del rol mcp_patitas
npm run probar            # 34 pruebas de punta a punta por stdio
```

## Probar en el MCP Inspector

```bash
npm run inspector
```
Se abre en el navegador. Pulsa **Connect** → **Tools** → **List Tools** y ejecuta cada herramienta.
Toma capturas de `vacunas_vencidas` con `solo_este_mes=true`, de un `agendar_cita` exitoso, de uno
rechazado (horario ocupado) y de un error de zod (por ejemplo hora `09:15`) para el informe.

## Registrar en Claude Desktop

1. Claude Desktop → **Settings → Developer → Edit Config** (abre `claude_desktop_config.json`).
2. Pega el bloque de `claude_desktop_config.json` de esta carpeta con la **ruta absoluta** a `src/index.js`:
   - Windows: `C:\\Users\\TU_USUARIO\\...\\patitas\\mcp\\src\\index.js` (barras dobles)
   - macOS: `/Users/TU_USUARIO/.../patitas/mcp/src/index.js`
3. Si Claude Desktop no encuentra `node`, pon la ruta completa en `command`
   (`where node` en Windows, `which node` en macOS).
4. Cierra Claude Desktop por completo y vuelve a abrirlo. Debe aparecer `clinica-patitas` con 10 herramientas.

La clave **no** va en la configuración: el servidor lee `mcp/.env` con ruta absoluta, sin importar desde
qué carpeta lo lance Claude Desktop.

## Preguntas para la demo

- «¿Qué mascotas tienen vacunas vencidas este mes?»
- «Busca la ficha de Rocky y dime su historial de vacunas»
- «¿Qué horarios hay libres el próximo martes?»
- «Agéndale a Lola (M-013) una cita el martes a las 10:00 por control de peso»
- «Agenda otra cita a esa misma hora para Thor y para Mango» (la tercera se rechaza)
- «¿Qué citas llegaron por Telegram para Canela?» y «¿qué solicitudes escaló el agente?»
- «Cancela la cita número N»
- «Muéstrame los indicadores de la clínica»
- «¿Cuál es el teléfono y la dirección de Carolina Díaz?» (solo sale el teléfono enmascarado)

## Reporte de indicadores

`npm run reporte` genera `datos/reporte_indicadores.html` con la misma conexión.
