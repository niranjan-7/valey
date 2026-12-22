# Blender sources for the hero cards

The 3D card on the landing page is modelled and rendered from these scripts, so it can be
regenerated rather than edited by hand. Needs Blender 5.x; no add-ons.

Run from a terminal (adjust the Blender path):

```powershell
$b = "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"

# Model -> public/models/card.glb (bevelled body, raised chip, contactless mark)
& $b -b --factory-startup -P website\blender\make_card.py -- website\public\models\card.glb

# Share image (1200x630) and the transparent still shown while the 3D scene loads
& $b -b --factory-startup -P website\blender\render_fan.py -- website\public\models\card.glb website\public\og.jpg 1200 630 fan 10.5 opaque
& $b -b --factory-startup -P website\blender\render_fan.py -- website\public\models\card.glb website\public\hero-fan.webp 1400 900 fan 13.5 transparent
```

`render_fan.py` arguments: glb, output (`.jpg`, `.webp` or `.png`), width, height, `fan`,
camera distance, `opaque` or `transparent`.

The model has no text. The front face is UV-mapped 0..1 across the card and the site paints
each card's label, number and gradient onto it at runtime (see `components/Scene.tsx`).
The chip sits where the old canvas chip was.
