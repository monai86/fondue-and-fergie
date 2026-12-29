import math
import os
import subprocess
from PIL import Image, ImageDraw, ImageFilter

ROOT_DIR = "/Users/porschecaa/.gemini/antigravity/scratch/FondueAndFergie"
RAW_PNG = os.path.join(ROOT_DIR, "build", "icon_tmp", "bunnies_raw.png")
ICONSET_DIR = os.path.join(ROOT_DIR, "build", "icon_tmp", "AppIcon.iconset")
OUT_ICNS = os.path.join(ROOT_DIR, "Resources", "AppIcon.icns")
OUT_WEB_ICON = os.path.join(ROOT_DIR, "docs", "assets", "app-icon.png")

os.makedirs(ICONSET_DIR, exist_ok=True)
os.makedirs(os.path.dirname(OUT_ICNS), exist_ok=True)
os.makedirs(os.path.dirname(OUT_WEB_ICON), exist_ok=True)

SIZE = 1024
PAD = 88  # Standard macOS icon inset so icon matches Apple's optical grid

# 1. Build cozy pastel gradient squircle card (soft cream-peach to lavender-sky)
bg = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
grad = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
px = grad.load()
for y in range(SIZE):
    t = y / (SIZE - 1)
    # Soft warm milk-peach top -> cozy pastel sky-cream bottom
    r = int(255 * (1 - t) + 236 * t)
    g = int(241 * (1 - t) + 244 * t)
    b = int(230 * (1 - t) + 255 * t)
    for x in range(SIZE):
        px[x, y] = (r, g, b, 255)

# Rounded squircle mask
mask = Image.new("L", (SIZE, SIZE), 0)
draw = ImageDraw.Draw(mask)
draw.rounded_rectangle([PAD, PAD, SIZE - PAD, SIZE - PAD], radius=196, fill=255)

# Soft drop shadow under card
shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
sdraw = ImageDraw.Draw(shadow)
sdraw.rounded_rectangle([PAD, PAD + 14, SIZE - PAD, SIZE - PAD + 14], radius=196, fill=(75, 58, 52, 70))
shadow = shadow.filter(ImageFilter.GaussianBlur(26))
bg = Image.alpha_composite(bg, shadow)

card = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
card.paste(grad, (0, 0), mask)

# Cozy soft meadow-cream floor oval inside the icon
floor_layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
fdraw = ImageDraw.Draw(floor_layer)
fdraw.ellipse([180, 620, 844, 835], fill=(255, 224, 210, 140))
floor_layer = floor_layer.filter(ImageFilter.GaussianBlur(24))
card = Image.alpha_composite(card, Image.composite(floor_layer, Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0)), mask))

# Cute pastel floating sparkles / heart accent in upper area
accent = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
adraw = ImageDraw.Draw(accent)
# Soft pink heart centered above the two bunnies
hx, hy, hr = 512, 232, 34
adraw.ellipse([hx - hr - 14, hy - hr, hx + hr - 14, hy + hr], fill=(255, 134, 165, 230))
adraw.ellipse([hx - hr + 14, hy - hr, hx + hr + 14, hy + hr], fill=(255, 134, 165, 230))
adraw.polygon([(hx - hr - 10, hy + 8), (hx + hr + 10, hy + 8), (hx, hy + hr + 28)], fill=(255, 134, 165, 230))
card = Image.alpha_composite(card, accent)

# 2. Composite the rendered Blender Fondue & Fergie with a crisp cute cocoa outline + soft shadow!
bunnies = Image.open(RAW_PNG).convert("RGBA")
# Crop to non-transparent bounding box and scale nicely inside the squircle
bbox = bunnies.getbbox()
if bbox:
    bunnies = bunnies.crop(bbox)
target_w = 720
scale = target_w / bunnies.width
target_h = int(bunnies.height * scale)
if target_h > 590:
    scale = 590 / bunnies.height
    target_w = int(bunnies.width * scale)
    target_h = 590
bunnies = bunnies.resize((target_w, target_h), Image.Resampling.LANCZOS)

# Subtle dark cocoa outline around the bunnies (matches in-app Cursor-Buddy toon outline!)
alpha = bunnies.split()[3]
dilated = alpha.filter(ImageFilter.MaxFilter(11))
outline_img = Image.new("RGBA", bunnies.size, (74, 56, 50, 235))
outline_layer = Image.new("RGBA", bunnies.size, (0, 0, 0, 0))
outline_layer.paste(outline_img, (0, 0), dilated)
outlined_bunnies = Image.alpha_composite(outline_layer, bunnies)

# Ground shadow under bunnies
bshadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
bsdraw = ImageDraw.Draw(bshadow)
bx = (SIZE - target_w) // 2
by = 540 - target_h // 2 + 52
bsdraw.ellipse([bx + 45, by + target_h - 54, bx + target_w - 45, by + target_h + 10], fill=(80, 62, 56, 75))
bshadow = bshadow.filter(ImageFilter.GaussianBlur(18))
card = Image.alpha_composite(card, bshadow)

bunny_canvas = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
bunny_canvas.paste(outlined_bunnies, (bx, by), outlined_bunnies)
card = Image.alpha_composite(card, bunny_canvas)

# Subtle glossy top highlight rim on squircle border
border = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
bdraw = ImageDraw.Draw(border)
bdraw.rounded_rectangle([PAD + 4, PAD + 4, SIZE - PAD - 4, SIZE - PAD - 4], radius=192, outline=(255, 255, 255, 190), width=10)
card = Image.alpha_composite(card, border)

final_icon = Image.alpha_composite(bg, card)
final_icon.save(OUT_WEB_ICON, "PNG")
print(f"Saved web icon: {OUT_WEB_ICON}")

# 3. Export all macOS iconset PNG sizes & build .icns with iconutil
sizes = [16, 32, 128, 256, 512]
for s in sizes:
    im1 = final_icon.resize((s, s), Image.Resampling.LANCZOS)
    im1.save(os.path.join(ICONSET_DIR, f"icon_{s}x{s}.png"), "PNG")
    im2 = final_icon.resize((s * 2, s * 2), Image.Resampling.LANCZOS)
    im2.save(os.path.join(ICONSET_DIR, f"icon_{s}x{s}@2x.png"), "PNG")

subprocess.run(["iconutil", "-c", "icns", ICONSET_DIR, "-o", OUT_ICNS], check=True)
print(f"Built macOS AppIcon.icns: {OUT_ICNS}")
