import bpy, math, sys, os

GLB = sys.argv[sys.argv.index("--") + 1]
OUT = sys.argv[sys.argv.index("--") + 2]
W = int(sys.argv[sys.argv.index("--") + 3]) if len(sys.argv) > sys.argv.index("--") + 3 else 1600
H = int(sys.argv[sys.argv.index("--") + 4]) if len(sys.argv) > sys.argv.index("--") + 4 else 1000
_a = sys.argv[sys.argv.index("--") + 1:]
MODE = _a[4] if len(_a) > 4 else "fan"
DIST = float(_a[5]) if len(_a) > 5 else 13.5
TRANSPARENT = (_a[6] == "transparent") if len(_a) > 6 else False

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene

LOOKS = [("#3B82F6", "#1E3A8A"), ("#7C5CD6", "#40308A"), ("#2FA36B", "#14614A"),
         ("#F2A33A", "#B45F16"), ("#F0585C", "#9B2349")]


def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c]


def gradient_mat(name, a, b):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    uv = nt.nodes.new("ShaderNodeTexCoord")
    sep = nt.nodes.new("ShaderNodeSeparateXYZ")
    mix = nt.nodes.new("ShaderNodeMath")      # (u + (1-v)) / 2 diagonal, like the canvas
    inv = nt.nodes.new("ShaderNodeMath")
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    nt.links.new(uv.outputs["UV"], sep.inputs[0])
    inv.operation = "SUBTRACT"
    inv.inputs[0].default_value = 1.0
    nt.links.new(sep.outputs["Y"], inv.inputs[1])
    mix.operation = "ADD"
    nt.links.new(sep.outputs["X"], mix.inputs[0])
    nt.links.new(inv.outputs[0], mix.inputs[1])
    div = nt.nodes.new("ShaderNodeMath")
    div.operation = "DIVIDE"
    nt.links.new(mix.outputs[0], div.inputs[0])
    div.inputs[1].default_value = 2.0
    nt.links.new(div.outputs[0], ramp.inputs[0])
    ramp.color_ramp.elements[0].color = (*srgb(a), 1)
    ramp.color_ramp.elements[1].color = (*srgb(b), 1)
    nt.links.new(ramp.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 0.32
    bsdf.inputs["Coat Weight"].default_value = 0.8
    bsdf.inputs["Coat Roughness"].default_value = 0.06
    bsdf.inputs["Metallic"].default_value = 0.15
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    return m


def import_card(i):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=GLB)
    new = [o for o in bpy.data.objects if o not in before]
    root = [o for o in new if o.parent is None][0]
    for o in new:
        if o.type == "MESH" and o.data.materials and o.data.materials[0].name.startswith("CardFront"):
            o.data.materials[0] = gradient_mat(f"Look{i}", *LOOKS[i])
    return root


slot_objs = []
n = len(LOOKS)
for i in range(n):
    root = import_card(i)
    slot = bpy.data.objects.new(f"Slot{i}", None)
    sc.collection.objects.link(slot)
    root.parent = slot
    k = i - (n - 1) / 2
    if MODE == "fan":
        slot.location = (k * 0.75, -i * 0.07, -abs(k) * 0.1)
        slot.rotation_euler = (0, math.radians(-k * 11.5), 0)
    slot_objs.append(slot)

# world: deep navy like the site
w = bpy.data.worlds.new("W")
sc.world = w
w.use_nodes = True
bg = w.node_tree.nodes["Background"]
bg.inputs["Color"].default_value = (0.004, 0.007, 0.018, 1)
bg.inputs["Strength"].default_value = 1.0

# soft boxes: key top-right, cool rim from the left, warm fill below
def area(name, loc, size, energy, color, target=(0, 0, 0)):
    ld = bpy.data.lights.new(name, "AREA")
    ld.size = size
    ld.energy = energy
    ld.color = color
    ob = bpy.data.objects.new(name, ld)
    sc.collection.objects.link(ob)
    ob.location = loc
    d = bpy.data.objects.new(name + "T", None)
    sc.collection.objects.link(d)
    d.location = target
    c = ob.constraints.new("TRACK_TO")
    c.target = d
    c.track_axis = "TRACK_NEGATIVE_Z"
    c.up_axis = "UP_Y"

area("Key", (4.5, -5.5, 4.5), 5.0, 900, (1.0, 0.97, 0.92))
area("Rim", (-6.0, -3.0, 2.0), 4.0, 600, (0.55, 0.75, 1.0))
area("Fill", (0, -6.0, -4.0), 6.0, 160, (1.0, 0.9, 0.85))

cam = bpy.data.cameras.new("Cam")
cam.angle = math.radians(35)
cam.sensor_fit = "VERTICAL"
co = bpy.data.objects.new("Cam", cam)
sc.collection.objects.link(co)
co.location = (0, -DIST, 0)
co.rotation_euler = (math.radians(90), 0, 0)
sc.camera = co

sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = 96
sc.cycles.use_denoising = True
sc.render.resolution_x = W
sc.render.resolution_y = H
ext = os.path.splitext(OUT)[1].lower()
sc.render.image_settings.file_format = {".jpg": "JPEG", ".webp": "WEBP"}.get(ext, "PNG")
if ext in (".jpg", ".webp"):
    sc.render.image_settings.quality = 88
sc.render.film_transparent = TRANSPARENT
if TRANSPARENT:
    sc.render.image_settings.color_mode = "RGBA"
sc.render.filepath = OUT
sc.view_settings.view_transform = "AgX"
bpy.ops.render.render(write_still=True)
print("RENDERED", OUT)
