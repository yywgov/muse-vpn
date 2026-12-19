# 穿云 1.36.0 - macOS 图标：与 Android / Windows 同一张 1.25 图标（透明不规则「山 + 云」字形，
# 品牌渐变 + 白色描边，见 tool/gen_icons.py 的 icon_transparent），生成
#   macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_{16..1024}.png（Xcode 编进 AppIcon.icns）
#   macos/packaging/AppIcon.icns（DMG 卷图标；PNG 条目的 icns，自己拼，不依赖 iconutil）
#   assets/images/tray_icon_mac.png（菜单栏未连接时的模板图：纯黑字形 + 透明，系统按深浅色自动反色）
# Usage: python3 tool/gen_mac_icons.py  (run from repo root; needs Pillow)
import io
import os
import struct

src = open(os.path.join(os.path.dirname(__file__), 'gen_icons.py'), encoding='utf-8').read()
exec(src[:src.index("res = 'android")])  # 只取绘制函数，不重写 Android 资源

out = 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
os.makedirs(out, exist_ok=True)
pngs = {}
for px in (16, 32, 64, 128, 256, 512, 1024):
    im = icon_transparent(px)  # noqa: F821  (from gen_icons.py)
    im.save(f'{out}/app_icon_{px}.png')
    b = io.BytesIO(); im.save(b, 'PNG'); pngs[px] = b.getvalue()

# icns: 'icns' + total length, then (type, length, png) entries
entries = [('icp4', 16), ('icp5', 32), ('icp6', 64), ('ic07', 128), ('ic08', 256), ('ic09', 512), ('ic10', 1024),
           ('ic11', 32), ('ic12', 64), ('ic13', 256), ('ic14', 512)]
body = b''.join(t.encode() + struct.pack('>I', 8 + len(pngs[px])) + pngs[px] for t, px in entries)
os.makedirs('macos/packaging', exist_ok=True)
with open('macos/packaging/AppIcon.icns', 'wb') as f:
    f.write(b'icns' + struct.pack('>I', 8 + len(body)) + body)

# 菜单栏模板图（44 px = 22 pt @2x）：只用字形形状，黑色
S = 44
m = glyph_mask(S * 4, GLYPH_SCALE, GLYPH_DY, STROKE + 1.0)  # noqa: F821
t = Image.new('RGBA', (S * 4, S * 4), (0, 0, 0, 0))  # noqa: F821
t.paste(Image.new('RGBA', (S * 4, S * 4), (0, 0, 0, 255)), (0, 0), m)  # noqa: F821
t.resize((S, S), Image.LANCZOS).save('assets/images/tray_icon_mac.png')  # noqa: F821
print('mac icons ok')
