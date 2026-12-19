# Third-party notices

穿云 is licensed under the GNU General Public License v3.0.

## Interface design (1.6.0)

Parts of the 1.6.0 interface design rules (surface levels, seeded colour scheme rules,
superellipse corner scale, type ladder, motion constants, snapping sheets, dashboard and
node-group layouts) are adapted from FlClash — https://github.com/chen08209/FlClash —
Copyright (C) chen08209, licensed under GPL-3.0. Files containing adapted code say so in
their header.

## Original upstream

This client is derived from Hiddify — https://github.com/hiddify/hiddify-app — GPL-3.0.

## Font (1.18.0)

The bundled Latin / digits face `assets/fonts/MuseSans-*.ttf` is Inter —
https://github.com/rsms/inter — Copyright 2020 The Inter Project Authors, licensed under the
SIL Open Font License 1.1 (full text in `assets/fonts/OFL-Inter.txt`, also shipped in the app).
It is a Modified Version: static weights 400/500/600/700 instanced from the variable font and
subset to Latin, digits and common symbols. Chinese text uses the system font.

## 中文字体（1.19.2 / 1.37.0）

- 简体 `assets/fonts/MuseHei-*.ttf`：思源黑体 / Noto Sans SC（https://github.com/notofonts/noto-cjk），
  Copyright 2014-2021 Adobe, SIL Open Font License 1.1（全文 `assets/fonts/OFL-NotoSansSC.txt`，随应用打包）。
  修改版：GB2312 + 应用用到的字的子集，400 / 600 两个字重，按 OFL 要求改名 MuseHei（tool/fonts/subset_cjk.py）。
- 繁体 `assets/fonts/MuseHeiTC-*.ttf`（1.37.0 起）：思源黑體 / Noto Sans TC（https://github.com/notofonts/noto-cjk），
  Copyright 2014-2021 Adobe, SIL Open Font License 1.1（全文 `assets/fonts/OFL-NotoSansTC.txt`，随应用打包）。
  修改版：应用繁体文案用到的字 + Latin-1 + 常用标点的子集，400 / 600 两个字重，行度量与 MuseHei 相同，
  按 OFL 要求改名 MuseHeiTC（tool/fonts/subset_cjk_tc.py）。

## Natural Earth（1.19.0 路由弧线图底图）

assets/map/world_dots.bin 由 tool/world_dots/gen_world_dots.py 从 Natural Earth 1:110m Land（ne_110m_land）生成。Natural Earth 数据为公有领域（Public Domain），见 https://www.naturalearthdata.com/about/terms-of-use/ 。
