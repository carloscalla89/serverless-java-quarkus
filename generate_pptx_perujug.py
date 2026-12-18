"""Genera la presentación PeruJUG: 'Serverless Java sin dolor' (Quarkus + GraalVM + Cloud Run).

Uso:
    python generate_pptx_perujug.py

Salida:
    perujug-serverless-java.pptx  (importable a Google Slides)
"""
import io

import qrcode
from pptx import Presentation
from pptx.dml.color import RGBColor
from pptx.enum.shapes import MSO_SHAPE
from pptx.enum.text import MSO_ANCHOR, PP_ALIGN
from pptx.util import Inches, Pt

# ---------------------------------------------------------------------------
# Paleta PeruJUG (rojo claro) y tipografías
# ---------------------------------------------------------------------------
PRIMARY = RGBColor.from_string("D63B4A")       # rojo PeruJUG (más rojo y profundo)
PRIMARY_DARK = RGBColor.from_string("AE2839")  # rojo profundo para textos/acentos
PRIMARY_SOFT = RGBColor.from_string("DE5B69")  # decoración sobre rojo
PRIMARY_DEEP = RGBColor.from_string("C83243")  # decoración sobre rojo
TINT = RGBColor.from_string("FCEBED")          # fondo suave
TINT2 = RGBColor.from_string("F3C8CE")
RED_PERU = RGBColor.from_string("C8102E")      # acento rojo Perú
INK = RGBColor.from_string("2B2B2B")
MUTED = RGBColor.from_string("6B6B6B")
WHITE = RGBColor.from_string("FFFFFF")
SOFT_WHITE = RGBColor.from_string("FFE3E8")
CODE_BG = RGBColor.from_string("1F1F24")
CODE_FG = RGBColor.from_string("F2F2F5")
CODE_MUTED = RGBColor.from_string("9A9AA5")
CODE_ACCENT = RGBColor.from_string("FF9AAB")
CARD_GRAY = RGBColor.from_string("F5F5F7")

HEAD_FONT = "Montserrat"
BODY_FONT = "Inter"
CODE_FONT = "JetBrains Mono"

REPO_URL = "https://github.com/carloscalla89/serverless-java-quarkus"
SPEAKER = "Carlos Alberto Calla Cayllahua"

prs = Presentation()
prs.slide_width = Inches(13.333)
prs.slide_height = Inches(7.5)
BLANK = prs.slide_layouts[6]


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
def new_slide():
    return prs.slides.add_slide(BLANK)


def shape(slide, kind, x, y, w, h, fill=None, line=None, line_w=1.0, radius=None):
    s = slide.shapes.add_shape(kind, Inches(x), Inches(y), Inches(w), Inches(h))
    s.shadow.inherit = False
    if fill is None:
        s.fill.background()
    else:
        s.fill.solid()
        s.fill.fore_color.rgb = fill
    if line is None:
        s.line.fill.background()
    else:
        s.line.color.rgb = line
        s.line.width = Pt(line_w)
    if radius is not None and kind == MSO_SHAPE.ROUNDED_RECTANGLE:
        s.adjustments[0] = radius
    return s


def rect(slide, x, y, w, h, fill, line=None, line_w=1.0, radius=None):
    kind = MSO_SHAPE.ROUNDED_RECTANGLE if radius is not None else MSO_SHAPE.RECTANGLE
    return shape(slide, kind, x, y, w, h, fill=fill, line=line, line_w=line_w, radius=radius)


def oval(slide, x, y, d, fill):
    return shape(slide, MSO_SHAPE.OVAL, x, y, d, d, fill=fill)


def card(slide, x, y, w, h, fill=TINT, line=None, line_w=1.0, radius=0.07):
    return rect(slide, x, y, w, h, fill=fill, line=line, line_w=line_w, radius=radius)


def text(slide, x, y, w, h, paras, anchor=MSO_ANCHOR.TOP, align=PP_ALIGN.LEFT):
    tb = slide.shapes.add_textbox(Inches(x), Inches(y), Inches(w), Inches(h))
    tf = tb.text_frame
    tf.word_wrap = True
    tf.vertical_anchor = anchor
    tf.margin_left = tf.margin_right = tf.margin_top = tf.margin_bottom = 0
    for i, spec in enumerate(paras):
        p = tf.paragraphs[0] if i == 0 else tf.add_paragraph()
        p.alignment = spec.get("align", align)
        if "space_before" in spec:
            p.space_before = Pt(spec["space_before"])
        if "space_after" in spec:
            p.space_after = Pt(spec["space_after"])
        if "line" in spec:
            p.line_spacing = spec["line"]
        if spec.get("runs"):
            runs = spec["runs"]
        else:
            single = {k: v for k, v in spec.items() if k != "runs"}
            single.setdefault("t", "")
            runs = [single]
        for r in runs:
            run = p.add_run()
            run.text = r.get("t", "")
            f = run.font
            f.size = Pt(r.get("size", 14))
            f.bold = r.get("bold", False)
            f.italic = r.get("italic", False)
            f.name = r.get("font", BODY_FONT)
            f.color.rgb = r.get("color", INK)
            if r.get("spc"):
                run._r.get_or_add_rPr().set("spc", str(int(r["spc"])))
    return tb


def notes(slide, txt):
    slide.notes_slide.notes_text_frame.text = txt


def arrow(slide, x, y, w=0.45, h=0.32, color=PRIMARY):
    return shape(slide, MSO_SHAPE.RIGHT_ARROW, x, y, w, h, fill=color)


def code_block(slide, x, y, w, h, lines, size=11, pad_x=0.3, pad_y=0.22, align=PP_ALIGN.LEFT):
    rect(slide, x, y, w, h, fill=CODE_BG, radius=0.05)
    paras = []
    for ln in lines:
        if isinstance(ln, tuple):
            content, color = ln
        else:
            content, color = ln, CODE_FG
        paras.append({
            "t": content,
            "size": size,
            "font": CODE_FONT,
            "color": color,
            "line": 1.15,
            "align": align,
        })
    return text(slide, x + pad_x, y + pad_y, w - 2 * pad_x, h - 2 * pad_y, paras, anchor=MSO_ANCHOR.MIDDLE, align=align)


def footer(slide, dark=False):
    n = len(prs.slides)
    if dark:
        fg = WHITE
        pill_fill = WHITE
        pill_fg = PRIMARY_DARK
    else:
        fg = MUTED
        pill_fill = TINT
        pill_fg = PRIMARY_DARK
    text(slide, 0.75, 7.06, 7.5, 0.25, [{"t": "PeruJUG · Serverless Java sin dolor", "size": 9, "color": fg}])
    text(slide, 10.7, 7.06, 0.6, 0.25, [{"t": str(n), "size": 9, "color": fg, "align": PP_ALIGN.RIGHT}], align=PP_ALIGN.RIGHT)
    rect(slide, 11.48, 6.98, 1.1, 0.3, fill=pill_fill, radius=0.5)
    text(slide, 11.48, 7.03, 1.1, 0.22, [{"t": "PeruJUG", "size": 9.5, "bold": True, "font": HEAD_FONT, "color": pill_fg, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)


def content_slide(kicker, title):
    s = new_slide()
    rect(s, 0, 0, 0.22, 7.5, fill=PRIMARY)
    text(s, 0.75, 0.42, 10.5, 0.3, [{"t": kicker.upper(), "size": 11, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 110}])
    text(s, 0.75, 0.76, 11.9, 0.8, [{"t": title, "size": 29, "bold": True, "font": HEAD_FONT, "color": INK}])
    rect(s, 0.75, 1.63, 0.85, 0.07, fill=PRIMARY, radius=0.5)
    footer(s)
    return s


def full_red_slide():
    s = new_slide()
    rect(s, 0, 0, 13.333, 7.5, fill=PRIMARY)
    oval(s, 10.2, -1.9, 5.4, fill=PRIMARY_SOFT)
    oval(s, -1.6, 5.3, 3.6, fill=PRIMARY_DEEP)
    return s


def chip(slide, x, y, w, h, content, size=12.5, fill=WHITE, fg=PRIMARY_DARK, font=HEAD_FONT, bold=True, line=None):
    rect(slide, x, y, w, h, fill=fill, line=line, radius=0.5)
    text(slide, x, y, w, h, [{"t": content, "size": size, "bold": bold, "font": font, "color": fg, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)


# ===========================================================================
# 1. PORTADA
# ===========================================================================
s = full_red_slide()
rect(s, 0.9, 0.62, 1.75, 0.48, fill=WHITE, radius=0.5)
text(s, 0.9, 0.71, 1.75, 0.32, [{"t": "PeruJUG", "size": 16, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
text(s, 0.9, 1.72, 7.5, 0.35, [{"t": "MEETUP JAVA · PERÚ", "size": 12, "bold": True, "font": HEAD_FONT, "color": WHITE, "spc": 160}])
text(s, 0.9, 2.12, 8.3, 2.05, [
    {"t": "Serverless Java", "size": 50, "bold": True, "font": HEAD_FONT, "color": WHITE, "line": 0.95},
    {"t": "sin dolor", "size": 50, "bold": True, "font": HEAD_FONT, "color": WHITE, "line": 0.95},
])
text(s, 0.9, 4.25, 7.6, 0.95, [{"t": "Cómo maximizar el rendimiento con Quarkus y GraalVM", "size": 22, "color": WHITE, "line": 1.12}])
rect(s, 0.9, 5.42, 1.2, 0.06, fill=WHITE)
text(s, 0.9, 5.65, 7.5, 0.35, [{"t": SPEAKER, "size": 17, "bold": True, "font": HEAD_FONT, "color": WHITE}])
text(s, 0.9, 6.02, 7.5, 0.3, [{"t": "Java · Quarkus · GraalVM · Google Cloud Run", "size": 12.5, "color": SOFT_WHITE}])
# Tarjeta lateral: motivo 0 -> 1 -> 0
card(s, 9.5, 2.05, 2.95, 3.15, fill=WHITE, radius=0.09)
text(s, 9.65, 2.5, 2.65, 0.8, [{"t": "0 → 1 → 0", "size": 31, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
text(s, 9.65, 3.45, 2.65, 0.4, [{"t": "scale-to-zero", "size": 16, "bold": True, "font": HEAD_FONT, "color": INK, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
text(s, 9.75, 3.95, 2.45, 0.9, [{"t": "Cloud Run + Quarkus\n+ GraalVM native-image", "size": 11.5, "color": MUTED, "align": PP_ALIGN.CENTER, "line": 1.25}], align=PP_ALIGN.CENTER)
text(s, 0.9, 7.06, 7.5, 0.25, [{"t": "PeruJUG · Meetup Java", "size": 9, "color": SOFT_WHITE}])
notes(s, "PORTADA (1 min). Preséntate y engancha: 'Java tiene fama de pesado en serverless. Hoy vengo a mostrar que eso ya no es cierto.' Menciona que todo lo que se verá es un proyecto real desplegado en Cloud Run. Duración total: ~40-45 min.")

# ===========================================================================
# 2. EL PROBLEMA
# ===========================================================================
s = content_slide("El problema", "Java y serverless no se llevaban bien")
cards = [
    ("Segundos", "Arranque en frío", "La JVM clásica tarda en despertar y el usuario ya está esperando."),
    ("512 MB+", "Memoria inicial", "Una app Java arranca con hambre de memoria y CPU en cada instancia."),
    ("0 → 1", "El dilema serverless", "Instancias calientes: pagas. Scale-to-zero: esperas el arranque."),
]
x = 0.75
for i, (stat, label, desc) in enumerate(cards):
    highlight = i == 2
    card(s, x, 2.15, 3.70, 3.55, fill=PRIMARY if highlight else TINT)
    text(s, x + 0.35, 2.55, 3.05, 0.75, [{"t": stat, "size": 36, "bold": True, "font": HEAD_FONT, "color": WHITE if highlight else PRIMARY_DARK}])
    text(s, x + 0.35, 3.5, 3.05, 0.4, [{"t": label, "size": 17, "bold": True, "font": HEAD_FONT, "color": WHITE if highlight else INK}])
    text(s, x + 0.35, 4.02, 3.0, 1.35, [{"t": desc, "size": 13, "color": SOFT_WHITE if highlight else MUTED, "line": 1.25}])
    x += 4.065
text(s, 0.75, 6.05, 11.83, 0.4, [{"t": "Serverless premia arrancar rápido y consumir poco. La JVM clásica hace lo contrario.", "size": 15.5, "color": MUTED, "italic": True}])
notes(s, "EL PROBLEMA (2-3 min). No es que Java sea malo: es que la JVM se optimiza en caliente (JIT) y en serverless nadie paga el calentamiento. Con scale-to-zero cada pico paga el arranque. Pregunta al público: ¿quién ha sufrido un cold start en producción?")

# ===========================================================================
# 3. POR QUÉ IMPORTA
# ===========================================================================
s = content_slide("El costo oculto", "Escala a cero = cold start en cada pico")
# Fila JVM (barra larga)
text(s, 0.75, 2.55, 1.4, 0.4, [{"t": "JVM", "size": 20, "bold": True, "font": HEAD_FONT, "color": INK}])
rect(s, 2.3, 2.42, 8.0, 0.82, fill=PRIMARY, radius=0.5)
text(s, 2.6, 2.42, 7.4, 0.82, [{"t": "cold start: segundos", "size": 15, "bold": True, "color": WHITE}], anchor=MSO_ANCHOR.MIDDLE)
# Fila Native (barra corta)
text(s, 0.75, 3.7, 1.4, 0.4, [{"t": "Native", "size": 20, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK}])
rect(s, 2.3, 3.57, 1.05, 0.82, fill=RED_PERU, radius=0.5)
text(s, 3.55, 3.57, 5.0, 0.82, [{"t": "cold start: milisegundos", "size": 16, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK}], anchor=MSO_ANCHOR.MIDDLE)
text(s, 2.3, 4.72, 9.5, 0.35, [{"t": "Mismo hardware, misma app: solo cambia el empaquetado.", "size": 14.5, "color": MUTED}])
card(s, 0.75, 5.45, 11.83, 0.95, fill=TINT)
text(s, 1.15, 5.45, 11.1, 0.95, [{"runs": [
    {"t": "Con ", "size": 18, "color": INK},
    {"t": "--min-instances=0", "size": 17, "font": CODE_FONT, "bold": True, "color": PRIMARY_DARK},
    {"t": " esto pasa cada vez que el servicio despierta.", "size": 18, "color": INK},
]}], anchor=MSO_ANCHOR.MIDDLE)
notes(s, "POR QUÉ IMPORTA (2-3 min). Explica el trade-off de Cloud Run: con min-instances=0 no pagas reposo, pero el primer request de cada ráfaga crea una instancia y espera el arranque. La barra es cualitativa: JVM en segundos, native en milisegundos. Si tienes números reales de tu demo, dilo aquí o guárdalos para el slide de resultados.")

# ===========================================================================
# 4. AGENDA
# ===========================================================================
s = content_slide("Agenda", "Cuatro bloques, una idea")
blocks = [
    ("01", "El problema", "5 min"),
    ("02", "Quarkus + GraalVM", "8 min"),
    ("03", "Demo en Cloud Run", "17 min"),
    ("04", "Resultados y cierre", "10 min"),
]
x = 0.75
for i, (num, title_b, mins) in enumerate(blocks):
    highlight = i == 2
    card(s, x, 2.2, 2.733, 3.35, fill=PRIMARY if highlight else TINT)
    text(s, x + 0.32, 2.5, 2.1, 0.6, [{"t": num, "size": 30, "bold": True, "font": HEAD_FONT, "color": WHITE if highlight else PRIMARY}])
    text(s, x + 0.32, 3.35, 2.1, 1.1, [{"t": title_b, "size": 19, "bold": True, "font": HEAD_FONT, "color": WHITE if highlight else INK, "line": 1.1}])
    text(s, x + 0.32, 4.85, 2.1, 0.3, [{"t": mins, "size": 13, "bold": True, "color": SOFT_WHITE if highlight else MUTED}])
    x += 3.033
text(s, 0.75, 6.05, 11.83, 0.4, [{"t": "Poco texto, mucho demo: la historia la cuentan los números y la consola.", "size": 15, "color": MUTED, "italic": True}])
notes(s, "AGENDA (30 s). Marca el ritmo: 5 min de contexto, 8 min de herramientas, 17 min de demo en vivo en Cloud Run y 10 min de resultados, gotchas y preguntas.")

# ===========================================================================
# 5. QUARKUS
# ===========================================================================
s = content_slide("La herramienta · 1/2", "Quarkus: Java pensado para la nube")
items = [
    ("01", "Build-time boot", "El framework hace su magia al compilar: al arrancar solo ejecuta lo necesario."),
    ("02", "Footprint mínimo", "Menos memoria y CPU por instancia, ideal para contenedores y scale-to-zero."),
    ("03", "Dev mode", "Recarga en caliente para iterar rápido sin builds eternos."),
]
x = 0.75
for num, head, desc in items:
    card(s, x, 2.15, 3.70, 2.95, fill=TINT)
    text(s, x + 0.35, 2.45, 1.5, 0.3, [{"t": num, "size": 13, "bold": True, "font": HEAD_FONT, "color": PRIMARY}])
    text(s, x + 0.35, 2.82, 3.05, 0.4, [{"t": head, "size": 19, "bold": True, "font": HEAD_FONT, "color": INK}])
    text(s, x + 0.35, 3.38, 3.05, 1.5, [{"t": desc, "size": 13, "color": MUTED, "line": 1.25}])
    x += 4.065
card(s, 0.75, 5.45, 11.83, 0.85, fill=PRIMARY)
text(s, 1.0, 5.45, 11.33, 0.85, [{"t": "«Supersónico. Subatómico.» — el lema de Quarkus", "size": 17, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
notes(s, "QUARKUS (4 min). Idea clave: Quarkus mueve trabajo del arranque al build time. Eso reduce memoria y tiempo de inicio. Si el público conoce Spring Boot, contrasta: aquí el modelo es build-time, sin escaneos ni proxies dinámicos al arrancar. Menciona que el proyecto usa Quarkus 3.40 y Java 21.")

# ===========================================================================
# 6. GRAALVM
# ===========================================================================
s = content_slide("La herramienta · 2/2", "GraalVM: compilar antes de tiempo")
flow = [
    ("Código + Quarkus", "bytecode + metadata", TINT, None, INK, MUTED),
    ("native-image", "análisis estático · AOT", WHITE, PRIMARY, PRIMARY_DARK, MUTED),
    ("Binario nativo", "Linux · sin JVM", PRIMARY_DARK, None, WHITE, SOFT_WHITE),
]
x = 0.75
for i, (head, sub, fill, line, fg, sub_fg) in enumerate(flow):
    card(s, x, 2.35, 3.45, 1.55, fill=fill, line=line, line_w=1.5)
    text(s, x + 0.2, 2.35, 3.05, 1.55, [
        {"t": head, "size": 18, "bold": True, "font": HEAD_FONT, "color": fg, "align": PP_ALIGN.CENTER},
        {"t": sub, "size": 12, "color": sub_fg, "align": PP_ALIGN.CENTER, "space_before": 4},
    ], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    if i < 2:
        arrow(s, x + 3.63, 2.97, w=0.47, h=0.32)
    x += 4.19
pills = [("Sin JVM", 1.8), ("Sin JIT", 1.8), ("Arranque en ms", 2.9), ("Menos memoria", 2.6)]
total = sum(w for _, w in pills) + 0.25 * (len(pills) - 1)
x = (13.333 - total) / 2
for label, w in pills:
    chip(s, x, 4.35, w, 0.55, label, size=14, fill=TINT)
    x += w + 0.25
text(s, 0.75, 5.35, 11.83, 0.8, [{"t": "El binario ya trae lo necesario: no hay JIT que calentar ni JVM que despertar.", "size": 17, "color": INK, "align": PP_ALIGN.CENTER, "line": 1.2}], align=PP_ALIGN.CENTER)
notes(s, "GRAALVM (4 min). native-image hace análisis estático (puntos de entrada, reflexión, recursos) y genera un ejecutable con el sustrato incluido. Ventajas: arranque en ms, menos memoria. Costo: build más lento y pico de throughput menor al no tener JIT. Con Quarkus casi todo se configura solo en build time.")

# ===========================================================================
# 7. JVM VS NATIVE
# ===========================================================================
s = content_slide("Comparativa", "Mismo código, dos empaquetados")
col_x = [0.75, 6.83]
col_w = 5.75
# Cabeceras
rect(s, col_x[0], 2.1, col_w, 0.72, fill=INK, radius=0.25)
text(s, col_x[0], 2.1, col_w, 0.72, [{"t": "JVM", "size": 20, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
rect(s, col_x[1], 2.1, col_w, 0.72, fill=PRIMARY, radius=0.25)
text(s, col_x[1], 2.1, col_w, 0.72, [{"t": "Native", "size": 20, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
rows = [
    ("Arranque", "Segundos", "Milisegundos"),
    ("Memoria", "Alta", "Baja"),
    ("Tiempo de build", "Rápido", "Minutos"),
    ("Throughput pico", "Mayor (JIT)", "Menor (sin JIT)"),
]
card(s, col_x[0], 2.98, col_w, 3.35, fill=CARD_GRAY)
card(s, col_x[1], 2.98, col_w, 3.35, fill=TINT)
for i, (label, val_jvm, val_native) in enumerate(rows):
    ry = 3.13 + i * 0.8
    for cx, val, emph in ((col_x[0], val_jvm, False), (col_x[1], val_native, i == 0)):
        text(s, cx + 0.35, ry, col_w - 0.7, 0.22, [{"t": label.upper(), "size": 9.5, "bold": True, "font": HEAD_FONT, "color": MUTED, "spc": 80}])
        text(s, cx + 0.35, ry + 0.22, col_w - 0.7, 0.38, [{"t": val, "size": 17, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK if emph else INK}])
text(s, 0.75, 6.52, 11.83, 0.35, [{"t": "Elige native para cold start; JVM para picos sostenidos.", "size": 14, "color": MUTED, "italic": True, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
notes(s, "COMPARATIVA (2 min). No hay bala de plata: native gana en arranque y memoria (lo que importa con scale-to-zero); JVM puede ganar en throughput sostenido porque el JIT optimiza en caliente. En el proyecto desplegamos AMBAS variantes para comparar en vivo.")

# ===========================================================================
# 8. LA RECETA
# ===========================================================================
s = content_slide("Manos a la obra", "La receta: nativo en dos etapas")
code_block(s, 0.75, 2.05, 7.9, 3.5, [
    ("# Etapa 1 · builder con Mandrel 25", CODE_MUTED),
    ("FROM quay.io/quarkus/ubi9-quarkus-mandrel-builder-image:jdk-25 AS build", CODE_FG),
    ("RUN ./mvnw -B package -Pnative -DskipTests \\", CODE_FG),
    ("      -Dquarkus.native.container-build=false", CODE_FG),
    "",
    ("# Etapa 2 · runtime mínimo (UBI9 micro-image)", CODE_MUTED),
    ("FROM quay.io/quarkus/ubi9-quarkus-micro-image:2.0", CODE_FG),
    ("COPY --from=build /code/target/*-runner /work/application", CODE_FG),
    ("CMD [\"./application\", \"-Dquarkus.http.host=0.0.0.0\"]", CODE_FG),
], size=10.5, pad_x=0.28, pad_y=0.2)
card(s, 0.75, 5.78, 7.9, 0.57, fill=TINT)
text(s, 0.75, 5.78, 7.9, 0.57, [{"t": "Una imagen final diminuta: solo el binario y su runtime.", "size": 12.5, "color": INK, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
steps = [
    ("1 · Builder", "Mandrel 25 compila con native-image; sin instalar toolchain C a mano."),
    ("2 · Runtime", "Micro-image UBI9: solo el binario. Imagen final mínima."),
    ("3 · Resultado", "Arranque en ms, menor huella de memoria y menos superficie de ataque."),
]
y = 2.0
for head, desc in steps:
    card(s, 8.95, y, 3.63, 1.32, fill=TINT)
    text(s, 9.2, y + 0.16, 3.15, 0.3, [{"t": head, "size": 15, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK}])
    text(s, 9.2, y + 0.5, 3.15, 0.75, [{"t": desc, "size": 11.5, "color": MUTED, "line": 1.18}])
    y += 1.515
notes(s, "LA RECETA (2 min). Muestra el Dockerfile.native real del repo (ruta: microservices/system-fraud-detector-service/docker/Dockerfile.native). Dos etapas: builder con imagen oficial de Quarkus + Mandrel 25 y runtime con la micro-image UBI9. Nota: el tag jdk-25 es obligatorio para Quarkus 3.40.x.")

# ===========================================================================
# 9. SEPARADOR DEMO
# ===========================================================================
s = full_red_slide()
text(s, 0.9, 2.25, 8.0, 1.3, [{"t": "DEMO", "size": 74, "bold": True, "font": HEAD_FONT, "color": WHITE, "spc": 60}])
text(s, 0.9, 3.65, 8.0, 0.5, [{"t": "Detector de fraude · Cloud Run", "size": 24, "color": WHITE}])
rect(s, 0.9, 4.45, 2.5, 0.5, fill=WHITE, radius=0.5)
text(s, 0.9, 4.52, 2.5, 0.36, [{"t": "EN VIVO · 15 MIN", "size": 11.5, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER, "spc": 60}], align=PP_ALIGN.CENTER)
footer(s, dark=True)
notes(s, "SEPARADOR DEMO. Cambia a la terminal / navegador. Ten listos: GitHub Actions abierto, consola de Cloud Run (servicio -native), y una terminal en la raíz del repo con gcloud autenticado. Plan B: capturas en la carpeta docs/ o ejecutar el workflow ya corrido.")

# ===========================================================================
# 10. DEMO · CASO DE USO
# ===========================================================================
s = content_slide("Demo · Caso de uso", "Detector de fraude en una llamada HTTP")
boxes = [
    ("Cliente", "curl · Postman", TINT, None, INK, MUTED),
    ("POST /transactions/evaluate", "TransactionEventDto", TINT, None, PRIMARY_DARK, MUTED),
    ("Reglas de fraude", "monto · país · velocidad", TINT, None, INK, MUTED),
    ("Alerta en Neon", "tabla fraud_alert", PRIMARY, None, WHITE, SOFT_WHITE),
]
x = 0.75
for i, (head, sub, fill, line, fg, sub_fg) in enumerate(boxes):
    card(s, x, 2.25, 2.6, 1.75, fill=fill, line=line)
    mono = i == 1
    text(s, x + 0.18, 2.25, 2.24, 1.75, [
        {"t": head, "size": 11.5 if mono else 17, "bold": True, "font": CODE_FONT if mono else HEAD_FONT, "color": fg, "align": PP_ALIGN.CENTER, "line": 1.1},
        {"t": sub, "size": 11.5, "color": sub_fg, "align": PP_ALIGN.CENTER, "space_before": 5},
    ], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    if i < 3:
        arrow(s, x + 2.63, 2.97, w=0.42, h=0.3)
    x += 3.075
chips = [("201 → alerta creada", 2.35), ("200 → sin fraude", 2.1), ("Reintento idempotente", 2.75)]
total = sum(w for _, w in chips) + 0.3 * (len(chips) - 1)
x = (13.333 - total) / 2
for label, w in chips:
    chip(s, x, 4.45, w, 0.5, label, size=12.5, fill=TINT, font=BODY_FONT, bold=True)
    x += w + 0.3
card(s, 0.75, 5.45, 11.83, 0.9, fill=CARD_GRAY)
text(s, 0.75, 5.45, 11.83, 0.9, [{"t": "Quarkus 3.40 · Java 21 · Clean Architecture + Panache · Neon PostgreSQL", "size": 14.5, "bold": True, "font": HEAD_FONT, "color": INK, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
notes(s, "DEMO · CASO DE USO (2 min). Explica el flujo: un POST con una transacción dispara reglas (monto alto, transferencia internacional, sucesión rápida) y si hay fraude persiste una alerta en Neon. 201 con alertas nuevas, 200 si no hay fraude o el evento ya se procesó (idempotencia por event_id + rule_code).")

# ===========================================================================
# 11. DEMO · PIPELINE CI/CD
# ===========================================================================
s = content_slide("Demo · CI/CD", "De git push a producción")
flow = [
    ("git push", "o workflow_dispatch", INK, CODE_FONT, 15, WHITE, RGBColor.from_string("CFCFD4")),
    ("GitHub Actions", "Flyway · jvm · native", TINT, HEAD_FONT, 16, INK, MUTED),
    ("Artifact Registry", "imágenes jvm / native", TINT, HEAD_FONT, 14.5, INK, MUTED),
    ("Cloud Run", "2 servicios", PRIMARY, HEAD_FONT, 16, WHITE, SOFT_WHITE),
]
x = 0.75
for i, (head, sub, fill, font, sz, fg, sub_fg) in enumerate(flow):
    card(s, x, 2.2, 2.6, 1.55, fill=fill)
    text(s, x + 0.18, 2.2, 2.24, 1.55, [
        {"t": head, "size": sz, "bold": True, "font": font, "color": fg, "align": PP_ALIGN.CENTER},
        {"t": sub, "size": 11.5, "color": sub_fg, "align": PP_ALIGN.CENTER, "space_before": 4},
    ], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    if i < 3:
        arrow(s, x + 2.63, 2.82, w=0.42, h=0.3)
    x += 3.075
text(s, 0.75, 4.18, 11.83, 0.3, [{"t": "FLAGS DEL DEPLOY", "size": 11, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 110}])
flags = [("--min-instances=0", 1.98), ("--cpu-boost", 1.4), ("--execution-environment=gen2", 3.05), ("--startup-probe /q/health/live", 3.25)]
total = sum(w for _, w in flags) + 0.22 * (len(flags) - 1)
x = (13.333 - total) / 2
for label, w in flags:
    rect(s, x, 4.55, w, 0.52, fill=CODE_BG, radius=0.25)
    text(s, x, 4.55, w, 0.52, [{"t": label, "size": 10.5, "font": CODE_FONT, "color": CODE_ACCENT, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    x += w + 0.22
card(s, 0.75, 5.5, 11.83, 0.9, fill=TINT)
text(s, 0.75, 5.5, 11.83, 0.9, [{"t": "Flyway aplica el esquema antes del deploy: la app no migra al arrancar.", "size": 15.5, "color": INK, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
notes(s, "DEMO · CI/CD (3 min). Un push a main (o workflow_dispatch) dispara el workflow Cloud Run CI/CD: primero Flyway, luego matrix jvm|native que construye con Dockerfile.jvm/Dockerfile.native, publica en Artifact Registry y despliega con gcloud run deploy. Ambas variantes son jobs independientes. Muestra el archivo .github/workflows/cloud-run.yml si preguntan.")

# ===========================================================================
# 12. DEMO · EN VIVO
# ===========================================================================
s = content_slide("Demo · En vivo", "Tres comandos y a la consola")
steps_live = [
    ("1", ["gh workflow run \"Cloud Run CI/CD\""], "Dispara build + deploy de ambas variantes."),
    ("2", [
        "URL=$(gcloud run services describe \\",
        "  system-fraud-detector-service-native \\",
        "  --region=us-central1 --format='value(status.url)')",
    ], "Obtén la URL real del servicio desplegado."),
    ("3", [
        "curl -X POST \"$URL/api/v1/system/fraud-detector-service/transactions/evaluate\" \\",
        "  -H \"Content-Type: application/json\" \\",
        "  --data @postman/bodies/event-high-amount.json",
    ], "Evalúa una transacción de alto monto."),
]
y = 2.05
for num, lines, desc in steps_live:
    oval(s, 0.75, y + 0.32, 0.5, fill=PRIMARY)
    text(s, 0.75, y + 0.32, 0.5, 0.5, [{"t": num, "size": 15, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    code_block(s, 1.5, y, 8.05, 1.15, lines, size=10.2, pad_x=0.25, pad_y=0.12)
    text(s, 9.8, y, 2.78, 1.15, [{"t": desc, "size": 12.5, "color": MUTED, "line": 1.2}], anchor=MSO_ANCHOR.MIDDLE)
    y += 1.4
text(s, 0.75, 6.35, 11.83, 0.35, [{"t": "Lo importante: ver la instancia nacer, responder y volver a cero.", "size": 14.5, "color": MUTED, "italic": True}])
notes(s, "DEMO · EN VIVO (10-12 min). Ejecuta los comandos desde microservices/system-fraud-detector-service (por eso la ruta relativa @postman/bodies/...). Mientras corre el pipeline, abre la consola de Cloud Run y muestra métricas: instancias 0 -> 1 -> 0, tiempo de arranque, logs. Luego repite el curl contra la variante -jvm para comparar. Si la red falla: usa las capturas de respaldo o el run ya ejecutado.")

# ===========================================================================
# 13. ARQUITECTURA
# ===========================================================================
s = content_slide("Arquitectura", "Dos empaquetados, una sola base")
# Cliente
card(s, 0.75, 2.95, 2.1, 1.45, fill=TINT)
text(s, 0.75, 2.95, 2.1, 1.45, [
    {"t": "Cliente", "size": 17, "bold": True, "font": HEAD_FONT, "color": INK, "align": PP_ALIGN.CENTER},
    {"t": "HTTP · JSON", "size": 11.5, "color": MUTED, "align": PP_ALIGN.CENTER, "space_before": 3},
], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
arrow(s, 3.0, 3.52, w=0.42, h=0.3)
# Contenedor Cloud Run
card(s, 3.55, 1.95, 4.55, 3.45, fill=CARD_GRAY, line=TINT2, line_w=1.0)
text(s, 3.8, 2.08, 3.0, 0.25, [{"t": "GOOGLE CLOUD RUN", "size": 10, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 100}])
card(s, 3.8, 2.48, 4.05, 1.12, fill=WHITE, line=PRIMARY, line_w=1.25)
text(s, 3.8, 2.48, 4.05, 1.12, [
    {"t": "system-fraud-detector-service-jvm", "size": 10, "bold": True, "font": CODE_FONT, "color": INK, "align": PP_ALIGN.CENTER},
    {"t": "fast-jar + JIT", "size": 11, "color": MUTED, "align": PP_ALIGN.CENTER, "space_before": 3},
], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
card(s, 3.8, 3.85, 4.05, 1.12, fill=PRIMARY)
text(s, 3.8, 3.85, 4.05, 1.12, [
    {"t": "system-fraud-detector-service-native", "size": 10, "bold": True, "font": CODE_FONT, "color": WHITE, "align": PP_ALIGN.CENTER},
    {"t": "binario GraalVM", "size": 11, "color": SOFT_WHITE, "align": PP_ALIGN.CENTER, "space_before": 3},
], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
arrow(s, 8.2, 3.52, w=0.42, h=0.3)
# Neon
card(s, 8.72, 2.95, 2.35, 1.45, fill=INK)
text(s, 8.72, 2.95, 2.35, 1.45, [
    {"t": "Neon", "size": 18, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER},
    {"t": "PostgreSQL serverless", "size": 11, "color": RGBColor.from_string("D0D0D5"), "align": PP_ALIGN.CENTER, "space_before": 3},
], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
# Flyway
card(s, 11.2, 2.95, 1.38, 1.45, fill=TINT, line=PRIMARY, line_w=1.0)
text(s, 11.2, 2.95, 1.38, 1.45, [
    {"t": "Flyway", "size": 14, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER},
    {"t": "antes del deploy", "size": 9.5, "color": MUTED, "align": PP_ALIGN.CENTER, "space_before": 2},
], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
# Strip inferior
card(s, 0.75, 5.65, 11.83, 0.85, fill=TINT)
text(s, 0.95, 5.65, 11.43, 0.85, [{"runs": [
    {"t": "CI/CD:  ", "size": 13, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK},
    {"t": "git push → GitHub Actions → Artifact Registry → Cloud Run (jvm + native)", "size": 13, "color": INK},
]}], anchor=MSO_ANCHOR.MIDDLE)
notes(s, "ARQUITECTURA (3 min). Dos Cloud Run services que coexisten y comparten la misma base Neon. GitHub Actions construye ambas imágenes y las publica en Artifact Registry; Flyway aplica el esquema antes del deploy. El cliente solo conoce la URL *.run.app. Recuerda: la app no migra al arrancar (schema-management.strategy=none) para no cargar el cold start.")

# ===========================================================================
# 14. RESULTADOS
# ===========================================================================
s = content_slide("Resultados", "Lo que importa en serverless")
kpis = [
    ("Cold start", "ms", "Native: milisegundos.\nJVM: segundos.", TINT, PRIMARY_DARK, INK, MUTED),
    ("Memoria", "512 Mi", "por instancia, configurada\nen el pipeline.", TINT, PRIMARY_DARK, INK, MUTED),
    ("Costo en reposo", "$0", "min-instances=0\n+ free tier de Cloud Run.", PRIMARY, WHITE, WHITE, SOFT_WHITE),
]
x = 0.75
for label, big, desc, fill, big_fg, label_fg, desc_fg in kpis:
    card(s, x, 2.2, 3.70, 3.55, fill=fill)
    text(s, x + 0.35, 2.55, 3.05, 0.3, [{"t": label.upper(), "size": 11, "bold": True, "font": HEAD_FONT, "color": label_fg, "spc": 90}])
    text(s, x + 0.35, 3.0, 3.05, 1.0, [{"t": big, "size": 54, "bold": True, "font": HEAD_FONT, "color": big_fg}])
    text(s, x + 0.35, 4.35, 3.05, 1.0, [{"t": desc, "size": 13, "color": desc_fg, "line": 1.25}])
    x += 4.065
text(s, 0.75, 6.05, 11.83, 0.4, [{"t": "Dos servicios conviven en Cloud Run: -jvm y -native comparten la misma base.", "size": 14.5, "color": MUTED, "italic": True}])
notes(s, "RESULTADOS (3 min). Datos reales del repo: memoria configurada 512Mi por instancia (matrix del workflow) y costo ~$0 con free tier (180k vCPU-s y 2M requests/mes) gracias a min-instances=0. El cold start es cualitativo en el slide; si en el ensayo mides los valores reales en la consola de Cloud Run, anótalos y actualiza esta diapositiva.")

# ===========================================================================
# 15. CUÁNDO USAR NATIVE IMAGE
# ===========================================================================
s = content_slide("Decisión", "¿Cuándo conviene native image?")
tradeoffs = [
    ("Build más lento y pesado", "Minutos y más RAM en CI: Mandrel compila todo el grafo en AOT."),
    ("Menor pico de throughput", "Sin JIT: las cargas sostenidas y de larga duración rinden más en JVM."),
    ("Menos flexibilidad", "Reflexión y proxies se cierran en build time; depurar es más artesanal."),
]
usecases = [
    ("Scale-to-zero real", "APIs serverless con tráfico intermitente donde cada cold start se nota."),
    ("Instancias pequeñas", "Límites ajustados de memoria y CPU, o muchos servicios réplica."),
    ("CLIs y jobs cortos", "Procesos que arrancan, hacen una tarea y terminan: el arranque manda."),
]
card(s, 0.75, 2.05, 5.8, 3.65, fill=CARD_GRAY)
card(s, 6.78, 2.05, 5.8, 3.65, fill=PRIMARY)
# Cabeceras
text(s, 1.05, 2.28, 5.2, 0.3, [{"t": "TRADE-OFFS A CONSIDERAR", "size": 11.5, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 90}])
text(s, 7.08, 2.28, 5.2, 0.3, [{"t": "CASOS DE USO IDEALES", "size": 11.5, "bold": True, "font": HEAD_FONT, "color": WHITE, "spc": 90}])
for i, (head, desc) in enumerate(tradeoffs):
    y = 2.72 + i * 0.98
    rect(s, 1.05, y + 0.07, 0.35, 0.35, fill=PRIMARY, radius=0.25)
    text(s, 1.05, y + 0.07, 0.35, 0.35, [{"t": str(i + 1), "size": 12, "bold": True, "font": HEAD_FONT, "color": WHITE, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    text(s, 1.55, y, 4.7, 0.3, [{"t": head, "size": 15.5, "bold": True, "font": HEAD_FONT, "color": INK}])
    text(s, 1.55, y + 0.31, 4.7, 0.55, [{"t": desc, "size": 11.5, "color": MUTED, "line": 1.18}])
for i, (head, desc) in enumerate(usecases):
    y = 2.72 + i * 0.98
    rect(s, 7.08, y + 0.07, 0.35, 0.35, fill=WHITE, radius=0.25)
    text(s, 7.08, y + 0.07, 0.35, 0.35, [{"t": str(i + 1), "size": 12, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
    text(s, 7.58, y, 4.7, 0.3, [{"t": head, "size": 15.5, "bold": True, "font": HEAD_FONT, "color": WHITE}])
    text(s, 7.58, y + 0.31, 4.7, 0.55, [{"t": desc, "size": 11.5, "color": SOFT_WHITE, "line": 1.18}])
card(s, 0.75, 5.95, 11.83, 0.72, fill=TINT)
text(s, 0.95, 5.95, 11.43, 0.72, [{"runs": [
    {"t": "Regla práctica:  ", "size": 14.5, "bold": True, "font": HEAD_FONT, "color": PRIMARY_DARK},
    {"t": "si dominan el cold start y la huella, native; si domina el throughput sostenido, JVM.", "size": 14.5, "color": INK},
]}], anchor=MSO_ANCHOR.MIDDLE)
notes(s, "DECISIÓN (3 min). No es 'native siempre': es una decisión de trade-offs. Native gana cuando el cold start y la huella de memoria dominan (APIs con scale-to-zero, instancias pequeñas, CLIs y jobs cortos). JVM gana en cargas sostenidas de alto throughput porque el JIT optimiza en caliente, y el build es mucho más rápido. En este proyecto desplegamos ambas variantes justamente para comparar. Cierra con la regla práctica y pasa al cierre.")

# ===========================================================================
# 16. CIERRE
# ===========================================================================
s = full_red_slide()
text(s, 0.9, 1.75, 7.8, 1.9, [{"t": "Serverless Java\nya no duele.", "size": 44, "bold": True, "font": HEAD_FONT, "color": WHITE, "line": 1.0}])
text(s, 0.9, 3.75, 7.8, 0.4, [{"t": "Quarkus + GraalVM + Cloud Run", "size": 20, "color": WHITE}])
card(s, 0.9, 4.45, 6.6, 0.78, fill=WHITE, radius=0.2)
text(s, 0.9, 4.45, 6.6, 0.78, [{"t": "github.com/carloscalla89/serverless-java-quarkus", "size": 15.5, "bold": True, "font": CODE_FONT, "color": PRIMARY_DARK, "align": PP_ALIGN.CENTER}], anchor=MSO_ANCHOR.MIDDLE, align=PP_ALIGN.CENTER)
text(s, 0.9, 5.55, 7.0, 0.35, [{"t": SPEAKER, "size": 15, "bold": True, "font": HEAD_FONT, "color": WHITE}])
text(s, 0.9, 6.0, 7.0, 0.4, [{"t": "¡Gracias, PeruJUG!", "size": 22, "bold": True, "font": HEAD_FONT, "color": WHITE}])
# Tarjeta QR
card(s, 9.55, 1.95, 2.85, 3.65, fill=WHITE, radius=0.08)
qr = qrcode.QRCode(border=1, box_size=10, error_correction=qrcode.constants.ERROR_CORRECT_M)
qr.add_data(REPO_URL)
qr.make(fit=True)
img = qr.make_image(fill_color="#2B2B2B", back_color="#FFFFFF").convert("RGB")
buf = io.BytesIO()
img.save(buf, format="PNG")
buf.seek(0)
s.shapes.add_picture(buf, Inches(9.87), Inches(2.2), Inches(2.2), Inches(2.2))
text(s, 9.7, 4.55, 2.55, 0.3, [{"t": "Escanea el repo", "size": 12.5, "bold": True, "font": HEAD_FONT, "color": INK, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
text(s, 9.7, 4.9, 2.55, 0.3, [{"t": "código + guía CLOUDRUN.md", "size": 10, "color": MUTED, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
text(s, 0.9, 7.06, 7.5, 0.25, [{"t": "PeruJUG · Meetup Java", "size": 9, "color": SOFT_WHITE}])
notes(s, "CIERRE (1 min). Frase final: serverless Java ya no duele si eliges bien el empaquetado y dejas que el CI haga el trabajo pesado. Invita a escanear el QR / entrar al repo: CLOUDRUN.md tiene el paso a paso. Abre preguntas.")

# ===========================================================================
# 17. BACKUP · EL DEPLOY REAL
# ===========================================================================
s = content_slide("Backup", "El deploy real")
code_block(s, 0.75, 2.2, 11.83, 3.55, [
    ("gcloud run deploy system-fraud-detector-service-native \\", CODE_FG),
    ("  --platform=managed --region=us-central1 --port=8080 \\", CODE_FG),
    ("  --cpu=1 --memory=512Mi \\", CODE_FG),
    ("  --min-instances=0 --max-instances=5 \\", CODE_FG),
    ("  --cpu-boost --execution-environment=gen2 \\", CODE_FG),
    ("  --allow-unauthenticated \\", CODE_FG),
    ("  --set-env-vars=\"^~~^DB_URL=${DB_URL}~~DB_USER=${DB_USER}~~DB_PASSWORD=${DB_PASSWORD}\" \\", CODE_FG),
    ("  --startup-probe=\"httpGet.path=/api/v1/system/fraud-detector-service/q/health/live,httpGet.port=8080,...\" \\", CODE_ACCENT),
    ("  --liveness-probe=\"httpGet.path=/api/v1/system/fraud-detector-service/q/health/live,httpGet.port=8080,...\"", CODE_ACCENT),
], size=11.2, pad_x=0.35, pad_y=0.25)
text(s, 0.75, 6.05, 11.83, 0.3, [{"t": "Comando completo en .github/workflows/cloud-run.yml · job build-and-deploy (matrix jvm | native)", "size": 11.5, "color": MUTED, "align": PP_ALIGN.CENTER}], align=PP_ALIGN.CENTER)
notes(s, "BACKUP. Úsalo si preguntan por los flags exactos del deploy o si quieres mostrar el workflow real. El comando completo, con probes y timeout, está en .github/workflows/cloud-run.yml.")

# ===========================================================================
# 18. BACKUP · ARCHIVOS Y COMANDOS
# ===========================================================================
s = content_slide("Backup", "Archivos y comandos")
files = [
    ("CLOUDRUN.md", "guía paso a paso de Cloud Run"),
    (".github/workflows/cloud-run.yml", "CI/CD jvm + native"),
    ("docker/Dockerfile.native", "Mandrel 25 + micro-image UBI9"),
    ("application.properties", "PORT y pool perezoso"),
    ("flyway/sql/", "esquema versionado"),
]
text(s, 0.75, 2.0, 5.5, 0.3, [{"t": "ARCHIVOS CLAVE (RAÍZ DEL REPO)", "size": 11, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 90}])
y = 2.45
for path, desc in files:
    card(s, 0.75, y, 5.5, 0.68, fill=TINT, radius=0.12)
    text(s, 0.98, y, 5.1, 0.68, [{"runs": [
        {"t": path + "  ", "size": 11, "bold": True, "font": CODE_FONT, "color": PRIMARY_DARK},
        {"t": desc, "size": 10.5, "color": MUTED},
    ]}], anchor=MSO_ANCHOR.MIDDLE)
    y += 0.8
text(s, 6.7, 2.0, 5.88, 0.3, [{"t": "COMANDOS ÚTILES", "size": 11, "bold": True, "font": HEAD_FONT, "color": PRIMARY, "spc": 90}])
code_block(s, 6.7, 2.45, 5.88, 2.95, [
    ("# URL del servicio", CODE_MUTED),
    ("gcloud run services describe \\", CODE_FG),
    ("  system-fraud-detector-service-native \\", CODE_FG),
    ("  --region=us-central1 \\", CODE_FG),
    ("  --format='value(status.url)'", CODE_FG),
    "",
    ("# Logs", CODE_MUTED),
    ("gcloud run services logs read \\", CODE_FG),
    ("  system-fraud-detector-service-native \\", CODE_FG),
    ("  --region=us-central1 --limit=100", CODE_FG),
], size=10.3, pad_x=0.3, pad_y=0.25)
text(s, 6.7, 5.6, 5.88, 0.5, [{"t": "Postman: colección serverless-java-quarkus (carpeta postman/) apuntando baseUrl a la URL de Cloud Run.", "size": 11.5, "color": MUTED, "line": 1.2}])
notes(s, "BACKUP. Mapa rápido del repo y comandos de operación para preguntas de Q&A.")

# ---------------------------------------------------------------------------
# Metadatos y guardado
# ---------------------------------------------------------------------------
prs.core_properties.title = "Serverless Java sin dolor: Quarkus y GraalVM"
prs.core_properties.author = SPEAKER
prs.core_properties.subject = "PeruJUG · Meetup Java · Demo en Google Cloud Run"
prs.core_properties.keywords = "Quarkus, GraalVM, Cloud Run, Serverless, PeruJUG"

OUTPUT = "perujug-serverless-java.pptx"
prs.save(OUTPUT)
print(f"OK -> {OUTPUT} ({len(prs.slides)} slides)")
