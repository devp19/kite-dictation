"""Models the laptop on the website and renders its pictures. Run it with tools/mac/run.sh.

Lengths are in centimetres: x to the right, y away from you, z up. The front edge of the base is at y = 0.
"""
import json, math, os, subprocess, sys
import bpy, bmesh
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Matrix, Vector

args = sys.argv[sys.argv.index("--") + 1:]
OUT, WORK, FONTS, WHAT = args[0], args[1], args[2], args[3].split(",")
DRAFT = "draft" in args
os.makedirs(WORK, exist_ok=True)

WIDE, DEEP = 31.26, 21.6                       # the base; the lid reaches a little further back
DECK, FOOT = 1.13, 0.10                        # height of the base, and of the feet under it
ROUND = 1.05
LID, LID_DEEP = 0.40, 21.95
HINGE = Vector((0, DEEP, DECK + 0.07))
SCREEN = (30.24, 19.64)
TOP_BEZEL = 0.50
NOTCH = (3.70, 0.64)
PITCH = 1.90                                   # from one key to the next
GAP = 0.25
WELL = (14.5 * PITCH + 0.16, 6 * PITCH + 0.16)
WELL_Y = DEEP - 1.35 - WELL[1] / 2
WELL_DEEP = 0.20
PAD = (13.0, 7.95)
PAD_Y = 0.42 + PAD[1] / 2
TRAVEL = 0.16                                  # deeper than a real one, so that you see it

scene = None


# MARK: Shapes

def outline(w, d, r, steps=14, cy=0.0):
    r = max(min(r, w / 2, d / 2), 0.001)
    out = []
    for cx, sy, a0 in ((w / 2 - r, d / 2 - r, 0), (-w / 2 + r, d / 2 - r, 90), (-w / 2 + r, -d / 2 + r, 180), (w / 2 - r, -d / 2 + r, 270)):
        for i in range(steps + 1):
            a = math.radians(a0 + 90 * i / steps)
            out.append((cx + r * math.cos(a), cy + sy + r * math.sin(a)))
    return out


def loft(rings, caps=(True, True)):
    """A mesh through rings of the same length, bottom to top; each ring is a list of points."""
    bm = bmesh.new()
    made = [[bm.verts.new(p) for p in ring] for ring in rings]
    n = len(rings[0])
    for a, b in zip(made, made[1:]):
        for i in range(n):
            bm.faces.new((a[i], a[(i + 1) % n], b[(i + 1) % n], b[i]))
    if caps[0]:
        bm.faces.new(list(reversed(made[0])))
    if caps[1]:
        bm.faces.new(made[-1])
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return bm


def thing(name, bm, material, smooth=32, parent=None):
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    o = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(o)
    if material:
        mesh.materials.append(material)
    if smooth:
        mesh.shade_smooth()
        mesh.set_sharp_from_angle(angle=math.radians(smooth))
        flat(o)
    o.parent = parent
    return o


def flat(o):
    """Large faces stay flat right up to their rounded edges."""
    m = o.modifiers.new("flat", "WEIGHTED_NORMAL")
    m.weight, m.keep_sharp = 100, True


def slab(w, d, r, profile, cy=0.0):
    """A rounded block. `profile` is a list of (inset, z)."""
    return loft([[(x, y, z) for x, y in outline(w - 2 * i, d - 2 * i, max(r - i, 0.02), cy=cy)] for i, z in profile])


def curve_in(z0, z1, inset, power=2.4, n=12, up=True):
    """A side that swells out: from `inset` at z0 to nothing at z1 (or the other way round)."""
    pts = []
    for k in range(n + 1):
        a = math.pi / 2 * k / n
        x, z = 1 - math.sin(a) ** (2 / power), 1 - max(math.cos(a), 0) ** (2 / power)
        pts.append((inset * x, z0 + (z1 - z0) * z))
    return pts if up else [(i, z0 + z1 - z) for i, z in reversed(pts)]


def cut(o, bm):
    c = thing("cutter", bm, None, 0)
    o.modifiers.clear()
    m = o.modifiers.new("cut", "BOOLEAN")
    m.object, m.operation, m.solver = c, "DIFFERENCE", "EXACT"
    done = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    o.modifiers.clear()
    flat(o)
    o.data = done
    done.shade_smooth()
    done.set_sharp_from_angle(angle=math.radians(32))
    bpy.data.objects.remove(c)


# MARK: Materials

def material(name, color, metal=0.0, rough=0.5, edge=0.0, grain=0.0, coat=0.0, spec=0.5, glow=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    t, p = m.node_tree, m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Metallic"].default_value = metal
    p.inputs["Roughness"].default_value = rough
    p.inputs["Specular IOR Level"].default_value = spec
    p.inputs["Coat Weight"].default_value = coat
    p.inputs["Coat Roughness"].default_value = 0.03
    if glow:
        p.inputs["Emission Color"].default_value = (*glow[0], 1)
        p.inputs["Emission Strength"].default_value = glow[1]
    normal = None
    if edge:
        b = t.nodes.new("ShaderNodeBevel")
        b.samples, b.inputs["Radius"].default_value = 6, edge
        normal = b.outputs["Normal"]
    if grain:
        # Blasted aluminium: a very fine grain in the surface and in how sharply it reflects.
        c, n = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value, n.inputs["Detail"].default_value = 90, 3
        t.links.new(c.outputs["Object"], n.inputs["Vector"])
        u = t.nodes.new("ShaderNodeBump")
        u.inputs["Strength"].default_value, u.inputs["Distance"].default_value = grain, 0.002
        t.links.new(n.outputs["Fac"], u.inputs["Height"])
        if normal:
            t.links.new(normal, u.inputs["Normal"])
        normal = u.outputs["Normal"]
        r = t.nodes.new("ShaderNodeMapRange")
        r.inputs["To Min"].default_value, r.inputs["To Max"].default_value = rough - 0.05, rough + 0.05
        t.links.new(n.outputs["Fac"], r.inputs["Value"])
        t.links.new(r.outputs["Result"], p.inputs["Roughness"])
    if normal:
        t.links.new(normal, p.inputs["Normal"])
    return m


# MARK: What is printed on the keys

WORDS = "Inter-Medium.ttf"

class Ink:
    """Collects flat shapes, in centimetres around the middle of a key."""
    def __init__(self):
        self.bm = bmesh.new()

    def poly(self, pts):
        self.bm.faces.new([self.bm.verts.new((x, y, 0)) for x, y in pts])

    def dot(self, x, y, r, n=20):
        self.poly([(x + r * math.cos(2 * math.pi * i / n), y + r * math.sin(2 * math.pi * i / n)) for i in range(n)])

    def line(self, pts, w, closed=False):
        pts = pts + pts[:1] if closed else pts
        for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
            l = math.hypot(x1 - x0, y1 - y0) or 1
            nx, ny = -(y1 - y0) / l * w / 2, (x1 - x0) / l * w / 2
            self.poly([(x0 + nx, y0 + ny), (x0 - nx, y0 - ny), (x1 - nx, y1 - ny), (x1 + nx, y1 + ny)])
        for x, y in pts:
            self.dot(x, y, w / 2, 12)

    def arc(self, x, y, rx, ry, a0, a1, w, n=28):
        self.line([(x + rx * math.cos(math.radians(a0 + (a1 - a0) * i / n)), y + ry * math.sin(math.radians(a0 + (a1 - a0) * i / n))) for i in range(n + 1)], w)

    def text(self, body, x, y, size, align="CENTER", up="CENTER", face=WORDS):
        """`size` is the height of a capital letter; `x` is the middle, left or right edge, `y` the middle or the baseline."""
        d = bpy.data.curves.new("text", "FONT")
        d.font = bpy.data.fonts.load(os.path.join(FONTS, face), check_existing=True)
        d.body, d.size, d.resolution_u = body, size / 0.727, 6
        o = bpy.data.objects.new("text", d)
        scene.collection.objects.link(o)
        mesh = bpy.data.meshes.new_from_object(o.evaluated_get(bpy.context.evaluated_depsgraph_get()))
        co = np.array([v.co for v in mesh.vertices])
        lo, hi = co.min(0), co.max(0)
        dx = {"CENTER": -(lo[0] + hi[0]) / 2, "LEFT": -lo[0], "RIGHT": -hi[0]}[align] + x
        dy = (-(lo[1] + hi[1]) / 2 if up == "CENTER" else 0) + y
        mesh.transform(Matrix.Translation((dx, dy, 0)))
        self.bm.from_mesh(mesh)
        bpy.data.objects.remove(o)


def symbol(ink, what, y):
    """The small pictures on the top row, drawn here."""
    w = 0.032
    if what in ("dim", "bright"):
        r, a, b = (0.055, 0.105, 0.125) if what == "dim" else (0.075, 0.135, 0.185)
        ink.arc(0, y, r, r, 0, 360, w)
        for i in range(8):
            c, s = math.cos(i * math.pi / 4), math.sin(i * math.pi / 4)
            ink.line([(a * c, y + a * s), (b * c, y + b * s)], w)
    elif what == "windows":
        for x0, y0, x1, y1 in ((-0.20, -0.12, -0.05, 0.02), (0.0, -0.12, 0.20, 0.12), (-0.20, 0.06, -0.05, 0.12)):
            ink.line([(x0, y + y0), (x1, y + y0), (x1, y + y1), (x0, y + y1)], w * 0.9, True)
    elif what == "find":
        ink.arc(-0.03, y + 0.03, 0.10, 0.10, 0, 360, w)
        ink.line([(0.045, y - 0.045), (0.135, y - 0.135)], w * 1.25)
    elif what == "mic":
        ink.arc(0, y + 0.09, 0.05, 0.05, 0, 180, w)
        ink.line([(-0.05, y + 0.09), (-0.05, y), ], w); ink.line([(0.05, y + 0.09), (0.05, y)], w)
        ink.arc(0, y, 0.05, 0.05, 180, 360, w)
        ink.arc(0, y, 0.105, 0.105, 180, 360, w)
        ink.line([(0, y - 0.105), (0, y - 0.165)], w); ink.line([(-0.06, y - 0.165), (0.06, y - 0.165)], w)
    elif what == "moon":
        pts = [(0.15 * math.cos(math.radians(a)), y + 0.15 * math.sin(math.radians(a))) for a in range(75, 376, 12)]
        ink.line(pts, w)
        ink.arc(0.075, y + 0.075, 0.115, 0.115, 118, 332, w)
    elif what in ("back", "next"):
        s = -1 if what == "back" else 1
        for x in (-0.15, 0.01):
            tri = [(s * x, y + 0.085), (s * x, y - 0.085), (s * (x + 0.15), y)]
            ink.poly(tri if s > 0 else tri[::-1])
    elif what == "play":
        ink.poly([(-0.16, y + 0.09), (-0.16, y - 0.09), (0.0, y)])
        for x in (0.06, 0.14):
            ink.line([(x, y + 0.075), (x, y - 0.075)], w * 1.2)
    elif what in ("mute", "quiet", "loud"):
        x = {"mute": 0.03, "quiet": -0.02, "loud": -0.07}[what]
        ink.poly([(x - 0.13, y + 0.045), (x - 0.13, y - 0.045), (x - 0.075, y - 0.045), (x - 0.075, y + 0.045)])
        ink.poly([(x - 0.085, y + 0.045), (x - 0.085, y - 0.045), (x, y - 0.115), (x, y + 0.115)])
        for i in range({"mute": 0, "quiet": 1, "loud": 3}[what]):
            ink.arc(x - 0.01, y, 0.075 + 0.06 * i, 0.075 + 0.06 * i, -42, 42, w * 0.9, 14)
    elif what == "globe":
        ink.arc(0, y, 0.125, 0.125, 0, 360, 0.02, 40)
        ink.arc(0, y, 0.055, 0.125, 0, 360, 0.016, 32)
        ink.line([(-0.125, y), (0.125, y)], 0.016)


ROWS = [
    [("Escape", 1.5, ("low", "esc", "LEFT"))] + [(f"F{i + 1}", 1, ("top", s, f"F{i + 1}")) for i, s in enumerate(
        ["dim", "bright", "windows", "find", "mic", "moon", "back", "play", "next", "mute", "quiet", "loud"])] + [("Power", 1, ("touch",))],
    [("Backquote", 1, ("two", "~", "`"))] + [(f"Digit{d}", 1, ("two", s, d)) for d, s in zip("1234567890", "!@#$%^&*()")]
    + [("Minus", 1, ("two", "_", "–")), ("Equal", 1, ("two", "+", "=")), ("Backspace", 1.5, ("low", "delete", "RIGHT"))],
    [("Tab", 1.5, ("low", "tab", "LEFT"))] + [(f"Key{c}", 1, ("one", c)) for c in "QWERTYUIOP"]
    + [("BracketLeft", 1, ("two", "{", "[")), ("BracketRight", 1, ("two", "}", "]")), ("Backslash", 1, ("two", "|", "\\"))],
    [("CapsLock", 1.75, ("caps", "caps lock", "LEFT"))] + [(f"Key{c}", 1, ("one", c)) for c in "ASDFGHJKL"]
    + [("Semicolon", 1, ("two", ":", ";")), ("Quote", 1, ("two", "”", "’")), ("Enter", 1.75, ("low", "return", "RIGHT"))],
    [("ShiftLeft", 2.25, ("low", "shift", "LEFT"))] + [(f"Key{c}", 1, ("one", c)) for c in "ZXCVBNM"]
    + [("Comma", 1, ("two", "<", ",")), ("Period", 1, ("two", ">", ".")), ("Slash", 1, ("two", "?", "/")), ("ShiftRight", 2.25, ("low", "shift", "RIGHT"))],
    [("Fn", 1, ("fn",)), ("ControlLeft", 1, ("mod", "⌃", "control", "RIGHT")), ("AltLeft", 1, ("mod", "⌥", "option", "RIGHT")),
     ("MetaLeft", 1.25, ("mod", "⌘", "command", "RIGHT")), ("Space", 5, ()), ("MetaRight", 1.25, ("mod", "⌘", "command", "LEFT")),
     ("AltRight", 1, ("mod", "⌥", "option", "LEFT")), ("ArrowLeft", 1, ("arrow", "◀")), ("ArrowUp", 1, ("arrow", "▲")), ("ArrowRight", 1, ("arrow", "▶"))],
]


def legend(ink, w, d, what):
    kind, side, foot = what[0], w / 2 - 0.20, -d / 2 + 0.21
    if kind == "one":
        ink.text(what[1], 0, 0, 0.42)
    elif kind == "two":
        ink.text(what[1], 0, 0.30, 0.30 if what[1] not in "~_" else 0.30)
        ink.text(what[2], 0, -0.27, 0.31)
    elif kind in ("low", "caps"):
        ink.text(what[1], -side if what[2] == "LEFT" else side, foot, 0.205, what[2], "BASE")
        if kind == "caps":
            ink.dot(-side + 0.05, d / 2 - 0.26, 0.045)
    elif kind == "top":
        symbol(ink, what[1], 0.20)
        ink.text(what[2], 0, foot + 0.02, 0.155, "CENTER", "BASE")
    elif kind == "mod":
        x = side if what[3] == "RIGHT" else -side
        ink.text(what[1], x, d / 2 - 0.34, 0.26, what[3])
        ink.text(what[2], x if w > 1.9 else 0, foot, 0.185 if w > 1.9 else 0.18, what[3] if w > 1.9 else "CENTER", "BASE")
    elif kind == "fn":
        ink.text("fn", side, d / 2 - 0.36, 0.205, "RIGHT")
        sub = Ink(); symbol(sub, "globe", 0)
        bmesh.ops.translate(sub.bm, verts=sub.bm.verts, vec=(-side + 0.12, foot + 0.09, 0))
        mesh = bpy.data.meshes.new("globe"); sub.bm.to_mesh(mesh); ink.bm.from_mesh(mesh)
    elif kind == "arrow":
        ink.text(what[1], 0, 0, 0.13)


# MARK: The laptop

keys = {}

def keyboard(mats):
    top = WELL_Y + 6 * PITCH / 2
    ink_all = []
    for r, row in enumerate(ROWS):
        x = -14.5 * PITCH / 2
        cy = top - (r + 0.5) * PITCH
        for code, units, what in row:
            cells = [(code, x + units * PITCH / 2, cy, units * PITCH - GAP, PITCH - GAP, what)]
            if code.startswith("Arrow"):
                half = (PITCH - GAP) / 2 - 0.02
                low = cy - (PITCH - GAP) / 2 + half / 2
                high = cy + (PITCH - GAP) / 2 - half / 2
                cells = [(code, x + PITCH / 2, high if code == "ArrowUp" else low, PITCH - GAP, half, what)]
                if code == "ArrowUp":
                    cells.append(("ArrowDown", x + PITCH / 2, low, PITCH - GAP, half, ("arrow", "▼")))
            for c, kx, ky, w, d, label in cells:
                key(c, kx, ky, w, d, label, mats)
            x += units * PITCH


def key(code, x, y, w, d, label, mats):
    rest = DECK - WELL_DEEP + 0.02
    tall = WELL_DEEP + 0.015
    hub = bpy.data.objects.new(code, None)
    scene.collection.objects.link(hub)
    hub.location = (x, y, rest)
    r = 0.17
    side = [(0.0, 0.0), (0.0, tall - 0.045)]
    edge = [(0.045 * (1 - math.cos(a)), tall - 0.045 + 0.045 * math.sin(a)) for a in [math.pi / 2 * i / 5 for i in range(1, 6)]]
    cap = thing(code + " cap", slab(w, d, r, side + edge), mats["key"], 50, hub)
    keys[code] = dict(hub=hub, x=x, y=y, w=w, d=d, z=rest + tall, rest=rest)
    if code in ("KeyF", "KeyJ"):
        bump = thing(code + " bump", slab(0.42, 0.045, 0.02, [(0, 0), (0, 0.018), (0.012, 0.028)]), mats["key"], 60, hub)
        bump.location = (0, -0.60, tall)
    if label and label[0] == "touch":
        ring = thing("touch", slab(1.16, 1.16, 0.58, [(0, 0), (0, 0.004), (0.02, 0.008), (0.05, 0.002), (0.4, -0.002)]), mats["sensor"], 60, hub)
        ring.location = (0, 0, tall)
    elif label:
        ink = Ink()
        legend(ink, w, d, label)
        thing(code + " legend", ink.bm, mats["ink"], 0, hub).location = (0, 0, tall + 0.0015)


def laptop(lit):
    aluminium = (0.085, 0.087, 0.098)
    mats = dict(
        metal=material("aluminium", aluminium, 1, 0.40, 0.022, 0.10),
        deck=material("deck", aluminium, 1, 0.42, 0.022, 0.10),
        pad=material("trackpad", (0.088, 0.090, 0.101), 1, 0.36, 0.015, 0.03),
        key=material("key", (0.0095, 0.0098, 0.011), 0, 0.50, 0, 0.05, spec=0.26),
        sensor=material("sensor", (0.006, 0.006, 0.007), 0, 0.22, spec=0.5),
        well=material("well", (0.004, 0.004, 0.005), 0, 0.6, glow=((0.75, 0.85, 1.0), lit * 0.004) if lit else None),
        ink=material("ink", (0.75, 0.77, 0.80), 0, 0.5, glow=((0.90, 0.95, 1.0), lit) if lit else None),
        glass=material("glass", (0.0012, 0.0013, 0.0018), 0, 0.035, 0.02, spec=0.45),
        black=material("black", (0.006, 0.006, 0.007), 0, 0.42),
        rubber=material("rubber", (0.01, 0.01, 0.01), 0, 0.8),
        lens=material("lens", (0.004, 0.006, 0.016), 0, 0.05, spec=0.9),
    )
    # The base: rounded underneath, almost sharp at the top.
    under = curve_in(0, 0.62, 0.62)
    lip = [(0.0, DECK - 0.035), (0.010, DECK - 0.012), (0.034, DECK)]
    base = thing("base", slab(WIDE, DEEP, ROUND, under + lip, cy=DEEP / 2), mats["metal"])
    cut(base, slab(WELL[0], WELL[1], 0.30, [(0, DECK - WELL_DEEP), (0, DECK + 0.5)], cy=WELL_Y))
    cut(base, slab(PAD[0] + 0.05, PAD[1] + 0.05, 0.62, [(0, DECK - 0.08), (0, DECK + 0.5)], cy=PAD_Y))
    # Where your finger goes to open it.
    scoop = []
    for y, grow in ((-0.3, 0.16), (0.02, 0.06), (0.12, 0.02), (0.22, -0.03), (0.28, -0.10), (0.30, -0.18)):
        scoop.append([(px, y, pz + DECK) for px, pz in outline(5.9 + 2 * grow, 1.10 + 2 * grow, 0.42 + grow)])
    cut(base, loft(scoop))
    thing("well", slab(WELL[0] - 0.02, WELL[1] - 0.02, 0.29, [(0, DECK - WELL_DEEP - 0.01), (0, DECK - WELL_DEEP + 0.004)], cy=WELL_Y), mats["well"])
    thing("groove", slab(PAD[0] + 0.05, PAD[1] + 0.05, 0.62, [(0, DECK - 0.079), (0, DECK - 0.075)], cy=PAD_Y), mats["black"])
    thing("trackpad", slab(PAD[0], PAD[1], 0.60, [(0, DECK - 0.07), (0, DECK - 0.012), (0.012, DECK - 0.002)], cy=PAD_Y), mats["pad"])
    # Speakers: rows of tiny holes either side of the keys.
    holes = bmesh.new()
    left = WELL[0] / 2 + 0.34
    step = 0.115
    for j in range(int(WELL[1] / (step * 0.866))):
        for i in range(8):
            hx, hy = left + (i + 0.5 * (j % 2)) * step, WELL_Y - WELL[1] / 2 + 0.04 + j * step * 0.866
            for s in (-1, 1):
                holes.faces.new([holes.verts.new((s * hx + 0.034 * math.cos(a * math.pi / 5), hy + 0.034 * math.sin(a * math.pi / 5), DECK + 0.0008)) for a in range(10)])
    bmesh.ops.recalc_face_normals(holes, faces=holes.faces)
    thing("speakers", holes, mats["black"], 0)
    keyboard(mats)
    for fx in (-1, 1):
        for fy in (2.6, DEEP - 2.6):
            foot = thing("foot", slab(1.5, 1.5, 0.75, [(0.1, -FOOT), (0, -FOOT + 0.04), (0, 0.1)]), mats["rubber"])
            foot.location = (fx * (WIDE / 2 - 2.7), fy, 0)
    # The hinge: a black barrel between base and lid.
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=40, radius1=0.24, radius2=0.24, depth=26.4)
    bar = thing("hinge", bm, mats["black"], 40)
    bar.matrix_world = Matrix.Translation(HINGE + Vector((0, 0.02, -0.10))) @ Matrix.Rotation(math.pi / 2, 4, "Y")

    # The lid, modelled closed, around its hinge.
    lid = bpy.data.objects.new("lid", None)
    scene.collection.objects.link(lid)
    lid.location = HINGE
    z = 0.045                                  # a rubber seal keeps the lid this far off the base
    cy = -DEEP + LID_DEEP / 2
    over = curve_in(LID - 0.16, LID, 0.16, 2.2, 8, up=False)
    thing("shell", slab(WIDE, LID_DEEP, ROUND, [(0.02, 0), (0.0, 0.018)] + over, cy=cy), mats["metal"], 32, lid).location.z = z - 0.07
    glass = thing("glass", slab(WIDE - 0.20, LID_DEEP - 0.20, ROUND - 0.10, [(0.03, -0.022), (0.0, -0.010), (0.0, 0.05)], cy=cy), mats["glass"], 32, lid)
    glass.location.z = z - 0.07
    eye = thing("camera", slab(0.20, 0.20, 0.10, [(0, 0), (0, 0.002)]), mats["lens"], 0, lid)
    eye.location = (0, -DEEP + TOP_BEZEL + 0.24, z - 0.07 - 0.0245)
    return lid, z - 0.07 - 0.022


def corners(lid, face, w, h, top):
    """Four points on the glass, as seen when it is open: top left, top right, bottom right, bottom left."""
    y = -DEEP + top
    return [lid.matrix_world @ Vector(p) for p in ((-w / 2, y, face), (w / 2, y, face), (w / 2, y + h, face), (-w / 2, y + h, face))]


# MARK: Pictures

def begin(samples, clear=True):
    global scene
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    p = bpy.context.preferences.addons["cycles"].preferences
    p.compute_device_type = "METAL"
    p.get_devices()
    for d in p.devices:
        d.use = d.type == "METAL"
    c = scene.cycles
    c.device, c.samples, c.use_adaptive_sampling, c.adaptive_threshold = "GPU", samples, True, 0.01
    c.use_denoising, c.denoiser = True, "OPENIMAGEDENOISE"
    c.denoising_input_passes, c.denoising_prefilter = "RGB_ALBEDO_NORMAL", "ACCURATE"
    c.max_bounces, c.sample_clamp_indirect, c.seed = 8, 6, 7
    scene.render.film_transparent = clear
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA" if clear else "RGB"
    scene.render.image_settings.color_depth = "8"
    scene.view_settings.view_transform = "AgX" if clear else "Standard"
    scene.view_settings.look = "AgX - Medium High Contrast" if clear else "None"
    w = bpy.data.worlds.new("world")
    w.use_nodes = True
    scene.world = w
    return w.node_tree.nodes["Background"]


def light(name, at, to, size, power, color=(1, 1, 1), spare=False):
    d = bpy.data.lights.new(name, "AREA")
    d.shape, d.size, d.size_y, d.energy, d.color, d.spread = "RECTANGLE", size[0], size[1], power, color, math.pi
    o = bpy.data.objects.new(name, d)
    scene.collection.objects.link(o)
    o.location = at
    o.rotation_euler = (Vector(to) - Vector(at)).to_track_quat("-Z", "Y").to_euler()
    o.visible_camera = False
    if spare:
        # This one lights everything but the glass, where it would show as a white stripe.
        c = bpy.data.collections.new(name + " lights")
        for each in scene.objects:
            if each.type == "MESH" and each.name.split(".")[0] not in ("glass", "camera"):
                c.objects.link(each)
        o.light_linking.receiver_collection = c
    return o


def camera(lens):
    d = bpy.data.cameras.new("camera")
    d.lens, d.sensor_width, d.clip_end = lens, 36, 2000
    o = bpy.data.objects.new("camera", d)
    scene.collection.objects.link(o)
    scene.camera = o
    return o


def ground():
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=120)
    o = thing("ground", bm, material("ground", (0.3, 0.3, 0.3), 0, 0.9), 0)
    o.location.z = -FOOT
    o.is_shadow_catcher = True
    o.visible_glossy = False
    return o


def haze():
    """A soft glow for the glass to mirror: bright at one side, nothing at the other, so it has no edge."""
    m = bpy.data.materials.new("haze")
    m.use_nodes = True
    t = m.node_tree
    t.nodes.clear()
    c, d, r, e, o = (t.nodes.new("ShaderNode" + n) for n in ("TexCoord", "Mapping", "TexGradient", "Emission", "OutputMaterial"))
    r.gradient_type = "SPHERICAL"
    d.inputs["Scale"].default_value = (1 / 150, 1 / 125, 1)
    e.inputs["Color"].default_value = (0.55, 0.68, 1.0, 1)
    x = t.nodes.new("ShaderNodeMath")
    x.operation, x.inputs[1].default_value = "MULTIPLY", 5
    t.links.new(c.outputs["Object"], d.inputs["Vector"]); t.links.new(d.outputs["Vector"], r.inputs["Vector"])
    t.links.new(r.outputs["Fac"], x.inputs[0]); t.links.new(x.outputs[0], e.inputs["Strength"]); t.links.new(e.outputs[0], o.inputs[0])
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=160)
    o = thing("haze", bm, m, 0)
    o.location = (-85, -200, 95)
    o.rotation_euler = (math.pi / 2, 0, 0)
    o.visible_camera = o.visible_diffuse = o.visible_shadow = False


def spot(cam, p):
    v = world_to_camera_view(scene, cam, Vector(p))
    return [round(v.x, 5), round(1 - v.y, 5)]


def shoot(name, size):
    scene.render.resolution_x, scene.render.resolution_y, scene.render.resolution_percentage = *size, 100
    scene.render.filepath = os.path.join(WORK, name + ".png")
    bpy.ops.render.render(write_still=True)
    return scene.render.filepath


def fade(path, left=0, right=0, top=0, bottom=0, corner=0, solid=None):
    """Lets the picture's own edges dissolve. With `solid`, a picture of the laptop alone, only its shadow does."""
    image = bpy.data.images.load(path, check_existing=False)
    w, h = image.size
    px = np.empty(w * h * 4, np.float32)
    image.pixels.foreach_get(px)
    px = px.reshape(h, w, 4)
    soft = lambda t: (lambda c: c * c * (3 - 2 * c))(np.clip(t, 0, 1))
    x, y = (np.arange(w) + 0.5) / w, 1 - (np.arange(h) + 0.5) / h
    mask = np.ones((h, w), np.float32)
    for share, run in ((left, x), (right, 1 - x)):
        if share: mask *= soft(run[None, :] / (share + corner * soft((y - 0.62) / 0.35))[:, None])
    for share, run in ((top, y), (bottom, 1 - y)):
        if share: mask *= soft(run / share)[:, None]
    if solid:
        alone = bpy.data.images.load(solid, check_existing=False)
        o = np.empty(w * h * 4, np.float32)
        alone.pixels.foreach_get(o)
        bpy.data.images.remove(alone)
        o = o.reshape(h, w, 4)[..., 3]
        shadow = np.clip((px[..., 3] - o) / np.maximum(1 - o, 1e-4) * 1.15 - 0.15, 0, 1) * mask
        whole = o + shadow * (1 - o)
        px[..., :3] *= (px[..., 3] / np.maximum(whole, 1e-4))[..., None].clip(0, 4)
        px[..., :3] = px[..., :3].clip(0, 1)
        px[..., 3] = whole
    else:
        px[..., 3] *= mask
    image.pixels.foreach_set(px.ravel())
    image.filepath_raw, image.file_format = path, "PNG"
    image.save()
    bpy.data.images.remove(image)


def webp(path, name, quality):
    subprocess.run(["cwebp", "-quiet", "-m", "6", "-q", str(quality), "-alpha_q", "100", "-exact", "-sharp_yuv", path, "-o", os.path.join(OUT, name + ".webp")], check=True)


def ease(t):
    return t * t * (3 - 2 * t)


# MARK: It opens

LAST = 94                                      # how far the lid is open at the end, in degrees
FRAMES = 24
ASPECT = 1.33

def studio():
    sky = begin(96 if DRAFT else 256)
    sky.inputs["Color"].default_value, sky.inputs["Strength"].default_value = (0.55, 0.65, 0.95, 1), 0.10
    lid, face = laptop(0)
    global floor
    floor = ground()
    light("over", (0, 30, 60), (0, 10, 0), (80, 30), 70000, (1.0, 0.98, 0.96))
    light("left", (-66, 2, 30), (0, 10, 3), (14, 60), 60000, (0.86, 0.92, 1.0), True)
    light("right", (66, 6, 30), (0, 10, 3), (14, 60), 60000, (1.0, 0.93, 0.88), True)
    light("front", (0, -80, 26), (0, 0, 2), (110, 14), 70000, (0.92, 0.95, 1.0), True)
    haze()
    return lid, face


def pose(lid, cam, t):
    """t from 0, closed, to 1, open. The front edge of the base stays where it is in the picture."""
    lid.rotation_euler.x = -math.radians(LAST) * min(max(ease(t), 0.0), 1)
    k = ease(min(t * 1.02, 1))
    pitch = math.radians(17 + (LAST - 90 - 17) * k)         # at the end the camera looks straight at the glass
    rise = math.radians(25 + (8.2 - 25) * k)
    far = 185
    front = Vector((0, 0, DECK))
    cam.location = front + Vector((0, -math.cos(rise), math.sin(rise))) * far
    cam.rotation_euler = (math.pi / 2 - pitch, 0, 0)
    cam.data.shift_y = 0
    bpy.context.view_layer.update()
    v = world_to_camera_view(scene, cam, Vector((0, 0, -FOOT)))
    cam.data.shift_y = (v.y - 0.095) / ASPECT
    bpy.context.view_layer.update()


def both(name, size):
    """The laptop with its shadow, and the shadow gone before the picture's edge."""
    p = shoot(name, size)
    floor.hide_render, many = True, scene.cycles.samples
    scene.cycles.samples, scene.cycles.use_denoising = 32, False
    alone = shoot(name + "-alone", size)
    floor.hide_render, scene.cycles.samples, scene.cycles.use_denoising = False, many, True
    fade(p, 0.07, 0.07, 0.95, 0.08, solid=alone)
    return p


def opening(only=None):
    lid, face = studio()
    cam = camera(185 * 36 / (WIDE * 1.135))
    scene.render.resolution_x, scene.render.resolution_y = 1800, round(1800 / ASPECT)
    steps = []
    for i in range(FRAMES):
        pose(lid, cam, i / (FRAMES - 1))
        there = corners(lid, face, *SCREEN, TOP_BEZEL)
        n = (there[1] - there[0]).cross(there[3] - there[0])
        steps.append(dict(corners=[spot(cam, p) for p in there], seen=bool(n.dot(there[0] - cam.matrix_world.translation) > 0)))
    a, _, c, _ = steps[-1]["corners"]
    notch = [spot(cam, p) for p in corners(lid, face, *NOTCH, TOP_BEZEL)]
    info = dict(size=[1800, round(1800 / ASPECT)], frames=FRAMES, front=[2600, round(2600 / ASPECT)], steps=steps,
                screen=dict(left=a[0], top=a[1], width=round(c[0] - a[0], 5), height=round(c[1] - a[1], 5),
                            radius=[round(0.32 / SCREEN[0] , 5), round(0.32 / SCREEN[0], 5), 0, 0],
                            notch=dict(left=notch[0][0], top=notch[0][1], width=round(notch[2][0] - notch[0][0], 5), height=round(notch[2][1] - notch[0][1], 5),
                                       radius=round(0.16 / SCREEN[0], 5))))
    save(opening=info)
    for i in range(FRAMES) if only is None else only:
        pose(lid, cam, i / (FRAMES - 1))
        p = both(f"open-{i:02d}", (1000, round(1000 / ASPECT)) if only is not None else (1800, round(1800 / ASPECT)))
        if only is None: webp(p, f"open-{i:02d}", 86)
    pose(lid, cam, 1)
    if only is None:
        p = both("front", (2600, round(2600 / ASPECT)))
        webp(p, "front", 90)


# MARK: The keys, close

CLOSE = (2600, 1500)

def close(only=False):
    sky = begin(64 if only else 128 if DRAFT else 512)
    sky.inputs["Color"].default_value, sky.inputs["Strength"].default_value = (0.20, 0.30, 0.75, 1), 0.10
    lid, face = laptop(2.6)
    lid.rotation_euler.x = -math.radians(112)
    light("dusk", (-40, 66, 44), (0, 12, 0), (90, 20), 30000, (1.0, 0.66, 0.56))
    light("sky", (24, 20, 60), (0, 10, 0), (70, 50), 26000, (0.55, 0.68, 1.0))
    light("side", (58, 2, 14), (6, 8, 1), (10, 44), 22000, (0.60, 0.74, 1.0))
    cam = camera(31)
    cam.location = (7.0, -9.5, 18.5)
    cam.rotation_euler = (Vector((1.0, 13.0, 0)) - cam.location).to_track_quat("-Z", "Y").to_euler()
    k = keys["MetaRight"]
    cam.data.dof.use_dof = True
    cam.data.dof.focus_distance = (Vector((k["x"], k["y"], k["z"])) - cam.location).length
    cam.data.dof.aperture_fstop = 0.45         # f/45 at this size: only the far corner softens
    scene.render.resolution_x, scene.render.resolution_y = CLOSE
    bpy.context.view_layer.update()
    where = {}
    middle = DECK - WELL_DEEP / 2              # half way down, the line runs between a key and the side of the one behind it
    for code, k in keys.items():
        w, d = k["w"] / 2 + GAP / 2, k["d"] / 2 + (0.02 if code in ("ArrowUp", "ArrowDown") else GAP / 2)
        where[code] = [spot(cam, (k["x"] + sx * w, k["y"] + sy * d, middle)) for sx, sy in ((-1, 1), (1, 1), (1, -1), (-1, -1))]
    save(keyboard=dict(size=list(CLOSE)), keys=where)
    for name in ("keys-up", "keys-down"):
        for k in keys.values():
            k["hub"].location.z = k["rest"] - (TRAVEL if name == "keys-down" else 0)
        p = shoot(name, CLOSE)
        fade(p, left=0.02, right=0.02, top=0.16, bottom=0.36, corner=0.16)
        if only: break
        webp(p, name, 88)


# MARK: Wallpaper

def wallpaper(night):
    """Big soft sheets, one behind the other, lit from the upper left."""
    begin(48 if DRAFT else 256, clear=False)
    bg = scene.world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.05, 0.08, 0.30, 1) if night else (0.80, 0.88, 1.0, 1)
    bg.inputs["Strength"].default_value = 0.5 if night else 0.75
    day = ["#ffe9dc", "#ffd3c2", "#ffb8a8", "#c3cdfb", "#8fbcff", "#5a97fb", "#2f6cf0", "#1f4fd0"]
    dark = ["#1b2460", "#3a3380", "#7a4a86", "#3b4aa8", "#2747a8", "#1c358c", "#142768", "#0d1a48"]
    hexed = lambda h: tuple((int(h[i:i + 2], 16) / 255) ** 2.2 for i in (1, 3, 5))
    for n, tone in enumerate(dark if night else day):
        m = material(f"sheet {n}", hexed(tone), 0, 0.55, spec=0.3)
        t = m.node_tree
        p = t.nodes["Principled BSDF"]
        p.inputs["Sheen Weight"].default_value = 0.25
        # Each sheet runs from its own colour to its neighbour's.
        c, r, g = t.nodes.new("ShaderNodeTexCoord"), t.nodes.new("ShaderNodeMapRange"), t.nodes.new("ShaderNodeMix")
        s = t.nodes.new("ShaderNodeSeparateXYZ")
        g.data_type = "RGBA"
        tones = dark if night else day
        g.inputs["A"].default_value = (*hexed(tone), 1)
        g.inputs["B"].default_value = (*hexed(tones[min(n + 1, len(tones) - 1)]), 1)
        r.inputs["From Min"].default_value, r.inputs["From Max"].default_value = (-9, 9) if n % 2 else (9, -9)
        t.links.new(c.outputs["Object"], s.inputs["Vector"]); t.links.new(s.outputs["X"], r.inputs["Value"])
        t.links.new(r.outputs["Result"], g.inputs["Factor"]); t.links.new(g.outputs["Result"], p.inputs["Base Color"])
        bm = bmesh.new()
        xs = np.linspace(-13, 13, 260)
        base = 4.6 - n * 1.32
        line = base + 1.5 * np.sin(xs * 0.30 + n * 0.95 + 0.4) + 0.55 * np.sin(xs * 0.55 - n * 1.4) - 0.05 * xs * (1 if n % 2 else -1)
        grid = []
        lift = [(0.0, 0.0), (0.03, 0.10), (0.10, 0.20), (0.24, 0.30), (0.5, 0.36), (1.1, 0.30), (2.2, 0.08), (4, -0.25), (14, -0.9)]
        for x, y in zip(xs, line):
            grid.append([bm.verts.new((x, y - down, n * 0.85 + up * 1.9)) for down, up in lift])
        for a, b in zip(grid, grid[1:]):
            for i in range(len(lift) - 1):
                bm.faces.new((a[i], a[i + 1], b[i + 1], b[i]))
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        o = thing(f"sheet {n}", bm, m, 0)
        o.data.shade_smooth()
        o.modifiers.new("smooth", "SUBSURF").render_levels = 2
    bm = bmesh.new()
    bmesh.ops.create_grid(bm, x_segments=1, y_segments=1, size=40)
    thing("back", bm, material("back", hexed("#151d55" if night else "#fff3ea"), 0, 0.8), 0).location.z = -1.2
    light("sun", (-14, 16, 22), (0, 0, 2), (9, 9), 2600 if night else 4300, (0.75, 0.82, 1) if night else (1, 0.95, 0.90))
    light("fill", (18, -6, 24), (0, 0, 2), (20, 20), 900 if night else 2600, (0.6, 0.7, 1.0))
    cam = camera(50)
    cam.data.type, cam.data.ortho_scale = "ORTHO", 17.5
    cam.location, cam.rotation_euler = (0, 0, 60), (0, 0, 0)
    name = "wallpaper-night" if night else "wallpaper"
    p = shoot(name, (2400, 1500))
    webp(p, name, 82)


def save(**part):
    path = os.path.join(OUT, "mac.json")
    old = json.load(open(path)) if os.path.exists(path) else {}
    json.dump({**old, **part}, open(path, "w"), separators=(",", ":"))


os.makedirs(OUT, exist_ok=True)
for what in WHAT:
    if what == "open": opening()
    elif what.startswith("open:"): opening([int(i) for i in what[5:].split("+")])
    elif what == "keys": close()
    elif what == "keys:try": close(True)
    elif what == "wallpaper": wallpaper(False); wallpaper(True)
