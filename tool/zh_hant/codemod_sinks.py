#!/usr/bin/env python3
"""穿云 1.35.2 第二批 #7：Flutter 自带控件 / 系统接口吃 String 的参数包上 museZh(...)（繁体时转换）。

只处理下表里的构造（自带控件不走 lib 的 Text，要在交出 String 前转换）；已包过的跳过，可重复运行。
包上后外层的 const 会失效：本脚本只去掉紧挨着这个构造的 const，其余由 analyze 报出后人工处理。
用法：python3 tool/zh_hant/codemod_sinks.py   （仓库根目录）
"""
import os, re

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SINKS = {
    'InputDecoration': {'hintText', 'labelText', 'helperText', 'errorText', 'counterText', 'prefixText', 'suffixText'},
    'IconButton': {'tooltip'},
    'FloatingActionButton': {'tooltip'},
    'Tooltip': {'message'},
    'Semantics': {'label', 'hint', 'value', 'tooltip'},
    'Icon': {'semanticLabel'},
    'Image': {'semanticLabel'},
    'SvgPicture': {'semanticsLabel'},
    'NavigationDestination': {'label', 'tooltip'},
    'BottomNavigationBarItem': {'label', 'tooltip'},
    'PopupMenuButton': {'tooltip'},
    'SnackBarAction': {'label'},
    'Checkbox': {'semanticLabel'},
    'CheckboxListTile': {'checkboxSemanticLabel'},
    'Switch': {},
    'CircularProgressIndicator': {'semanticsLabel', 'semanticsValue'},
    'LinearProgressIndicator': {'semanticsLabel', 'semanticsValue'},
    'Chip': {'tooltip'}, 'ActionChip': {'tooltip'}, 'FilterChip': {'tooltip'}, 'ChoiceChip': {'tooltip'}, 'InputChip': {'tooltip'}, 'RawChip': {'tooltip'},
    'BackButton': {'tooltip'}, 'CloseButton': {'tooltip'},
    'Slider': {'label'},
    'ButtonSegment': {'tooltip'},
    'AlertDialog': {'semanticLabel'}, 'SimpleDialog': {'semanticLabel'},
    'DropdownMenu': {'hintText', 'helperText', 'errorText'},
    'DropdownMenuEntry': {'label'},
    'MenuItem': {'label', 'toolTip', 'sublabel'},
}
CALL = re.compile(r'(?<![\w.$])(const\s+)?(%s)(\.\w+)?(<[^()]*?>)?\(' % '|'.join(sorted(SINKS, key=len, reverse=True)))
LIT = re.compile(r"""r?(?:'''(?:.|\n)*?'''|\"\"\"(?:.|\n)*?\"\"\"|'(?:[^'\\\n]|\\.)*'|"(?:[^"\\\n]|\\.)*")""")


def mask(src):
    """字符串、注释换成等长空白，便于配括号。"""
    out = list(src)
    for m in LIT.finditer(src):
        for i in range(m.start() + 1, m.end() - 1):
            if out[i] not in '\n':
                out[i] = '_'
    i = 0
    s = ''.join(out)
    for m in re.finditer(r'//[^\n]*', s):
        for k in range(m.start(), m.end()):
            out[k] = ' '
    return ''.join(out)


def match_close(ms, i):
    depth = 0
    while i < len(ms):
        c = ms[i]
        if c in '([{':
            depth += 1
        elif c in ')]}':
            depth -= 1
            if depth == 0:
                return i
        i += 1
    return -1


def args(ms, open_i, close_i):
    """depth-1 named args: (name, value_start, value_end)"""
    res, depth, i, start = [], 0, open_i + 1, open_i + 1
    segs = []
    while i <= close_i:
        c = ms[i]
        if c in '([{':
            depth += 1
        elif c in ')]}':
            if depth == 0:
                segs.append((start, i)); break
            depth -= 1
        elif c == ',' and depth == 0:
            segs.append((start, i)); start = i + 1
        i += 1
    for a, b in segs:
        m = re.match(r'\s*(\w+)\s*:\s*', ms[a:b])
        if m:
            vs = a + m.end()
            ve = b
            while ve > vs and ms[ve - 1] in ' \n\t':
                ve -= 1
            res.append((m.group(1), vs, ve))
    return res


def fix(path):
    src = open(path, encoding='utf8').read()
    ms = mask(src)
    edits = []  # (start, end, replacement)
    for m in CALL.finditer(ms):
        cls = m.group(2)
        params = SINKS[cls]
        if not params:
            continue
        o = m.end() - 1
        c = match_close(ms, o)
        if c < 0:
            continue
        wrapped = False
        for name, vs, ve in args(ms, o, c):
            if name not in params:
                continue
            val = src[vs:ve]
            if val.startswith('museZh(') or val in ('null',) or val.startswith('museZhOrNull('):
                continue
            edits.append((ve, ve, ')'))
            edits.append((vs, vs, 'museZh('))
            wrapped = True
        if wrapped and m.group(1):
            edits.append((m.start(1), m.end(1), ''))
    if not edits:
        return 0
    # 插入点 / 删除段从后往前做（嵌套时 museZh( 与 ) 各自是插入，不会错位）
    edits.sort(key=lambda e: (e[0], e[1]), reverse=True)
    out = src
    for s_, e_, r in edits:
        out = out[:s_] + r + out[e_:]
    if out != src:
        if "core/localization/zh_text.dart" not in out and "core/localization/zh_hant.dart" not in out:
            imps = list(re.finditer(r"^import [^;]+;", out, re.M))
            pos = imps[-1].end() if imps else 0
            out = out[:pos] + "\nimport 'package:hiddify/core/localization/zh_hant.dart' show museZh;" + out[pos:]
        open(path, 'w', encoding='utf8').write(out)
    return len([e for e in edits if e[2] == 'museZh('])


tot = 0
for root, _, files in os.walk(os.path.join(ROOT, 'lib')):
    if '/lib/gen' in root:
        continue
    for f in files:
        if f.endswith('.dart') and not f.startswith('zh_'):
            p = os.path.join(root, f)
            if re.search(r'^part of ', open(p, encoding='utf8').read(), re.M):
                n = fix(p)
                if n:
                    print('PART (check import in parent):', os.path.relpath(p, ROOT), n)
                tot += n
                continue
            tot += fix(p)
print('edits', tot)
