#!/usr/bin/env python3
"""Génère l'icône « version ambre » : PNG Play Store 512×512, icônes
adaptatives (fond + premier plan) et icônes launcher de toutes densités.
Usage : python3 tools/generate_icons.py (nécessite Pillow)."""
import math
from pathlib import Path
from PIL import Image, ImageDraw

BG = (0x14, 0x16, 0x17)      # AppColors.background
AMBER = (0xFF, 0xB2, 0x3E)   # AppColors.hunter
RED = (0xFF, 0x5A, 0x48)     # AppColors.circle
SS = 4                       # suréchantillonnage

RES = Path(__file__).resolve().parent.parent / 'android/app/src/main/res'
PLAY = Path(__file__).resolve().parent.parent / 'docs/play-store'


def render(size, k, background=True):
    """k = rayon du dessin, en fraction du côté. Fond opaque ou transparent."""
    s = size * SS
    img = Image.new('RGBA', (s, s), BG + (255,) if background else (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    c = s / 2
    R = k * s

    def ring(r, w, col):
        d.ellipse([c - r - w / 2, c - r - w / 2, c + r + w / 2, c + r + w / 2], fill=col)
        r2 = r - w / 2
        hole = BG + (255,) if background else (0, 0, 0, 0)
        # Évide l'anneau (le fond uni permet de repeindre ; sinon on efface)
        mask = Image.new('L', (s, s), 0)
        ImageDraw.Draw(mask).ellipse([c - r2, c - r2, c + r2, c + r2], fill=255)
        img.paste(Image.new('RGBA', (s, s), hole), (0, 0), mask)

    # Cercle du fugitif en pointillés (16 tirets)
    n, w = 16, 0.075 * R
    for i in range(n):
        a0 = 360 / n * i - 90 + 3
        a1 = a0 + 360 / n - 6
        pts = []
        for r_, aa in ((R + w / 2, (a0, a1)), (R - w / 2, (a1, a0))):
            steps = 8
            for j in range(steps + 1):
                a = math.radians(aa[0] + (aa[1] - aa[0]) * j / steps)
                pts.append((c + r_ * math.cos(a), c + r_ * math.sin(a)))
        d.polygon(pts, fill=AMBER)
    # Anneau ambre intérieur
    ring(0.55 * R, 0.09 * R, AMBER + (255,))
    # Quatre traits de réticule
    tw = round(0.085 * R)
    for ang in (0, 90, 180, 270):
        dx, dy = math.cos(math.radians(ang)), math.sin(math.radians(ang))
        d.line([c + dx * 0.72 * R, c + dy * 0.72 * R, c + dx * 0.88 * R, c + dy * 0.88 * R],
               fill=RED, width=tw)
    # Point central rouge
    r = 0.16 * R
    d.ellipse([c - r, c - r, c + r, c + r], fill=RED)
    return img.resize((size, size), Image.LANCZOS)


def save(img, path, flatten=False):
    path.parent.mkdir(parents=True, exist_ok=True)
    if flatten:
        img = img.convert('RGB')
    img.save(path, optimize=True)


# Play Store : plein cadre, sans transparence, coins carrés
save(render(512, 0.40), PLAY / 'icone-512.png', flatten=True)

dens = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
for name, f in dens.items():
    # Icône launcher classique (48 dp)
    save(render(round(48 * f), 0.40), RES / f'mipmap-{name}/ic_launcher.png', flatten=True)
    # Premier plan adaptatif (108 dp) : dessin dans la zone sûre (rayon 33 dp)
    save(render(round(108 * f), 0.29 * 1, background=False),
         RES / f'mipmap-{name}/ic_launcher_foreground.png')

(RES / 'values/ic_launcher_background.xml').write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#141617</color>\n</resources>\n')
(RES / 'mipmap-anydpi-v26').mkdir(exist_ok=True)
(RES / 'mipmap-anydpi-v26/ic_launcher.xml').write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    '</adaptive-icon>\n')
