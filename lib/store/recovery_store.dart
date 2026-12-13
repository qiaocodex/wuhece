/// 恢复备份：本地数据读不出来时，应用会用示例数据顶上。
/// 顶上之前先把原始内容原样留存在这里（「备份数据」页可导出），避免直接覆盖造成丢失。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 一份留存的原始数据
class RecoveryBackup {
  const RecoveryBackup({required this.at, required this.reason, required this.raw});

  /// 留存时间（本地 ISO 时间，仅用于展示）
  final String at;

  /// 留存原因：[reasonParse] 读取失败 / [reasonEmpty] 内容为空
  final String reason;

  /// 当时本地存储里的原始文本，原样留存、未做任何修改
  final String raw;

  static const reasonParse = 'parse';
  static const reasonEmpty = 'empty';

  /// 字节数（展示用）
  int get bytes => utf8.encode(raw).length;

  /// 原因中文名
  String get reasonLabel => switch (reason) {
        reasonParse => '读取失败',
        reasonEmpty => '内容为空',
        _ => reason,
      };

  Map<String, dynamic> toJson() => {'at': at, 'reason': reason, 'raw': raw};

  factory RecoveryBackup.fromJson(Map<Object?, Object?> json) => RecoveryBackup(
        at: json['at']?.toString() ?? '',
        reason: json['reason']?.toString() ?? reasonParse,
        raw: json['raw']?.toString() ?? '',
      );
}

/// 恢复备份的存取（SharedPreferences，最新在前）
class RecoveryStore {
  RecoveryStore._();

  static const key = 'guiwu.data.recovery';

  /// 保留份数：Web 端 localStorage 容量有限，只留最新一份
  static int get capacity => kIsWeb ? 1 : 3;

  /// 已写入的恢复备份（最新在前）；没有或读不出来时为空列表
  static List<RecoveryBackup> load(SharedPreferences prefs) {
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final entry in decoded.whereType<Map>())
          if (entry['raw'] is String) RecoveryBackup.fromJson(entry),
      ];
    } catch (_) {
      return [];
    }
  }

  /// 用 [backups] 覆盖全部恢复备份，超出 [capacity] 的从最旧丢起。
  /// 返回实际写入的列表；写入失败时抛出，调用方据此决定是否继续覆盖原数据。
  static Future<List<RecoveryBackup>> replace(SharedPreferences prefs, List<RecoveryBackup> backups) async {
    final kept = backups.length > capacity ? backups.sublist(0, capacity) : backups;
    await prefs.setString(key, jsonEncode([for (final e in kept) e.toJson()]));
    return kept;
  }
}
