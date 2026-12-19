#!/usr/bin/env python3
"""穿云 1.37.0：繁体用的中文字体 MuseHeiTC（思源黑体繁中 / Noto Sans TC，SIL OFL 1.1 的子集）。

1.35.2 起繁体回退到系统字体（MuseHei 是简体子集，没有繁体字形），Windows / Android 各家系统字体的字重、字号、
行高和简体的 MuseHei 不一样，繁体界面看着比简体粗细不一、忽大忽小。改成随应用打包一个同一字体家族的繁中子集：

    python3 tool/fonts/subset_cjk_tc.py <NotoSansTC 可变字体.ttf> [输出目录=assets/fonts]

字符集 = 应用里每条中文文案的繁体结果（test/fixtures/zh_hant_golden.json 的值，tool/zh_hant/gen.py 生成）
      + ASCII 可打印字符 + Latin-1 补充 + 与 MuseHei 相同的常用排版符号。
字重 400 / 600（与 MuseHei 相同），行度量与 MuseHei 相同（上 0.88 / 下 0.12），所以繁简同字号、同字重、同行高。
新增 / 修改中文文案后：先跑 tool/zh_hant/gen.py，再跑本脚本；v1370_type_test 会提示缺哪些字。
"""
import json
import os
import pathlib
import sys

from fontTools import subset
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer

ROOT = pathlib.Path(__file__).resolve().parents[2]
WEIGHTS = {400: 'Regular', 600: 'SemiBold'}
FAMILY = 'MuseHeiTC'
PUNCT = '‐‑–—―‘’‚“”„†‡•…‰′″‹›€™←↑→↓↔⇄√∞≈≠≤≥①②③④⑤⑥⑦⑧⑨⑩·・、。〈〉《》「」『』【】〔〕〖〗〜！＂＃＄％＆＇（）＊＋，－．／：；＜＝＞？＠［＼］＾＿｀｛｜｝～￥'


def charset():
    golden = json.loads((ROOT / 'test' / 'fixtures' / 'zh_hant_golden.json').read_text(encoding='utf-8'))
    chars = set()
    for v in golden.values():
        chars |= {c for c in v if ord(c) > 0x7E}
    chars |= {chr(c) for c in range(0x20, 0x7F)}
    chars |= {chr(c) for c in range(0xA0, 0x100)}
    chars |= set(PUNCT)
    return {c for c in chars if not (0xD800 <= ord(c) <= 0xDFFF)}


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    src = sys.argv[1]
    out_dir = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else ROOT / 'assets' / 'fonts')
    cmap = TTFont(src).getBestCmap()
    keep = sorted(c for c in charset() if ord(c) in cmap)
    print(f'字符 {len(keep)} 个')
    for w, name in WEIGHTS.items():
        f = instancer.instantiateVariableFont(TTFont(src), {'wght': w}, updateFontNames=False)
        opts = subset.Options()
        opts.layout_features = ['kern', 'locl', 'ccmp', 'liga', 'calt', 'palt', 'halt', 'vert']
        opts.hinting = False
        opts.drop_tables += ['vhea', 'vmtx', 'BASE', 'STAT', 'DSIG']
        opts.name_IDs = ['*']
        opts.name_languages = ['*']
        opts.notdef_outline = True
        opts.glyph_names = False
        s = subset.Subsetter(opts)
        s.populate(text=''.join(keep))
        s.subset(f)
        # 族名 MuseHeiTC（OFL 保留字体名不用于修改版）
        for rec in f['name'].names:
            if rec.nameID in (1, 16):
                rec.string = FAMILY
            elif rec.nameID in (2, 17):
                rec.string = name
            elif rec.nameID == 4:
                rec.string = f'{FAMILY} {name}'
            elif rec.nameID == 6:
                rec.string = f'{FAMILY}-{name}'
            elif rec.nameID == 3:
                rec.string = f'{FAMILY}-{name};chuanyun-subset'
        f['OS/2'].usWeightClass = w
        f['hhea'].ascent, f['hhea'].descent, f['hhea'].lineGap = 880, -120, 0
        for k, v in (('sTypoAscender', 880), ('sTypoDescender', -120), ('sTypoLineGap', 0), ('usWinAscent', 880), ('usWinDescent', 120)):
            setattr(f['OS/2'], k, v)
        f['OS/2'].fsSelection |= 128
        path = out_dir / f'{FAMILY}-{name}.ttf'
        f.save(path)
        print(path.name, os.path.getsize(path))
    (ROOT / 'tool' / 'fonts' / 'museheitc_chars.txt').write_text(''.join(keep), encoding='utf-8')


if __name__ == '__main__':
    main()
