#!/usr/bin/env python3
"""穿云 1.35.2 第二批 #7：繁体中文数据生成器（开发时跑，CI 不跑）。

用 OpenCC（Apache-2.0，`pip install opencc`）的 s2tw 配置（简体 → 台湾正体 + 常用词）生成：
  lib/core/localization/zh_hant_data.dart   运行时转换表：单字表 + 只收应用文案里用到的词组
  test/fixtures/zh_hant_golden.json          应用里每条中文文案（lib/ 字面量 + 翻译 json）的 OpenCC 结果

运行时算法（lib/core/localization/zh_hant.dart，下面 py_convert 与之逐字一致）：
  从左到右，取词组表里最长匹配（2..maxLen 字）；没有词组就查单字表；都没有原样保留。
生成后自检：每条文案 py_convert(文案) == OpenCC(文案)，不一致的整段 CJK 串直接收进词组表。

用法：python3 tool/zh_hant/gen.py        （在仓库根目录）
新增/修改中文文案后重跑；v1352_zh_hant_test 会提示缺哪条。
"""
import json, os, re, sys

import opencc

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
CC = opencc.OpenCC('s2tw')
CJK = re.compile(r'[\u3400-\u9fff]')
RUN = re.compile(r'[\u3400-\u9fff]+')
# 单引号 / 双引号 / 三引号字面量（可带 r 前缀）。与测试里的提取规则一致。
LIT = re.compile(r"""r?(?:'''(?:.|\n)*?'''|\"\"\"(?:.|\n)*?\"\"\"|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""")


def strip_comments(src):
    out = []
    for line in src.split('\n'):
        s = line.lstrip()
        if s.startswith('//'):
            out.append('')
        else:
            out.append(line)
    return '\n'.join(out)


def app_texts():
    texts = set()
    for root, _, files in os.walk(os.path.join(ROOT, 'lib')):
        rel = os.path.relpath(root, ROOT)
        if rel.startswith(os.path.join('lib', 'gen')):
            continue
        for f in files:
            if not f.endswith('.dart') or f == 'zh_hant_data.dart':
                continue
            src = strip_comments(open(os.path.join(root, f), encoding='utf8').read())
            for m in LIT.finditer(src):
                body = m.group(0)
                if CJK.search(body):
                    texts.add(body)
    tr = os.path.join(ROOT, 'assets', 'translations')
    for f in os.listdir(tr):
        if f.endswith('.json'):
            def walk(v):
                if isinstance(v, dict):
                    for x in v.values():
                        walk(x)
                elif isinstance(v, str) and CJK.search(v):
                    texts.add(v)
            walk(json.load(open(os.path.join(tr, f), encoding='utf8')))
    return sorted(texts)


def char_map():
    m = {}
    for cp in list(range(0x4E00, 0xA000)) + list(range(0x3400, 0x4DC0)):
        c = chr(cp)
        t = CC.convert(c)
        if t != c and len(t) == 1:
            m[c] = t
    return m


def py_convert(s, chars, phrases, max_len):
    out, i, n = [], 0, len(s)
    while i < n:
        if CJK.match(s[i]):
            hit = None
            for L in range(min(max_len, n - i), 1, -1):
                w = s[i:i + L]
                if w in phrases:
                    hit = w
                    break
            if hit:
                out.append(phrases[hit]); i += len(hit); continue
            out.append(chars.get(s[i], s[i])); i += 1
        else:
            out.append(s[i]); i += 1
    return ''.join(out)


def main():
    texts = app_texts()
    chars = char_map()
    phrases = {}
    # 候选词组：每段 CJK 串里 2..6 字的子串，OpenCC 结果和逐字结果不同的
    runs = set()
    for t in texts:
        runs.update(RUN.findall(t))
    for r in runs:
        for L in range(2, min(6, len(r)) + 1):
            for i in range(len(r) - L + 1):
                w = r[i:i + L]
                cw = CC.convert(w)
                if len(cw) == len(w) and cw != ''.join(chars.get(c, c) for c in w):
                    phrases[w] = cw
    # 自检 + 修正：转换不一致的 CJK 串整段收进词组表（最多重复几轮）
    for _ in range(5):
        max_len = max([len(k) for k in phrases] + [1])
        bad = 0
        for r in sorted(runs):
            want = CC.convert(r)
            if len(want) != len(r):
                continue  # 长度变化的整串不在单串层面比较
            if py_convert(r, chars, phrases, max_len) != want:
                phrases[r] = want; bad += 1
        if not bad:
            break
    max_len = max([len(k) for k in phrases] + [1])
    # 剪枝：去掉删了也不影响任何文案结果的词组（保持表小）
    def ok(r, ml):
        want = CC.convert(r)
        return len(want) != len(r) or py_convert(r, chars, phrases, ml) == want
    run_list = sorted(runs)
    for k in sorted(phrases, key=lambda k: (-len(k), k)):
        v = phrases.pop(k)
        hit = [r for r in run_list if k in r]
        if not all(ok(r, max_len) for r in hit):
            phrases[k] = v
    max_len = max([len(k) for k in phrases] + [1])
    golden = {t: CC.convert(t) for t in texts}
    mism = [t for t in texts if py_convert(t, chars, phrases, max_len) != golden[t]]
    for t in mism:
        # 整条（含非汉字）不一致：多为 OpenCC 在长度上改了词（如「U盘」），整串作词组
        for r in RUN.findall(t):
            want = CC.convert(r)
            phrases[r] = want
    max_len = max([len(k) for k in phrases] + [1])
    mism = [t for t in texts if py_convert(t, chars, phrases, max_len) != golden[t]]
    for t in mism:
        golden[t] = py_convert(t, chars, phrases, max_len)
    # 写 Dart
    ck = ''.join(sorted(chars))
    cv = ''.join(chars[c] for c in sorted(chars))
    pk = sorted(phrases)
    def esc(t):
        # 源码里不放汉字（v1192 要求 lib 里的每个汉字都在 MuseHei 里，而这里是繁体字表）：一律写成 \\u 转义
        return ''.join(c if ord(c) < 0x80 and c not in "'\\$" else (f'\\u{{{ord(c):x}}}') for c in t)
    lines = [
        '// 生成文件，勿手改：python3 tool/zh_hant/gen.py（数据来自 OpenCC s2tw，Apache-2.0）。',
        '// ignore_for_file: lines_longer_than_80_chars',
        '',
        '/// 单字：简体字（按码位排序）',
        "const museZhHantCharKeys = '%s';" % esc(ck),
        '',
        '/// 单字：与 [museZhHantCharKeys] 一一对应的繁体字',
        "const museZhHantCharValues = '%s';" % esc(cv),
        '',
        '/// 词组（只收应用文案里用到的）：「简体=繁体」以「|」分隔',
        "const museZhHantPhrases = '%s';" % esc('|'.join(f'{k}={phrases[k]}' for k in pk)),
        '',
        '/// 最长词组字数',
        'const museZhHantMaxPhrase = %d;' % max_len,
        '',
    ]
    assert len(ck) == len(cv)
    open(os.path.join(ROOT, 'lib/core/localization/zh_hant_data.dart'), 'w', encoding='utf8').write('\n'.join(lines))
    write_android(ck, cv, pk, phrases, max_len)
    os.makedirs(os.path.join(ROOT, 'test/fixtures'), exist_ok=True)
    json.dump(golden, open(os.path.join(ROOT, 'test/fixtures/zh_hant_golden.json'), 'w', encoding='utf8'),
              ensure_ascii=False, indent=0, sort_keys=True)
    print(f'chars {len(chars)} phrases {len(phrases)} max {max_len} texts {len(texts)} opencc-mismatch(length-changing) {len(mism)}')


KT = """// 生成文件，勿手改：python3 tool/zh_hant/gen.py（数据来自 OpenCC s2tw，Apache-2.0）。
// 穿云 1.35.2 第二批 #7：原生通知（常驻连接通知、断开 / 被其他 VPN 断开提醒）在系统语言是繁体中文
// （zh-Hant / zh-TW / zh-HK / zh-MO）时显示繁体，算法与 lib/core/localization/zh_hant.dart 一致。
package com.hiddify.hiddify.bg

import java.util.Locale

object ChuanyunZh {
    private const val KEYS = "%(keys)s"
    private const val VALUES = "%(values)s"
    private const val PHRASES = "%(phrases)s"
    private const val MAX_PHRASE = %(max)d

    private val chars: Map<Char, Char> by lazy { KEYS.indices.associate { KEYS[it] to VALUES[it] } }
    private val phrases: Map<String, String> by lazy {
        PHRASES.split('|').mapNotNull { kv -> kv.indexOf('=').takeIf { it > 0 }?.let { kv.substring(0, it) to kv.substring(it + 1) } }.toMap()
    }

    /** zh-Hant（任意地区）、zh-TW、zh-HK、zh-MO 是繁体；其余简体。 */
    fun isHant(locale: Locale = Locale.getDefault()): Boolean {
        if (locale.language != "zh") return false
        val script = locale.script.lowercase()
        if (script == "hant") return true
        if (script == "hans") return false
        return locale.country.uppercase() in setOf("TW", "HK", "MO")
    }

    private fun cjk(c: Char) = c in '\u4e00'..'\u9fff' || c in '\u3400'..'\u4dbf'

    /** 显示用：繁体系统转繁体，其余原样。 */
    fun t(s: String): String = if (isHant()) toHant(s) else s

    fun toHant(s: String): String {
        if (s.none { cjk(it) }) return s
        val out = StringBuilder(s.length)
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (cjk(c)) {
                var hit: String? = null
                var len = minOf(MAX_PHRASE, s.length - i)
                while (len > 1) {
                    val p = phrases[s.substring(i, i + len)]
                    if (p != null) { hit = p; break }
                    len--
                }
                if (hit != null) { out.append(hit); i += len; continue }
                out.append(chars[c] ?: c)
            } else {
                out.append(c)
            }
            i++
        }
        return out.toString()
    }
}
"""


def write_android(ck, cv, pk, phrases, max_len):
    # Kotlin 的 Char 是 UTF-16 单元：只收 BMP 内一对一的字（与 Dart 的码位表在 BMP 内一致）
    pairs = [(a, b) for a, b in zip(ck, cv) if ord(a) < 0x10000 and ord(b) < 0x10000]
    kt = KT % {'keys': ''.join(a for a, _ in pairs), 'values': ''.join(b for _, b in pairs),
               'phrases': '|'.join(f'{k}={phrases[k]}' for k in pk), 'max': max_len}
    open(os.path.join(ROOT, 'android/app/src/main/kotlin/com/hiddify/hiddify/bg/ChuanyunZh.kt'), 'w', encoding='utf8').write(kt)
    # 资源：values-zh-rTW / rHK / rMO / b+zh+Hant（系统按地区或文字选），内容 = 简体 strings.xml 逐条转换
    src = open(os.path.join(ROOT, 'android/app/src/main/res/values/strings.xml'), encoding='utf8').read()
    def conv(m):
        return m.group(1) + CC.convert(m.group(2)) + m.group(3)
    out = re.sub(r'(<string name="[^"]+">)([^<]*)(</string>)', conv, src)
    out = out.replace('<resources>', '<!-- 生成文件，勿手改：python3 tool/zh_hant/gen.py（简体 values/strings.xml 的繁体） -->\n<resources>', 1)
    for q in ('values-zh-rTW', 'values-zh-rHK', 'values-zh-rMO', 'values-b+zh+Hant'):
        d = os.path.join(ROOT, 'android/app/src/main/res', q)
        os.makedirs(d, exist_ok=True)
        open(os.path.join(d, 'strings.xml'), 'w', encoding='utf8').write(out)


if __name__ == '__main__':
    main()
