"""
Genera 04_datos_prueba.sql con datos FICTICIOS (Ley 1581 de 2012: ningún dato real).

Las fechas se escriben relativas a clinica.hoy() para que los escenarios de la
demostración (vacunas vencidas este mes, refuerzo en 7 días, cita de mañana)
se cumplan el día en que se cargue la base. Los 5 registros del enunciado se
conservan con sus fechas originales.

Uso:  python3 generar_datos_prueba.py > 04_datos_prueba.sql
"""
import random

random.seed(2026)
out = []
w = out.append

def esc(s):
    return "'" + str(s).replace("'", "''") + "'"

def hoy(n):
    """Fecha relativa: hoy() - n días."""
    return f"(clinica.hoy() - {n})" if n >= 0 else f"(clinica.hoy() + {-n})"

w("-- Datos de prueba FICTICIOS · generado por generar_datos_prueba.py (no editar a mano)")
w("-- Nombres, documentos y teléfonos son inventados.")
w("begin;")
w("truncate clinica.bitacora_agente, clinica.recordatorios, clinica.citas, clinica.solicitudes,")
w("         clinica.vacunas_aplicadas, clinica.mascotas, clinica.duenos, clinica.veterinarios, clinica.faq restart identity cascade;")
w("alter sequence clinica.radicado_seq restart with 1;")
w("")
w("insert into clinica.veterinarios (nombre) values ('Dra. Sofía Restrepo'), ('Dr. Mateo Cárdenas');")
w("")

# ---------------- Dueños ----------------
duenos = [
    # (documento, nombre, telefono, direccion)
    ("1107001001", "Carolina Díaz",    "3001112233", "Cra 66 # 9-21, Cali"),
    ("1107001002", "Andrés López",     "3014445566", "Cl 5 # 38-14, Cali"),
    ("1107001003", "Paula Vélez",      "3027778899", "Av 6N # 25-40, Cali"),
    ("1107001004", "Juan Pérez",       "3150001122", "Cl 70 # 1-35, Cali"),
    ("1107001005", "Marta Gil",        "3163334455", "Cra 100 # 16-20, Cali"),
    ("1010101010", "Valentina Ríos",   "3109998877", "Cl 9 # 44-10, Cali"),   # dueña DEMO (vincula tu Telegram)
    ("1107001007", "Santiago Mejía",   "3112223344", "Cra 24 # 3-50, Cali"),
    ("1107001008", "Laura Ospina",     "3125556677", "Cl 13 # 80-15, Cali"),
    ("1107001009", "Felipe Arango",    "3138889900", "Cra 1 # 47-60, Cali"),
    ("1107001010", "Daniela Correa",   "3141231234", "Cl 34 # 2-10, Cali"),
    ("1107001011", "Camilo Rendón",    "3174564567", "Av Roosevelt # 30-12, Cali"),
    ("1107001012", "Isabel Montoya",   "3187897890", "Cl 18 # 122-30, Cali"),
    ("1107001013", "Julián Castaño",   "3191472583", "Cra 56 # 5-70, Cali"),
    ("1107001014", "Natalia Herrera",  "3202583691", "Cl 15 # 26-80, Cali"),
    ("1107001015", "Ricardo Salazar",  "3213692581", "Cra 39 # 9-11, Cali"),
    ("1107001016", "Mónica Quintero",  "3009871234", "Cl 44 # 4N-20, Cali"),
    ("1107001017", "Esteban Giraldo",  "3016549873", "Cra 80 # 13-45, Cali"),
    ("1107001018", "Ana María Duque",  "3023216549", "Cl 25 # 100-02, Cali"),
    ("1107001019", "Tomás Zapata",     "3157418529", "Cra 8 # 21-33, Cali"),
    ("1107001020", "Gabriela Rojas",   "3168529637", "Cl 62 # 2B-18, Cali"),
    ("1107001021", "Sebastián Muñoz",  "3179637412", "Cra 44 # 12-09, Cali"),
    ("1107001022", "Lucía Patiño",     "3186547891", "Cl 3 # 65-77, Cali"),
    ("1107001023", "Diego Cardona",    "3193571598", "Av Pasoancho # 70-10, Cali"),
    ("1107001024", "Mariana Toro",     "3051597534", "Cra 98 # 42-36, Cali"),
]
w("insert into clinica.duenos (documento, nombre, telefono, direccion) values")
w(",\n".join(f"  ({esc(d)}, {esc(n)}, {esc(t)}, {esc(a)})" for d, n, t, a in duenos) + ";")
w("")

# ---------------- Mascotas ----------------
# (id, nombre, especie, raza, nacimiento (str fija o int días de edad), dueno_idx (1-based), escenario)
# escenarios: pdf (historial fijo), al_dia, vencida_mes, vencida_antigua, proxima7, proxima30,
#             cachorro_ok, cachorro_atrasado
mascotas = [
    ("M-001", "Luna",   "perro", "Criollo",          "2025-08-10", 1, "pdf"),
    ("M-002", "Michi",  "gato",  "Siamés",           "2023-04-02", 2, "pdf"),
    ("M-003", "Rocky",  "perro", "Labrador",         "2022-01-15", 3, "pdf"),
    ("M-004", "Nala",   "gato",  "Criollo",          "2024-06-30", 4, "pdf"),
    ("M-005", "Toby",   "perro", "Beagle",           "2026-09-01", 5, "pdf"),
    ("M-006", "Canela", "perro", "Golden Retriever", 1460, 6, "proxima7"),     # DEMO: refuerzo en 7 días
    ("M-007", "Simón",  "gato",  "Persa",            900,  6, "al_dia"),       # DEMO: cita mañana
    ("M-008", "Max",    "perro", "Pastor Alemán",    2200, 7, "vencida_mes"),
    ("M-009", "Kiara",  "gato",  "Criollo",          1300, 8, "al_dia"),
    ("M-010", "Bruno",  "perro", "Bulldog Francés",  1700, 9, "vencida_antigua"),
    ("M-011", "Mía",    "gato",  "Angora",           2600, 10, "vencida_mes"),
    ("M-012", "Thor",   "perro", "Husky",            1100, 11, "al_dia"),
    ("M-013", "Lola",   "perro", "Poodle",           3000, 12, "proxima30"),
    ("M-014", "Oliver", "gato",  "Bengalí",          700,  13, "al_dia"),
    ("M-015", "Coco",   "perro", "Shih Tzu",         90,   14, "cachorro_ok"),
    ("M-016", "Zeus",   "perro", "Rottweiler",       2500, 15, "vencida_mes"),
    ("M-017", "Pelusa", "gato",  "Criollo",          4000, 16, "vencida_antigua"),
    ("M-018", "Duque",  "perro", "Criollo",          1900, 17, "al_dia"),
    ("M-019", "Frida",  "perro", "Pug",              800,  18, "al_dia"),
    ("M-020", "Salem",  "gato",  "Criollo",          1500, 19, "proxima30"),
    ("M-021", "Rocco",  "perro", "Boxer",            75,   20, "cachorro_atrasado"),
    ("M-022", "Mango",  "perro", "Criollo",          2800, 21, "al_dia"),
    ("M-023", "Nube",   "gato",  "Ragdoll",          1000, 22, "vencida_mes"),
    ("M-024", "Lupe",   "perro", "Dálmata",          1250, 23, "al_dia"),
    ("M-025", "Tom",    "gato",  "Criollo",          3300, 24, "al_dia"),
    ("M-026", "Kira",   "perro", "Schnauzer",        600,  7,  "vencida_antigua"),
    ("M-027", "Milo",   "perro", "Cocker Spaniel",   55,   9,  "cachorro_ok"),
    ("M-028", "Gala",   "gato",  "Siamés",           2000, 12, "al_dia"),
    ("M-029", "Bambam", "perro", "Criollo",          1650, 15, "proxima7"),
    ("M-030", "Cleo",   "gato",  "Criollo",          420,  19, "al_dia"),
    ("M-031", "Hachi",  "perro", "Akita",            3600, 21, "vencida_mes"),
    ("M-032", "Pixel",  "gato",  "Esfinge",          260,  24, "al_dia"),
]
w("insert into clinica.mascotas (id, nombre, especie, raza, fecha_nacimiento, dueno_id) values")
rows = []
for mid, nom, esp, raza, nac, di, _ in mascotas:
    f = f"date {esc(nac)}" if isinstance(nac, str) else hoy(nac)
    rows.append(f"  ({esc(mid)}, {esc(nom)}, {esc(esp)}, {esc(raza)}, {f}, {di})")
w(",\n".join(rows) + ";")
w("")

# ---------------- Vacunas ----------------
PLAN = {
    "perro": [("multiple", 3, 21, 42), ("rabia", 1, None, 84)],
    "gato":  [("triple_felina", 1, None, 56), ("rabia", 1, None, 84)],
}
vac = []  # (mascota, vacuna, dosis, expr_fecha, vet)

def vet():
    return random.choice([1, 2])

# Historial fijo de los 5 registros del enunciado (+ dosis anteriores coherentes)
fijas = [
    ("M-001", "multiple", 1, "2025-09-21"), ("M-001", "multiple", 2, "2025-10-12"),
    ("M-002", "triple_felina", 1, "2023-05-28"), ("M-002", "triple_felina", 2, "2024-11-15"),
    ("M-002", "triple_felina", 3, "2025-11-20"), ("M-002", "rabia", 1, "2026-02-10"),
    ("M-003", "multiple", 1, "2022-02-26"), ("M-003", "multiple", 2, "2022-03-19"),
    ("M-003", "multiple", 3, "2022-04-09"), ("M-003", "multiple", 4, "2025-03-20"),
    ("M-003", "multiple", 5, "2026-03-15"), ("M-003", "rabia", 1, "2024-11-28"),
    ("M-003", "rabia", 2, "2025-12-01"),
    ("M-004", "triple_felina", 1, "2024-08-25"), ("M-004", "triple_felina", 2, "2026-01-10"),
    ("M-004", "rabia", 1, "2025-07-15"),
    ("M-005", "multiple", 1, "2026-10-13"),
]
for m, v, d, f in fijas:
    vac.append((m, v, d, f"date {esc(f)}", vet()))

def adulto(mid, esp, edad, ultima_hace):
    """Serie inicial completa + refuerzos anuales; el último hace `ultima_hace` días por vacuna."""
    for i, (v, serie, inter, ini) in enumerate(PLAN[esp]):
        u = ultima_hace[i]
        dosis = []
        # serie inicial
        for k in range(serie):
            dosis.append(edad - ini - k * (inter or 0))
        fin_serie = dosis[-1]
        # refuerzos hacia atrás desde el último
        refs = []
        x = u
        while x < fin_serie - 300:
            refs.append(x)
            x += 365 + random.randint(-10, 10)
        todas = dosis + sorted(refs, reverse=True)
        for n, hace in enumerate(todas, start=1):
            vac.append((mid, v, n, hoy(hace), vet()))

for mid, nom, esp, raza, nac, di, esc_ in mascotas:
    if esc_ == "pdf":
        continue
    edad = nac
    if esc_ == "al_dia":
        adulto(mid, esp, edad, [random.randint(40, 290), random.randint(40, 290)])
    elif esc_ == "proxima7":
        adulto(mid, esp, edad, [random.randint(60, 200), 358])            # rabia vence en 7 días
    elif esc_ == "proxima30":
        adulto(mid, esp, edad, [random.randint(337, 350), random.randint(60, 200)])
    elif esc_ == "vencida_mes":
        adulto(mid, esp, edad, [random.randint(60, 200), 365 + random.choice([2, 3, 4, 5])])
    elif esc_ == "vencida_antigua":
        adulto(mid, esp, edad, [random.randint(420, 520), random.randint(400, 480)])
    elif esc_ == "cachorro_ok":
        # serie de múltiple al día según la edad
        for k in range(3):
            hace = edad - 42 - 21 * k
            if hace >= 0:
                vac.append((mid, "multiple", k + 1, hoy(hace), vet()))
    elif esc_ == "cachorro_atrasado":
        vac.append((mid, "multiple", 1, hoy(edad - 42), vet()))   # le faltó la dosis 2

w("insert into clinica.vacunas_aplicadas (mascota_id, vacuna, dosis, fecha_aplicacion, veterinario_id) values")
w(",\n".join(f"  ({esc(m)}, {esc(v)}, {d}, {f}, {vt})" for m, v, d, f, vt in vac) + ";")
w("")

# ---------------- Citas ----------------
motivos = ["Consulta general", "Vacunación", "Control de peso", "Desparasitación", "Revisión de piel",
           "Control postoperatorio", "Limpieza dental", "Revisión de oídos", "Consulta por vómito",
           "Corte de uñas", "Chequeo anual", "Esterilización (valoración)"]
horas = [f"{h:02d}:{m:02d}" for h in range(8, 18) for m in (0, 30)]
ids = [m[0] for m in mascotas]
usados = set()
citas = []
# Pasadas: 8 semanas hacia atrás
for dia in range(1, 57):
    for _ in range(random.randint(1, 3)):
        h = random.choice(horas); v = random.choice([1, 2])
        if (dia, h, v) in usados:
            continue
        usados.add((dia, h, v))
        r = random.random()
        estado = "atendida" if r < 0.78 else ("inasistencia" if r < 0.93 else "cancelada")
        citas.append((random.choice(ids), v, -dia, h, random.choice(motivos), estado, "telefono"))
# Futuras: próximas 2 semanas
for dia in range(2, 15):
    for _ in range(random.randint(0, 2)):
        h = random.choice(horas); v = random.choice([1, 2])
        if (dia, h, v) in usados:
            continue
        usados.add((dia, h, v))
        citas.append((random.choice(ids), v, dia, h, random.choice(motivos), "agendada", "telefono"))
# DEMO: Simón (dueña demo) tiene cita mañana a las 09:00 → recordatorio de 24 h
citas.append(("M-007", 1, 1, "09:00", "Chequeo anual", "agendada", "telefono"))
# DEMO doble reserva: mañana 10:00 los dos veterinarios quedan ocupados
citas.append(("M-012", 1, 1, "10:00", "Vacunación", "agendada", "telefono"))
citas.append(("M-022", 2, 1, "10:00", "Consulta general", "agendada", "telefono"))

w("-- Las citas que caerían en domingo pasan al lunes (clinica.dia_habil); si eso choca con otra, se omite.")
w("insert into clinica.citas (mascota_id, veterinario_id, inicio, motivo, estado, canal, cancelada_en) values")
rows = []
for m, v, dia, h, mot, est, canal in citas:
    canc = "now()" if est == "cancelada" else "null"
    rows.append(f"  ({esc(m)}, {v}, clinica.dia_habil({dia}) + time {esc(h)}, {esc(mot)}, {esc(est)}, {esc(canal)}, {canc})")
w(",\n".join(rows) + "\non conflict do nothing;")
w("")

# ---------------- Recordatorios históricos ----------------
w("-- Recordatorios ya enviados (histórico): 24 h antes de la mayoría de citas pasadas")
w("insert into clinica.recordatorios (tipo, cita_id, mascota_id, estado, enviado_en)")
w("select 'cita_24h', c.id, c.mascota_id, case when c.id % 7 = 0 then 'sin_telegram' else 'enviado' end,")
w("       (c.inicio - interval '24 hours') at time zone 'America/Bogota'")
w("from clinica.citas c where c.inicio < clinica.ahora() and c.id % 4 <> 0;")
w("update clinica.citas set recordatorio_24h_enviado = true where id in (select cita_id from clinica.recordatorios);")
w("")
w("insert into clinica.recordatorios (tipo, mascota_id, vacuna, fecha_objetivo, estado, enviado_en)")
w("select 'vacuna_7d', v.mascota_id, v.vacuna, v.fecha_aplicacion, 'enviado', (v.fecha_aplicacion - 7)::timestamp at time zone 'America/Bogota'")
w("from clinica.vacunas_aplicadas v where v.fecha_aplicacion between clinica.hoy() - 90 and clinica.hoy() - 1;")
w("")

# ---------------- FAQ ----------------
faq = [
    ("horario", "Horario de atención", "Atendemos de lunes a sábado de 8:00 a 18:00. Las citas duran 30 minutos. Domingos y festivos no hay consulta programada."),
    ("horario", "Ubicación", "Estamos en Cali, Cl 10 # 40-15, barrio San Fernando (dirección ficticia del ejercicio)."),
    ("horario", "Urgencias", "Si tu mascota tiene convulsiones, comió veneno o un tóxico, o sangra, llama de inmediato a la línea de urgencias 602 555 0123 (ficticia) y acude a la clínica."),
    ("precio", "Consulta general", "La consulta general cuesta $60.000."),
    ("precio", "Vacunas", "Vacuna múltiple canina: $55.000. Antirrábica: $35.000. Triple felina: $50.000."),
    ("precio", "Desparasitación", "La desparasitación cuesta desde $25.000 según el peso de la mascota."),
    ("precio", "Esterilización", "La esterilización cuesta desde $250.000 (perro o gato) e incluye valoración previa."),
    ("precio", "Formas de pago", "Recibimos efectivo, tarjeta débito y crédito, y transferencia."),
    ("cirugia", "Preparación para cirugía", "Antes de una cirugía programada: asiste a la valoración previa, sigue el ayuno exacto que te indique el veterinario, trae a tu mascota con collar y correa o en guacal, y llega 15 minutos antes. Cualquier duda sobre medicamentos se resuelve directamente con el veterinario."),
    ("cirugia", "Después de la cirugía", "Te entregaremos indicaciones escritas del veterinario. Si notas sangrado o algo fuera de lo normal, llama de inmediato a la línea de urgencias."),
    ("vacunas", "Plan de vacunación (ejercicio)", "Perro cachorro: 3 dosis de vacuna múltiple cada 21 días desde las 6 semanas y luego refuerzo anual; rabia anual. Gato: triple felina y rabia con refuerzo anual. Te avisamos por Telegram 7 días antes de cada dosis."),
    ("general", "Cómo vincular Telegram", "Escribe /start y luego tu documento y los últimos 4 dígitos del teléfono registrado en la clínica, así: 1010101010 8877"),
]
w("insert into clinica.faq (categoria, tema, respuesta) values")
w(",\n".join(f"  ({esc(c)}, {esc(t)}, {esc(r)})" for c, t, r in faq) + ";")
w("commit;")

print("\n".join(out))
