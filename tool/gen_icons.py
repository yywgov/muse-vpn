# 穿云: renders launcher/splash PNGs from the icon design (design/chuanyun/app_icon.svg).
# 1.25.0: launcher mipmaps are the transparent, irregular glyph (no plate).
# 1.25.1: NO adaptive icon (no mipmap-anydpi-v26 / ic_launcher_foreground etc.): many launchers (e.g. HyperOS)
#         render an adaptive icon's transparent background as black. The transparent webp mipmaps are used as-is.
#         Do not add adaptive_icon_* config (flutter_launcher_icons) or anydpi XMLs back.
# Usage: python3 tool/gen_icons.py  (run from repo root; needs Pillow)
from PIL import Image, ImageDraw
import os

C0 = (0x3B, 0x8B, 0xFF); C1 = (0x1A, 0x4F, 0xD6)
PEAK = [(33, 66), (54, 28), (75, 66)]
CLOUD = [(18, 74), [(22, 66), (30, 64), (36, 67)], [(40, 60), (50, 58), (56, 64)],
         [(62, 58), (74, 60), (76, 67)], [(82, 64), (90, 68), (90, 74)]]

def bez(p0, c1, c2, p3, n=24):
    out = []
    for i in range(1, n + 1):
        t = i / n; u = 1 - t
        out.append((u**3*p0[0]+3*u*u*t*c1[0]+3*u*t*t*c2[0]+t**3*p3[0],
                    u**3*p0[1]+3*u*u*t*c1[1]+3*u*t*t*c2[1]+t**3*p3[1]))
    return out

def cloud_pts():
    pts = [CLOUD[0]]; cur = CLOUD[0]
    for seg in CLOUD[1:]:
        pts += bez(cur, seg[0], seg[1], seg[2]); cur = seg[2]
    return pts

def glyph(draw, s, scale=1.0, dy=7, ox=0, oy=0, color=(255, 255, 255, 255)):
    # coordinates in the 108 design box, scaled about the centre
    def tr(p):
        x, y = p[0], p[1] + dy
        x = 54 + (x - 54) * scale; y = 54 + (y - 54) * scale
        return (x * s + ox, y * s + oy)
    w = max(1, round(6 * scale * s))
    for pts in (PEAK, cloud_pts()):
        P = [tr(p) for p in pts]
        draw.line(P, fill=color, width=w, joint='curve')
        r = w / 2
        for q in (P[0], P[-1]):
            draw.ellipse([q[0]-r, q[1]-r, q[0]+r, q[1]+r], fill=color)

def gradient(size):
    img = Image.new('RGBA', (size, size))
    px = img.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            px[x, y] = tuple(round(C0[i] + (C1[i]-C0[i]) * t) for i in range(3)) + (255,)
    return img

def glyph_mask(big, scale, dy, width_units):
    """The glyph (peak + cloud strokes, round caps) as an L mask on a big x big canvas."""
    m = Image.new('L', (big, big), 0)
    d = ImageDraw.Draw(m)
    s = big / 108
    def tr(p):
        x, y = p[0], p[1] + dy
        return ((54 + (x - 54) * scale) * s, (54 + (y - 54) * scale) * s)
    r = width_units * scale * s / 2
    # stamp discs along the path (every <= 1/3 px): clean round strokes without the seams PIL's
    # wide polylines leave at the cloud's joins
    for pts in (PEAK, cloud_pts()):
        P = [tr(p) for p in pts]
        for a, b in zip(P, P[1:]):
            n = max(1, int(((b[0]-a[0])**2 + (b[1]-a[1])**2) ** 0.5 * 3))
            for i in range(n + 1):
                t = i / n; x = a[0] + (b[0]-a[0]) * t; y = a[1] + (b[1]-a[1]) * t
                d.ellipse([x-r, y-r, x+r, y+r], fill=255)
    return m

# 1.25.0（用户 2026-12-11）：图标恢复 1.21.0 的「山 + 云」字形，并改成不规则的透明底——不要蓝色底板，
# 字形本身用 1.21 的品牌渐变（#3B8BFF → #1A4FD6）着色，外圈一道白色描边（KEY 个设计单位），浅色、深色壁纸上都看得清。
# 字形（含描边）宽约占画布 84%，上下居中。
STROKE = 7.0   # 字形笔画（1.21 为 6，去掉底板后略加粗）
KEY = 2.4      # 白色描边宽（每侧）
GLYPH_SCALE = 1.22   # 字形 x 18..90 → 宽 (72 + STROKE + 2*KEY) * scale ≈ 0.84 * 108
GLYPH_DY = 3         # 字形 y 28..74 的中心 51 → 下移 3 到画布中线 54

def icon_transparent(size):
    S = 4; big = size * S
    key = glyph_mask(big, GLYPH_SCALE, GLYPH_DY, STROKE + 2 * KEY)
    body = glyph_mask(big, GLYPH_SCALE, GLYPH_DY, STROKE)
    out = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    out.paste(Image.new('RGBA', (big, big), (255, 255, 255, 255)), (0, 0), key)
    out.paste(gradient(big), (0, 0), body)
    return out.resize((size, size), Image.LANCZOS)

def icon(size, shape):
    """1.21.0 原样：渐变底板 + 白色字形（Play 512、Android 12 前的启动屏用）。"""
    S = 4; big = size * S
    img = gradient(big)
    d = ImageDraw.Draw(img)
    glyph(d, big / 108, scale=0.78, dy=3)
    mask = Image.new('L', (big, big), 0)
    md = ImageDraw.Draw(mask)
    if shape == 'round':
        md.ellipse([0, 0, big-1, big-1], fill=255)
    else:
        md.rounded_rectangle([0, 0, big-1, big-1], radius=big*0.22, fill=255)
    out = Image.new('RGBA', (big, big), (0, 0, 0, 0))
    out.paste(img, (0, 0), mask)
    return out.resize((size, size), Image.LANCZOS)

res = 'android/app/src/main/res'
for name, px in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    t = icon_transparent(px)
    t.save(f'{res}/mipmap-{name}/ic_launcher.webp', 'WEBP', lossless=True)
    t.save(f'{res}/mipmap-{name}/ic_launcher_round.webp', 'WEBP', lossless=True)
# pre-Android-12 splash: the round icon, centred by the layer-list (1.21.0 原样)
icon(288, 'round').save(f'{res}/drawable-xxxhdpi/splash.png')
icon(288, 'round').save('assets/images/source/splash.png')
# Play 512 保留满版（商店要求不透明方图）
icon(512, 'square').save('android/app/src/main/ic_launcher-playstore.png')
print('ok')

# TV banner (legacy, xhdpi 320x180): light background with the blue glyph
S = 4
b = Image.new('RGBA', (320*S, 180*S), (0xF0, 0xF3, 0xFA, 255))
glyph(ImageDraw.Draw(b), 1.3*S, scale=1.0, dy=7, ox=(160-54*1.3)*S, oy=(90-58*1.3)*S, color=(0x2F, 0x6B, 0xFF, 255))
b.resize((320, 180), Image.LANCZOS).save(f'{res}/mipmap-xhdpi/ic_banner.png')
print('banner ok')
