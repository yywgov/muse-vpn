// 穿云 1.35.1 需求 13：导入整理落到文件上（下载 / 粘贴后的临时文件），并记住原文，内核拒收时多级兜底用。
// 纯逻辑在 import_rescue.dart；这里只有读写文件与记录（测试 v1351_import_test）。
// Part of 穿云 (GPLv3).

import 'dart:convert';
import 'dart:io';

import 'package:hiddify/features/muse/logic/import_rescue.dart';

/// 一次整理：原文与结果（按临时文件路径记，内核检查完就清掉）。
typedef MuseRescueRecord = ({String original, MuseImportResult result});

final _records = <String, MuseRescueRecord>{};

/// 读临时文件、整理；能用时把整理后的内容写回（内容没变就不写）。永不抛异常，读不了时当作空。
Future<MuseImportResult> museRescueTempFile(String path) async {
  String original;
  try {
    original = utf8.decode(await File(path).readAsBytes(), allowMalformed: true);
  } catch (_) {
    original = '';
  }
  final r = museRescueImport(original);
  try {
    if (r.ok && r.changed) await File(path).writeAsString(r.body!);
  } catch (_) {}
  _records[path] = (original: original, result: r);
  if (r.ok) museLastImport = r;
  return r;
}

/// [path] 上次整理的记录（没有则 null）。
MuseRescueRecord? museRescueRecord(String path) => _records[path];

/// 内核检查完：清掉记录。
void museForgetRescue(String path) => _records.remove(path);

/// 分半重试后：只导入了其中 [kept] 个节点，其余记为「内核无法识别」。
void museNoteCoreKept(MuseImportUnits units, List<int> kept) {
  final keep = kept.toSet();
  final prev = museLastImport;
  museLastImport = MuseImportResult(
    format: prev?.format ?? units.kind,
    body: units.build([for (final i in kept) units.units[i]]),
    imported: kept.length,
    skipped: [
      ...?prev?.skipped,
      for (var i = 0; i < units.units.length; i++)
        if (!keep.contains(i)) MuseSkippedNode(units.names[i], '内核无法识别'),
    ],
    changed: true,
  );
}
