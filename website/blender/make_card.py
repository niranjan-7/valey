import bpy, bmesh, math, sys, os
from mathutils import Vector

OUT = sys.argv[sys.argv.index("--") + 1]

W, H, T = 3.2, 3.2 / 1.585, 0.045   # card size, same aspect as the old plane
R = 0.125                             # corner radius
PX = 3.2 / 1024                       # canvas pixel -> world units

bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, color, rough=0.4, metal=0.0, coat=0.0, emit=None):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = (*color, 1)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    if coat:
        b.inputs["Coat Weight"].default_value = coat
        b.inputs["Coat Roughness"].default_value = 0.08
    return m


m_front = mat("CardFront", (0.8, 0.8, 0.85), rough=0.38, coat=1.0)
m_edge = mat("CardEdge", (0.05, 0.06, 0.09), rough=0.5)
m_chip = mat("Chip", (0.95, 0.74, 0.32), rough=0.28, metal=1.0)
m_line = mat("ChipLine", (0.35, 0.22, 0.05), rough=0.5, metal=0.6)
m_wave = mat("Contactless", (0.95, 0.97, 1.0), rough=0.3, metal=0.2)


def rounded_outline(w, h, r, seg=14):
    pts = []
    corners = [(w / 2 - r, h / 2 - r, 0), (-w / 2 + r, h / 2 - r, 90),
               (-w / 2 + r, -h / 2 + r, 180), (w / 2 - r, -h / 2 + r, 270)]
    for cx, cy, a0 in corners:
        for i in range(seg + 1):
            a = math.radians(a0 + 90 * i / seg)
            pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


# ---- card body ----
bm = bmesh.new()
outline = rounded_outline(W, H, R)
top = [bm.verts.new((x, y, T / 2)) for x, y in outline]
bot = [bm.verts.new((x, y, -T / 2)) for x, y in outline]
bm.faces.new(top)
bm.faces.new(list(reversed(bot)))
n = len(outline)
for i in range(n):
    j = (i + 1) % n
    bm.faces.new((top[i], bot[i], bot[j], top[j]))
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
bmesh.ops.bevel(bm, geom=list(bm.edges), offset=0.012, segments=3, profile=0.6, affect="EDGES")
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)

bm.normal_update()
# The big front plate must point +Z (outward); flip the whole solid if not.
plate = max(bm.faces, key=lambda f: f.calc_area() * (1 if f.calc_center_median().z > 0 else 0))
if plate.normal.z < 0:
    bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
    bm.normal_update()
uv = bm.loops.layers.uv.new("UVMap")
for f in bm.faces:
    for l in f.loops:
        p = l.vert.co
        l[uv].uv = ((p.x + W / 2) / W, (p.y + H / 2) / H)
    c = f.calc_center_median()
    f.material_index = 0 if (f.normal.z > 0.9 and c.z > 0 and f.calc_area() > 1.0) else 1

me = bpy.data.meshes.new("Card")
bm.to_mesh(me)
bm.free()
me.materials.append(m_front)
me.materials.append(m_edge)
card = bpy.data.objects.new("Card", me)
bpy.context.scene.collection.objects.link(card)


def box(name, cx, cy, cz, sx, sy, sz, bevel, material):
    b = bmesh.new()
    bmesh.ops.create_cube(b, size=1.0)
    bmesh.ops.scale(b, vec=(sx, sy, sz), verts=b.verts)
    bmesh.ops.translate(b, vec=(cx, cy, cz), verts=b.verts)
    if bevel:
        bmesh.ops.bevel(b, geom=list(b.edges), offset=bevel, segments=2, affect="EDGES")
    m = bpy.data.meshes.new(name)
    b.to_mesh(m)
    b.free()
    m.materials.append(material)
    return m


# ---- chip (same spot the old canvas chip used) ----
cx = (130 - 512) * PX
cy = (323 - 246) * PX
cw, ch = 120 * PX, 92 * PX
zc = T / 2 + 0.006
chip_me = box("ChipBody", cx, cy, zc, cw, ch, 0.014, 0.012, m_chip)
chip = bpy.data.objects.new("Chip", chip_me)
bpy.context.scene.collection.objects.link(chip)

lines = bmesh.new()
for (lx, ly, sx, sy) in [(cx, cy, cw * 0.92, 0.006), (cx, cy, 0.006, ch * 0.92),
                         (cx, cy + ch * 0.22, cw * 0.92, 0.004), (cx, cy - ch * 0.22, cw * 0.92, 0.004)]:
    bmesh.ops.create_cube(lines, size=1.0)
    # newest 8 verts belong to the cube just made
    vs = lines.verts[-8:]
    bmesh.ops.scale(lines, vec=(sx, sy, 0.004), verts=vs)
    bmesh.ops.translate(lines, vec=(lx, ly, T / 2 + 0.0135), verts=vs)
lm = bpy.data.meshes.new("ChipLines")
lines.to_mesh(lm)
lines.free()
lm.materials.append(m_line)
chip_lines = bpy.data.objects.new("ChipLines", lm)
bpy.context.scene.collection.objects.link(chip_lines)

# ---- contactless mark: three thin arcs, built as flat ribbons ----
wave = bmesh.new()
wx, wy = (250 - 512) * PX, cy
for rad in (0.05, 0.095, 0.14):
    steps = 14
    a0, a1 = math.radians(-42), math.radians(42)
    ring = []
    for i in range(steps + 1):
        a = a0 + (a1 - a0) * i / steps
        ring.append((math.cos(a), math.sin(a)))
    wd = 0.011
    vt, vb = [], []
    for (c, s) in ring:
        for r_, lst, z in ((rad - wd, vt, T / 2 + 0.0045), (rad + wd, vt, T / 2 + 0.0045)):
            lst.append(wave.verts.new((wx + c * r_, wy + s * r_, z)))
            vb.append(wave.verts.new((wx + c * r_, wy + s * r_, T / 2 - 0.0005)))
    for i in range(steps):
        a, b, c2, d = vt[2 * i], vt[2 * i + 1], vt[2 * i + 3], vt[2 * i + 2]
        wave.faces.new((a, b, c2, d))
        ba, bb, bc, bd = vb[2 * i], vb[2 * i + 1], vb[2 * i + 3], vb[2 * i + 2]
        wave.faces.new((bd, bc, bb, ba))
        wave.faces.new((a, d, bd, ba))
        wave.faces.new((b, bb, bc, c2))
    wave.faces.new((vt[0], vb[0], vb[1], vt[1]))
    wave.faces.new((vt[-1], vb[-1], vb[-2], vt[-2]))
bmesh.ops.recalc_face_normals(wave, faces=wave.faces)
wm = bpy.data.meshes.new("Contactless")
wave.to_mesh(wm)
wave.free()
wm.materials.append(m_wave)
wave_obj = bpy.data.objects.new("Contactless", wm)
bpy.context.scene.collection.objects.link(wave_obj)

# ---- orient for glTF: card faces +Z toward the camera, height along Y ----
# Built in XY with the front on +Z, which glTF (Y-up) would lay flat. Rotate
# +90 degrees about X so Z -> -Y? No: we want the exporter's Y-up conversion to
# land the front on +Z, i.e. Blender front = -Y. Rotate the whole set -90 about X
# is wrong; +90 about X maps (x,y,z) -> (x,-z,y): front +Z -> -Y, height Y -> Z.
group = bpy.data.objects.new("CardRoot", None)
bpy.context.scene.collection.objects.link(group)
for o in (card, chip, chip_lines, wave_obj):
    o.parent = group
group.rotation_euler = (math.radians(90), 0, 0)

for o in (card,):
    for p in o.data.polygons:
        p.use_smooth = True

bpy.ops.object.select_all(action="DESELECT")
for o in (group, card, chip, chip_lines, wave_obj):
    o.select_set(True)
bpy.context.view_layer.objects.active = group
os.makedirs(os.path.dirname(OUT), exist_ok=True)
bpy.ops.export_scene.gltf(filepath=OUT, export_format="GLB", use_selection=True,
                          export_yup=True, export_apply=True, export_materials="EXPORT",
                          export_image_format="NONE")
tris = sum(len(o.data.polygons) for o in (card, chip, chip_lines, wave_obj))
print("EXPORTED", OUT, os.path.getsize(OUT), "bytes;", tris, "faces")
