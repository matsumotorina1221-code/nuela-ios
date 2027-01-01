"""Run with Python 3 and Pillow."""
from math import cos, sin, tau
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

target = Path(__file__).resolve().parents[1] / "NuelaApp/Assets.xcassets/AppIcon.appiconset"
target.mkdir(parents=True, exist_ok=True)
scale = 4
size = 1024 * scale
icon = Image.new("RGB", (size, size), "#3A3B39")
draw = ImageDraw.Draw(icon)
font = ImageFont.truetype("/usr/share/fonts/truetype/noto/NotoSerif-Italic.ttf", 1060 * scale)
draw.text((437 * scale, 465 * scale), "n", anchor="mm", font=font, fill="#FBFAF7")
points = []
for i in range(512):
    t = tau * i / 512
    points.append(((797 + 143 * cos(t)**3) * scale, (225 + 151 * sin(t)**3) * scale))
draw.polygon(points, fill="#D8A7A0")
icon.resize((1024, 1024), Image.Resampling.LANCZOS).save(target / "icon-1024.png")
