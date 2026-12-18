#!/usr/bin/env python3
"""穿云 1.35.2 第二批 #7：让 lib 里的 Text 都用 zh_text.dart 的 Text（繁体时转换）。

对每个用到 Text 的库文件（含其 part 文件）：Flutter 的 material / widgets / cupertino 导入加 `hide Text`，
再导入 package:hiddify/core/localization/zh_text.dart。可重复运行（已改过的文件不变）。
用法：python3 tool/zh_hant/codemod_text.py   （仓库根目录）
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LIB = os.path.join(ROOT, 'lib')
ZH = "import 'package:hiddify/core/localization/zh_text.dart';"
SKIP = {'lib/core/localization/zh_text.dart', 'lib/core/localization/zh_hant.dart', 'lib/core/localization/zh_hant_data.dart'}
FLUTTER = re.compile(r"^import 'package:flutter/(material|widgets|cupertino)\.dart'(?P<rest>[^;]*);", re.M)
LIT = re.compile(r"""r?(?:'''(?:.|\n)*?'''|\"\"\"(?:.|\n)*?\"\"\"|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""")
USE = re.compile(r'(?<![\w.$])Text(?![\w$])')


def code_only(src):
    src = '\n'.join('' if l.lstrip().startswith('//') else l for l in src.split('\n'))
    src = re.sub(r'/\*.*?\*/', '', src, flags=re.S)
    return LIT.sub("''", src)


def uses_text(path, src):
    body = code_only(src)
    if USE.search(body):
        return True
    for m in re.finditer(r"^part '([^']+)';", src, re.M):
        p = os.path.normpath(os.path.join(os.path.dirname(path), m.group(1)))
        if os.path.exists(p) and USE.search(code_only(open(p, encoding='utf8').read())):
            return True
    return False


def fix(path):
    rel = os.path.relpath(path, ROOT)
    if rel in SKIP or rel.startswith('lib/gen/'):
        return False
    src = open(path, encoding='utf8').read()
    if re.search(r'^part of ', src, re.M):
        return False
    if not FLUTTER.search(src) or not uses_text(path, src):
        return False
    def rep(m):
        rest = m.group('rest')
        if re.search(r'\bshow\b', rest):
            return m.group(0)  # show 列表本来就没引入 Text 时不用动；含 Text 的人工处理
        if re.search(r'\bhide\b[^;]*\bText\b', rest):
            return m.group(0)
        if re.search(r'\bhide\b', rest):
            return f"import 'package:flutter/{m.group(1)}.dart'{rest}, Text;"
        return f"import 'package:flutter/{m.group(1)}.dart'{rest} hide Text;"
    out = FLUTTER.sub(rep, src)
    if ZH not in out:
        last = list(FLUTTER.finditer(out))[-1]
        out = out[:last.end()] + '\n' + ZH + out[last.end():]
    if out != src:
        open(path, 'w', encoding='utf8').write(out)
        return True
    return False


n = 0
for root, _, files in os.walk(LIB):
    for f in files:
        if f.endswith('.dart') and fix(os.path.join(root, f)):
            n += 1
print('changed', n)
