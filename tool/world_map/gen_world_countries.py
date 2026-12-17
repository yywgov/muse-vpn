#!/usr/bin/env python3
"""穿云 1.35.0：生成首页世界地图的国家轮廓 assets/map/world_countries.bin（实心国家 + 出口国高亮）。

数据来源：Natural Earth 1:110m Admin 0 – Countries（ne_110m_admin_0_countries），公有领域（Public Domain），
https://www.naturalearthdata.com/about/terms-of-use/ ；GeoJSON 取自
https://github.com/nvkelso/natural-earth-vector/blob/master/geojson/ne_110m_admin_0_countries.geojson 。
源数据不进仓库，运行本脚本时下载（或用 --src 指定本地文件）。南极洲不收（地图北 84° 到南 60°）。

输出格式（小端）：
  4 字节 'CYWC'，1 字节版本(1)，u16 国家数 N；每个国家：2 字节 ISO 3166-1 alpha-2（ASCII，未知为 '--'），
  u16 环数 R；每个环：u16 点数 P，随后 P 对 i16（经度×100、纬度×100）。外环与洞都按原样，偶奇填充。
用法：python3 tool/world_map/gen_world_countries.py [--src ne_110m_admin_0_countries.geojson] [--out assets/map/world_countries.bin]
"""
import argparse, json, struct, urllib.request

URL = "https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_110m_admin_0_countries.geojson"


def iso2(p):
    for k in ("ISO_A2", "ISO_A2_EH", "WB_A2"):
        v = p.get(k)
        if v and v != "-99" and len(v) == 2:
            return v.upper()
    return "--"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--src")
    ap.add_argument("--out", default="assets/map/world_countries.bin")
    a = ap.parse_args()
    data = json.load(open(a.src)) if a.src else json.load(urllib.request.urlopen(URL, timeout=60))
    out = []
    for f in data["features"]:
        p = f["properties"]
        if p.get("ADMIN") == "Antarctica" or p.get("ISO_A3") == "ATA":
            continue
        g = f["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        rings = []
        for poly in polys:
            for ring in poly:
                pts = [(int(round(x * 100)), int(round(y * 100))) for x, y in ring]
                # 去掉连续重复点与闭合重复点
                ded = [pts[0]]
                for q in pts[1:]:
                    if q != ded[-1]:
                        ded.append(q)
                if len(ded) > 1 and ded[0] == ded[-1]:
                    ded.pop()
                if len(ded) >= 3:
                    rings.append(ded)
        if rings:
            out.append((iso2(p), rings))
    b = bytearray(b"CYWC") + struct.pack("<BH", 1, len(out))
    for code, rings in out:
        b += code.encode("ascii")[:2].ljust(2, b"-") + struct.pack("<H", len(rings))
        for r in rings:
            b += struct.pack("<H", len(r))
            for x, y in r:
                b += struct.pack("<hh", x, y)
    open(a.out, "wb").write(bytes(b))
    print(f"{len(out)} countries, {sum(len(r) for _, rs in out for r in rs)} points, {len(b)} bytes -> {a.out}")


main()
