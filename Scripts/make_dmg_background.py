import math
import os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT_DIR = "/Users/porschecaa/.gemini/antigravity/scratch/FondueAndFergie"
RAW_BUNNIES = os.path.join(ROOT_DIR, "build", "icon_tmp", "bunnies_raw.png")
OUT_1X = os.path.join(ROOT_DIR, "Resources", "dmg_bg.png")
OUT_2X = os.path.join(ROOT_DIR, "Resources", "dmg_bg@2x.png")

# Window point size: 660 x 420 -> render at 2x (1320 x 840) for crisp Retina sharpness!
W, H = 1320, 840


def load_thai_font(size, bold=False):
    candidates = [
        "/System/Library/Fonts/Supplemental/SukhumvitSet.ttc",
        "/System/Library/Fonts/Thonburi.ttc",
        "/System/Library/Fonts/Helvetica.ttc",
    ]
    for path in candidates:
        if os.path.exists(path):
            # SukhumvitSet.ttc indices: 0=Thin, 1=Light, 2=Text, 3=Medium, 4=SemiBold, 5=Bold
            try:
                if "SukhumvitSet" in path:
                    idx = 5 if bold else 3
                elif "Thonburi" in path:
                    idx = 1 if bold else 0
                else:
                    idx = 0
                return ImageFont.truetype(path, size=size, index=idx)
            except Exception:
                try:
                    return ImageFont.truetype(path, size=size)
                except Exception:
                    pass
    return ImageFont.load_default()


# 1. Dreamy pastel gradient background (computed analytically — zero muddy alpha blur!)
img = Image.new("RGBA", (W, H), (255, 248, 242, 255))
px = img.load()
for y in range(H):
    ty = y / (H - 1)
    for x in range(W):
        tx = x / (W - 1)
        # Soft pastel blush-peach on left -> warm cream center -> pastel baby-sky on right
        r = 255 - int(22 * tx) - int(6 * ty)
        g = 235 + int(11 * tx) + int(6 * (1 - abs(tx - 0.5) * 2))
        b = 240 + int(15 * tx) - int(4 * ty)
        px[x, y] = (min(255, max(0, r)), min(255, max(0, g)), min(255, max(0, b)), 255)

# 2. Inner rounded cream card with cute cocoa outline
card = Image.new("RGBA", (W, H), (0, 0, 0, 0))
cdraw = ImageDraw.Draw(card)

# Soft drop shadow under inner card
shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
sdraw = ImageDraw.Draw(shadow)
sdraw.rounded_rectangle([44, 42, W - 44, H - 30], radius=50, fill=(130, 96, 86, 38))
shadow = shadow.filter(ImageFilter.GaussianBlur(16))
img = Image.alpha_composite(img, shadow)

cdraw.rounded_rectangle(
    [44, 34, W - 44, H - 38],
    radius=50,
    fill=(255, 252, 248, 246),
    outline=(74, 56, 50, 195),
    width=5,
)

# Two cute pastel pedestals centered cleanly around icon coordinates:
# Left icon (FondueAndFergie.app) at (185, 222) -> 2x: (370, 444)
# Right icon (Applications)       at (475, 222) -> 2x: (950, 444)
LEFT_X, RIGHT_X, ICON_Y = 370, 950, 444
SLOT_W, SLOT_H = 152, 158

cdraw.rounded_rectangle(
    [LEFT_X - SLOT_W, ICON_Y - SLOT_H + 14, LEFT_X + SLOT_W, ICON_Y + SLOT_H + 22],
    radius=44,
    fill=(255, 239, 244, 245),
    outline=(244, 154, 178, 210),
    width=4,
)

cdraw.rounded_rectangle(
    [RIGHT_X - SLOT_W, ICON_Y - SLOT_H + 14, RIGHT_X + SLOT_W, ICON_Y + SLOT_H + 22],
    radius=44,
    fill=(235, 246, 255, 245),
    outline=(138, 192, 232, 210),
    width=4,
)

img = Image.alpha_composite(img, card)

# 3. Cute curved pink arrow + floating heart + tiny pastel flowers!
deco = Image.new("RGBA", (W, H), (0, 0, 0, 0))
ddraw = ImageDraw.Draw(deco)

mid_y = ICON_Y + 4
pts = []
for i in range(30):
    t = i / 29.0
    ax = 564 + t * 176
    ay = mid_y - math.sin(t * math.pi) * 28
    pts.append((ax, ay))

ddraw.line(pts, fill=(74, 56, 50, 225), width=22, joint="curve")
ddraw.line(pts, fill=(255, 146, 176, 255), width=14, joint="curve")

tip_x, tip_y = 758, mid_y - 2
ddraw.polygon([(tip_x + 10, tip_y), (tip_x - 38, tip_y - 34), (tip_x - 32, tip_y + 34)], fill=(74, 56, 50, 225))
ddraw.polygon([(tip_x + 1, tip_y), (tip_x - 31, tip_y - 24), (tip_x - 26, tip_y + 24)], fill=(255, 146, 176, 255))

# Floating pastel heart above the arrow
def draw_heart(dr, cx, cy, r, fill, outline=None):
    dr.ellipse([cx - r - r * 0.45, cy - r, cx + r - r * 0.45, cy + r], fill=fill)
    dr.ellipse([cx - r + r * 0.45, cy - r, cx + r + r * 0.45, cy + r], fill=fill)
    dr.polygon([(cx - r * 1.38, cy + r * 0.25), (cx + r * 1.38, cy + r * 0.25), (cx, cy + r * 1.65)], fill=fill)

draw_heart(ddraw, 660, mid_y - 76, 16, (255, 138, 170, 245))

# Cute 4-point sparkles & soft dots near the header
def draw_sparkle(dr, cx, cy, r, fill):
    pts_s = [
        (cx, cy - r), (cx + r * 0.28, cy - r * 0.28),
        (cx + r, cy), (cx + r * 0.28, cy + r * 0.28),
        (cx, cy + r), (cx - r * 0.28, cy + r * 0.28),
        (cx - r, cy), (cx - r * 0.28, cy - r * 0.28),
    ]
    dr.polygon(pts_s, fill=fill)

draw_sparkle(ddraw, 134, 118, 22, (255, 168, 194, 230))
draw_sparkle(ddraw, 172, 164, 12, (255, 208, 114, 240))
draw_sparkle(ddraw, 1184, 118, 22, (148, 206, 250, 230))
draw_sparkle(ddraw, 1144, 164, 12, (255, 168, 194, 230))

# Little pastel meadow dots
for cx, cy, r, col in [
    (112, 690, 9, (255, 212, 136, 190)),
    (1208, 692, 9, (166, 222, 186, 200)),
]:
    ddraw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col)

img = Image.alpha_composite(img, deco)

# 4. Crisp modern rounded Thai typography (Sukhumvit Set)
draw = ImageDraw.Draw(img)
title_font = load_thai_font(56, bold=True)
sub_font = load_thai_font(29, bold=False)
tip_font = load_thai_font(22, bold=False)

title = "ฟองดู & เฟอกี้"
tb = draw.textbbox((0, 0), title, font=title_font)
tw = tb[2] - tb[0]
# Soft pink highlighter underline behind title (matches website!)
hl_y = 144
draw.rounded_rectangle([(W - tw) // 2 - 10, hl_y - 18, (W + tw) // 2 + 10, hl_y + 4], radius=10, fill=(255, 209, 222, 220))
draw.text(((W - tw) // 2, 74), title, font=title_font, fill=(67, 50, 44, 255))

subtitle = "ลากน้องไปวางในโฟลเดอร์ Applications เพื่อเริ่มเล่น"
sb = draw.textbbox((0, 0), subtitle, font=sub_font)
sw = sb[2] - sb[0]
draw.text(((W - sw) // 2, 166), subtitle, font=sub_font, fill=(117, 95, 87, 255))

# Clean pill bar at bottom (proper radius = half height!)
tip_text = "เปิดครั้งแรกถ้า Mac เตือน: System Settings  >  Privacy & Security  >  Open Anyway"
tipb = draw.textbbox((0, 0), tip_text, font=tip_font)
tipw = tipb[2] - tipb[0]
tiph = tipb[3] - tipb[1]
pad_x, pad_y = 32, 15
pill_h = tiph + pad_y * 2
px0 = (W - tipw) // 2 - pad_x
py0 = H - 122
draw.rounded_rectangle(
    [px0, py0, px0 + tipw + pad_x * 2, py0 + pill_h],
    radius=pill_h // 2,
    fill=(255, 242, 226, 255),
    outline=(74, 56, 50, 95),
    width=3,
)
draw.text(((W - tipw) // 2, py0 + pad_y - 4), tip_text, font=tip_font, fill=(108, 86, 78, 255))

img_rgb = img.convert("RGB")
img_rgb.save(OUT_2X, "PNG")
img_1x = img_rgb.resize((W // 2, H // 2), Image.Resampling.LANCZOS)
img_1x.save(OUT_1X, "PNG")
print("Regenerated DMG backgrounds cleanly!")
