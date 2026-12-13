/// 本地数据读不出来时的恢复备份：原数据先原样留存、再落盘示例数据；
/// 备份写不成则原数据不动，之后的保存继续重试备份。另含启动提醒与备份数据页的界面测试。
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guiwu/store/app_store.dart';
import 'package:guiwu/store/recovery_store.dart';
import 'package:guiwu/ui/shell.dart';
import 'package:guiwu/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// 断在半截的 JSON
const _corrupt = '{"items": [{"id": "it-1", "name": "我的东西';

const _dataKey = 'flutter.${AppStore.storageKey}';
const _recoveryKey = 'flutter.${RecoveryStore.key}';

/// 写入指定键会失败的存储（模拟浏览器 localStorage 写满、磁盘写入失败等）；
/// [fail] 改回 false 后恢复可写，用来验证「之后重试备份成功」
class _FlakyStore extends SharedPreferencesStorePlatform {
  _FlakyStore(this._inner);

  final SharedPreferencesStorePlatform _inner;
  bool fail = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (fail && key == _recoveryKey) throw PlatformException(code: 'write_failed');
    return _inner.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) => _inner.remove(key);

  @override
  Future<bool> clear() => _inner.clear();

  @override
  Future<Map<String, Object>> getAll() => _inner.getAll();
}

class _Boot {
  _Boot(this.store, this.inner, this.flaky);

  final AppStore store;
  final SharedPreferencesStorePlatform inner;
  final _FlakyStore? flaky;
}

/// 用一份「已落盘」的内容起步（[stored] 的键不带 flutter. 前缀）。
/// 恢复备份的写入是否成功，要看底层存储而不是缓存：写入失败时缓存里也会有新值。
Future<_Boot> _boot(Map<String, Object> stored, {bool backupWriteFails = false}) async {
  SharedPreferences.setMockInitialValues(stored);
  final inner = SharedPreferencesStorePlatform.instance;
  final flaky = backupWriteFails ? _FlakyStore(inner) : null;
  if (flaky != null) SharedPreferencesStorePlatform.instance = flaky;
  final prefs = await SharedPreferences.getInstance();
  return _Boot(AppStore(prefs)..load(), inner, flaky);
}

/// 等异步的落盘完成
Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<Map<String, Object>> _persisted(_Boot boot) => boot.inner.getAll();

Future<List<RecoveryBackup>> _persistedBackups(_Boot boot) async {
  final raw = (await _persisted(boot))[_recoveryKey];
  if (raw is! String) return [];
  return [
    for (final entry in jsonDecode(raw) as List)
      RecoveryBackup.fromJson(Map<Object?, Object?>.from(entry as Map)),
  ];
}

int _seedCount(String main) => ((jsonDecode(main) as Map<String, dynamic>)['items'] as List).length;

/// 等提示条（SnackBar）自动消失，避免测试结束时还挂着计时器
Future<void> _settleUi(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

Widget _app(Widget home) => MaterialApp(theme: buildGuiwuTheme(), locale: const Locale('zh', 'CN'), home: home);

void main() {
  group('恢复备份 · 存储层', () {
    test('解析失败：原数据原样进恢复备份，之后才落盘示例数据', () async {
      final boot = await _boot({_dataKey: _corrupt});
      final store = boot.store;
      await _settle();

      expect(store.items, hasLength(29)); // 内存里是示例数据
      expect(store.hasFreshRecovery, isTrue);
      expect(store.pendingRecovery, isNull);
      expect(store.saveError, isNull);

      final persisted = await _persisted(boot);
      final backups = await _persistedBackups(boot);
      expect(backups, hasLength(1));
      expect(backups.single.raw, _corrupt);
      expect(backups.single.reason, RecoveryBackup.reasonParse);
      expect(backups.single.bytes, utf8.encode(_corrupt).length);
      expect(_seedCount(persisted[_dataKey] as String), 29);
      expect(store.recoveryBackups.single.raw, _corrupt);
    });

    test('整个文本不是对象（如数组）也算读取失败', () async {
      final boot = await _boot({_dataKey: '[1, 2, 3]'});
      await _settle();
      expect(boot.store.hasFreshRecovery, isTrue);
      expect(boot.store.recoveryBackups.single.reason, RecoveryBackup.reasonParse);
      expect((await _persistedBackups(boot)).single.raw, '[1, 2, 3]');
    });

    test('能解析但内容为空：照样留存，不算读取失败', () async {
      final empty = '{"items":[],"categories":[],"spaces":[]}';
      final boot = await _boot({_dataKey: empty});
      await _settle();
      expect(boot.store.items, hasLength(29));
      expect(boot.store.hasFreshRecovery, isFalse);
      expect(boot.store.pendingRecovery, isNull);
      final backup = (await _persistedBackups(boot)).single;
      expect(backup.raw, empty);
      expect(backup.reasonLabel, '内容为空');
      expect(backup.reason, RecoveryBackup.reasonEmpty);
    });

    test('正常数据：不留恢复备份，存储里的内容原样不动', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final good = AppStore(prefs)..load();
      good.addItem(name: '我自己的东西', categoryId: 'cat-home');
      await _settle();
      final saved = prefs.getString(AppStore.storageKey)!;

      final boot = await _boot({AppStore.storageKey: saved});
      await _settle();
      expect(boot.store.items.any((i) => i.name == '我自己的东西'), isTrue);
      expect(boot.store.recoveryBackups, isEmpty);
      expect(boot.store.hasFreshRecovery, isFalse);
      final persisted = await _persisted(boot);
      expect(persisted[_dataKey], saved);
      expect(persisted.containsKey(_recoveryKey), isFalse);
    });

    test('首次启动没有数据：示例数据直接落盘，不留恢复备份', () async {
      final boot = await _boot({});
      await _settle();
      expect(boot.store.items, hasLength(29));
      expect(boot.store.recoveryBackups, isEmpty);
      expect(await _persistedBackups(boot), isEmpty);
      expect(_seedCount((await _persisted(boot))[_dataKey] as String), 29);
    });

    test('备份写不成：原数据保持不动，应用暂不落盘新数据', () async {
      final boot = await _boot({_dataKey: _corrupt}, backupWriteFails: true);
      final store = boot.store;
      await _settle();

      expect(store.items, hasLength(29)); // 界面上仍是示例数据
      expect(store.pendingRecovery?.raw, _corrupt);
      expect(store.recoveryBackups.single.raw, _corrupt);
      expect(store.saveError, contains('恢复备份'));
      expect((await _persisted(boot))[_dataKey], _corrupt);

      // 这期间做的修改也不会覆盖原数据
      store.addItem(name: '这期间新加的', categoryId: 'cat-home');
      await _settle();
      expect((await _persisted(boot))[_dataKey], _corrupt);
      expect(await _persistedBackups(boot), isEmpty);

      // 存储恢复可写后：下一次保存先补上备份，再照常落盘
      boot.flaky!.fail = false;
      store.addItem(name: '恢复后新加的', categoryId: 'cat-home');
      await _settle();
      expect(store.pendingRecovery, isNull);
      expect(store.saveError, isNull);
      expect((await _persistedBackups(boot)).single.raw, _corrupt);
      final names = [
        for (final item in boot.store.items) item.name,
      ];
      expect(names, containsAll(['这期间新加的', '恢复后新加的']));
    });

    test('放弃还没备份的那份原数据后，应用恢复保存', () async {
      final boot = await _boot({_dataKey: _corrupt}, backupWriteFails: true);
      await _settle();
      expect((await _persisted(boot))[_dataKey], _corrupt);

      await boot.store.removeRecoveryBackup(0);
      await _settle();
      expect(boot.store.pendingRecovery, isNull);
      expect(boot.store.recoveryBackups, isEmpty);
      expect(await _persistedBackups(boot), isEmpty);
      final main = (await _persisted(boot))[_dataKey] as String;
      expect(main, isNot(_corrupt));
      expect(_seedCount(main), 29);
    });

    test('重复启动遇到同一份坏数据：只留最新一份', () async {
      final boot = await _boot({_dataKey: _corrupt});
      await _settle();
      // 备份成功后主键已换成示例数据；再写回同一份坏数据，模拟同步把它带了回来
      await boot.store.prefs.setString(AppStore.storageKey, _corrupt);
      final again = AppStore(boot.store.prefs)..load();
      await _settle();
      expect(again.hasFreshRecovery, isTrue);
      expect((await _persistedBackups(boot)).map((b) => b.raw).toList(), [_corrupt]);
      expect(again.recoveryBackups, hasLength(1));
    });

    test('最多保留 3 份，最旧的先丢', () async {
      expect(RecoveryStore.capacity, 3);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      AppStore store = AppStore(prefs)..load();
      await _settle();
      for (final raw in ['坏数据 A', '坏数据 B', '坏数据 C', '坏数据 D']) {
        await prefs.setString(AppStore.storageKey, raw);
        store = AppStore(prefs)..load();
        await _settle();
        expect(store.pendingRecovery, isNull);
      }
      expect(store.recoveryBackups.map((b) => b.raw).toList(), ['坏数据 D', '坏数据 C', '坏数据 B']);
      final stored = RecoveryStore.load(prefs).map((b) => b.raw).toList();
      expect(stored, ['坏数据 D', '坏数据 C', '坏数据 B']);

      // 再次遇到之前留过的内容：旧的那份去掉，时间以最新为准
      final before = store.recoveryBackups[1];
      await prefs.setString(AppStore.storageKey, '坏数据 C');
      store = AppStore(prefs)..load();
      await _settle();
      final now = store.recoveryBackups;
      expect(now.map((b) => b.raw).toList(), ['坏数据 C', '坏数据 D', '坏数据 B']);
      expect(now.first.at.compareTo(before.at), greaterThanOrEqualTo(0));
    });

    test('删除已写入的恢复备份：列表与存储同步更新', () async {
      final boot = await _boot({_dataKey: _corrupt});
      await _settle();
      await boot.store.removeRecoveryBackup(0);
      expect(boot.store.recoveryBackups, isEmpty);
      expect(await _persistedBackups(boot), isEmpty);
      // 删除不该动到当前数据
      expect(_seedCount((await _persisted(boot))[_dataKey] as String), 29);
      // 越界下标不抛异常
      await boot.store.removeRecoveryBackup(5);
    });

    test('重启后恢复备份还在，但不再弹提醒', () async {
      final first = await _boot({_dataKey: _corrupt});
      await _settle();
      final stored = await _persisted(first);

      final second = await _boot({
        AppStore.storageKey: stored[_dataKey] as String,
        RecoveryStore.key: stored[_recoveryKey] as String,
      });
      await _settle();
      expect(second.store.hasFreshRecovery, isFalse);
      expect(second.store.items, hasLength(29));
      expect(second.store.recoveryBackups.single.raw, _corrupt);
    });
  });

  group('恢复备份 · 界面', () {
    testWidgets('启动时提醒一次，看完去备份数据页能导出或删除', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final boot = await _boot({_dataKey: _corrupt, AppStore.welcomeKey: true});
      final store = boot.store;

      await tester.pumpWidget(_app(HomeShell(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('本地数据读取失败'), findsOneWidget);
      expect(find.textContaining('已原样留存为一份「恢复备份」'), findsOneWidget);

      await tester.tap(find.text('去备份数据'));
      await _settleUi(tester);
      expect(find.text('备份数据'), findsWidgets);
      expect(find.text('恢复备份'), findsOneWidget);
      expect(find.text('读取失败'), findsOneWidget);
      expect(find.textContaining('原始数据 ·'), findsOneWidget);
      expect(find.text('本地数据读取失败'), findsNothing);

      // 删除要二次确认，确认后这一区消失
      await tester.tap(find.byTooltip('删除恢复备份'));
      await tester.pumpAndSettle();
      expect(find.text('删除恢复备份'), findsWidgets);
      expect(find.textContaining('删除后无法恢复'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await _settleUi(tester);
      expect(find.text('恢复备份'), findsNothing);
      expect(store.recoveryBackups, isEmpty);
      expect(await _persistedBackups(boot), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('「知道了」只关掉提醒；与首次引导同时出现时先提醒再引导', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final boot = await _boot({_dataKey: _corrupt}); // 没有首启标记

      await tester.pumpWidget(_app(HomeShell(store: boot.store)));
      await tester.pumpAndSettle();
      expect(find.text('本地数据读取失败'), findsOneWidget);
      expect(find.text('欢迎使用物盒册'), findsNothing);

      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
      expect(find.text('本地数据读取失败'), findsNothing);
      expect(find.text('欢迎使用物盒册'), findsOneWidget);

      // 提醒过就不再弹；原数据仍留在恢复备份里
      await tester.tap(find.text('载入示例数据'));
      await _settleUi(tester);
      await tester.pumpWidget(_app(HomeShell(store: boot.store)));
      await tester.pumpAndSettle();
      expect(find.text('本地数据读取失败'), findsNothing);
      expect(boot.store.recoveryBackups.single.raw, _corrupt);
      expect(tester.takeException(), isNull);
    });

    testWidgets('备份写不成时：页面说明原因，放弃后应用恢复保存', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final boot = await _boot({_dataKey: _corrupt, AppStore.welcomeKey: true}, backupWriteFails: true);
      final store = boot.store;

      await tester.pumpWidget(_app(HomeShell(store: store)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('去备份数据'));
      await _settleUi(tester);

      expect(find.textContaining('还没能写进备份'), findsOneWidget);
      expect(find.textContaining('（还没写进备份）'), findsOneWidget);
      expect((await _persisted(boot))[_dataKey], _corrupt);

      await tester.tap(find.byTooltip('放弃这份原始数据'));
      await tester.pumpAndSettle();
      expect(find.text('放弃这份原始数据'), findsWidgets);
      expect(find.textContaining('删除后无法找回'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await _settleUi(tester);

      expect(find.text('恢复备份'), findsNothing);
      expect(store.pendingRecovery, isNull);
      expect((await _persisted(boot))[_dataKey], isNot(_corrupt));
      expect(tester.takeException(), isNull);
    });

    testWidgets('手机宽度：提醒与恢复备份列表都不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final boot = await _boot({_dataKey: _corrupt, AppStore.welcomeKey: true}, backupWriteFails: true);

      await tester.pumpWidget(_app(HomeShell(store: boot.store)));
      await tester.pumpAndSettle();
      expect(find.text('本地数据读取失败'), findsOneWidget);
      // 顶栏的品牌行在这种宽度下也不该溢出（测试字体比真实字体宽，更容易暴露问题）
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('去备份数据'));
      await _settleUi(tester);
      expect(find.text('恢复备份'), findsOneWidget);
      expect(find.text('读取失败'), findsOneWidget);
      expect(find.byTooltip('导出这份原始数据'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
