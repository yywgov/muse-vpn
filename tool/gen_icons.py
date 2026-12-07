# 穿云 1.22.0：App 图标「瓷白山·云带」（3D）→ Android 启动器 / 启动页 + Windows app_icon.ico。
# 源图在 tool/brand/（由 3D 渲染管线产出，本脚本只做裁切、缩放、合成，不重新渲染）：
#   full_1024.png        景泰蓝底板 #3D8CCB→#1E5E97（圆角 22.37%）+ 3D 字形 + 底板投影
#   fg_1024.png          自适应图标前景（108dp 画布，字形在 33dp 安全圆内）
#   mono_1024.png        自适应图标单色层（Android 13+ 主题图标）
#   flat_{16..48}.png    像素对齐的平面版（带底板），Windows 小尺寸用
#   master_1024.png      字形母版（透明底，云带已压暗 4%），仅存档
# 用法：python3 tool/gen_icons.py（仓库根目录运行，需要 Pillow 和 numpy）
import os
import numpy as np
from PIL import Image, ImageDraw

BRAND = 'tool/brand'
RES = 'android/app/src/main/res'
PLATE_TOP = (0x3D, 0x8C, 0xCB)
PLATE_BOTTOM = (0x1E, 0x5E, 0x97)


def load(name):
    return Image.open(f'{BRAND}/{name}').convert('RGBA')


def premul_resize(im, size):
    """在预乘 alpha 下缩放，杜绝深色 / 彩色描边；alpha 很小的像素去饱和，避免反预乘的取整误差变成纯色。"""
    out = im.convert('RGBa').resize(size, Image.LANCZOS).convert('RGBA')
    a = np.array(out)
    lo = a[..., 3] < 16
    a[lo, :3] = a[lo, :3].mean(-1, keepdims=True).astype(np.uint8)
    return Image.fromarray(a, 'RGBA')


def gradient(n):
    """与 3D 管线的底板同一渐变：左上 → 右下 #3D8CCB→#1E5E97，上半部一层白 8% → 0 的釉面高光。"""
    y, x = np.mgrid[0:n, 0:n] / (n - 1)
    t = (x + y) / 2
    a = np.zeros((n, n, 4), np.float32)
    for i in range(3):
        a[..., i] = PLATE_TOP[i] + (PLATE_BOTTOM[i] - PLATE_TOP[i]) * t
    hl = np.clip(1 - y / 0.55, 0, 1) ** 1.6 * 0.08
    a[..., :3] = a[..., :3] * (1 - hl[..., None]) + 255 * hl[..., None]
    a[..., 3] = 255
    return Image.fromarray(np.clip(a + 0.5, 0, 255).astype(np.uint8), 'RGBA')


def circle_mask(n, ss=4):
    big = Image.new('L', (n * ss, n * ss), 0)
    ImageDraw.Draw(big).ellipse([0, 0, n * ss - 1, n * ss - 1], fill=255)
    return big.resize((n, n), Image.BOX)


full = load('full_1024.png')
N = full.width
# 满版方图：完整图叠在同一渐变上，圆角外的透明角被底色补满（Play 商店图标要求满版，由商店统一加遮罩）
square = gradient(N)
square.alpha_composite(full)
# 圆形：满版方图裁成圆（圆完全落在圆角方形以内，字形离圆边留 ≥10%）
round_ = square.copy()
round_.putalpha(circle_mask(N))

# ---------------- Android ----------------
# 旧版启动器（Android 7.1 及以下 / 不认自适应图标的桌面）：方圆角 = 完整图，圆形 = 圆裁切
for dpi, px in [('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)]:
    premul_resize(full, (px, px)).save(f'{RES}/mipmap-{dpi}/ic_launcher.webp', 'WEBP', lossless=True)
    premul_resize(round_, (px, px)).save(f'{RES}/mipmap-{dpi}/ic_launcher_round.webp', 'WEBP', lossless=True)

# 自适应图标（API 26+）：前景 / 单色层为位图（108dp），背景是 drawable/ic_launcher_background.xml 的矢量渐变
fg = load('fg_1024.png')
mono = load('mono_1024.png')
for dpi, px in [('mdpi', 108), ('hdpi', 162), ('xhdpi', 216), ('xxhdpi', 324), ('xxxhdpi', 432)]:
    os.makedirs(f'{RES}/drawable-{dpi}', exist_ok=True)
    premul_resize(fg, (px, px)).save(f'{RES}/drawable-{dpi}/ic_launcher_foreground.png', optimize=True)
    premul_resize(mono, (px, px)).save(f'{RES}/drawable-{dpi}/ic_launcher_monochrome.png', optimize=True)

# Android 12 以下的启动页（launch_background.xml 居中放 @drawable/splash）：圆形图标
premul_resize(round_, (288, 288)).save(f'{RES}/drawable-xxxhdpi/splash.png', optimize=True)
# Play 商店 512：满版方图
premul_resize(square, (512, 512)).convert('RGB').save('android/app/src/main/ic_launcher-playstore.png', optimize=True)
# 1.22.0：不再生成旧的 TV 横幅图（xhdpi 320×180，没有任何地方引用）
print('android ok')

# ---------------- Windows ----------------
# app_icon.ico：16/20/24/32/48 用像素对齐的平面版，64/128/256 用 3D 完整图
frames = [load(f'flat_{n}.png') for n in (16, 20, 24, 32, 48)]
frames += [premul_resize(full, (n, n)) for n in (64, 128, 256)]
big = frames[-1]
big.save('windows/runner/resources/app_icon.ico', format='ICO',
         sizes=[f.size for f in frames], append_images=frames[:-1])
print('windows ok')
