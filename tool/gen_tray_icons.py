# 穿云 1.22.0：托盘图标改用新图标「瓷白山·云带」的平面字形（tool/brand/flat_glyph_*，像素对齐）做底，
# 只取字形轮廓（alpha）按状态上色，角标逻辑与 1.21.0 一致：
#   tray_icon            未连接（浅色任务栏）：景泰蓝字形
#   tray_icon_dark       未连接（深色任务栏）：浅色字形
#   tray_icon_connected  已连接：字形 + 绿色圆形角标
#   tray_icon_connecting 连接中：字形 + 琥珀色半圆角标
# 16/20/24/32/48 直接用对应尺寸的 flat_glyph（不缩放，保住像素对齐）；64/128 用单色层 mono_1024 按 48 的版式缩放。
# 用法：python3 tool/gen_tray_icons.py（仓库根目录运行，需要 Pillow 和 numpy）。png 128px，ico 含 16/20/24/32/48/64/128。
import numpy as np
from PIL import Image, ImageDraw

BRAND_DIR = 'tool/brand'
SIZES = [16, 20, 24, 32, 48, 64, 128]
FLAT = (16, 20, 24, 32, 48)
S = 8  # 角标超采样

BRAND = (0x27, 0x75, 0xB6, 255)  # 景泰蓝
LIGHT = (0xE8, 0xEC, 0xF5, 255)  # 深色任务栏上的浅色字形
GREEN = (0x0E, 0xB8, 0x3A, 255)  # 葱青（灯色）
AMBER = (0xF0, 0x9A, 0x1A, 255)  # 琥珀


def glyph_alpha(n):
    """n px 的字形 alpha。≤48 用像素对齐专版；更大尺寸按 flat_glyph_48 的版式（宽占比、底边位置）放单色层。"""
    if n in FLAT:
        return Image.open(f'{BRAND_DIR}/flat_glyph_{n}.png').convert('RGBA').getchannel('A')
    ref = Image.open(f'{BRAND_DIR}/flat_glyph_48.png').getchannel('A')
    rx0, ry0, rx1, ry1 = ref.getbbox()
    mono = Image.open(f'{BRAND_DIR}/mono_1024.png').convert('RGBA').getchannel('A')
    mono = mono.crop(mono.getbbox())
    k = n / 48
    w = round((rx1 - rx0) * k)
    h = round(w * mono.height / mono.width)
    g = mono.resize((w, h), Image.LANCZOS)
    out = Image.new('L', (n, n), 0)
    out.paste(g, (round((rx0 + rx1) / 2 * k - w / 2), round(ry1 * k) - h))
    return out


def tinted(n, color):
    img = Image.new('RGBA', (n, n), color[:3] + (0,))
    img.putalpha(glyph_alpha(n))
    return img


def badge(img, color, half=False):
    """右下角角标：先在字形上镂空一圈（角标与字形之间留缝），再画实心圆（已连接）或半圆 + 圆环（连接中）。"""
    n = img.size[0]
    big = n * S
    r = big * 0.2
    cx = cy = big - r - big * 0.01
    gap = big * 0.05
    hole = Image.new('L', (big, big), 0)
    ImageDraw.Draw(hole).ellipse([cx - r - gap, cy - r - gap, cx + r + gap, cy + r + gap], fill=255)
    hole = np.array(hole.resize((n, n), Image.BOX), np.float32) / 255
    a = np.array(img)
    a[..., 3] = np.round(a[..., 3] * (1 - hole)).astype(np.uint8)
    img = Image.fromarray(a, 'RGBA')
    dot = Image.new('RGBA', (big, big), color[:3] + (0,))
    d = ImageDraw.Draw(dot)
    if half:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=color, width=round(big * 0.06))
        d.pieslice([cx - r, cy - r, cx + r, cy + r], 90, 270, fill=color)
    else:
        d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=color)
    img.alpha_composite(dot.convert('RGBa').resize((n, n), Image.BOX).convert('RGBA'))
    return img


def save(make, name):
    frames = [make(n) for n in SIZES]
    frames[-1].save(f'assets/images/{name}.png', optimize=True)  # 128px
    frames[-1].save(f'assets/images/{name}.ico', format='ICO', sizes=[f.size for f in frames], append_images=frames[:-1])


save(lambda n: tinted(n, BRAND), 'tray_icon')
save(lambda n: tinted(n, LIGHT), 'tray_icon_dark')
save(lambda n: badge(tinted(n, BRAND), GREEN), 'tray_icon_connected')
save(lambda n: badge(tinted(n, BRAND), AMBER, half=True), 'tray_icon_connecting')
print('tray ok')
