/// 数据层：本地持久化 + 业务查询（对应 Web 版 store.js）
///
/// 一次全局单例 [AppStore.instance]，UI 通过 ChangeNotifier 监听刷新。
/// 持久化键沿用 Web 版 `guiwu.data.v2`，JSON 结构完全一致，备份互通。
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' hide Category;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/models.dart';
import '../services/dates.dart';
import '../services/id.dart';
import 'recovery_store.dart';
import 'seed_data.dart';

/// 整理建议条目（由规则引擎自动生成）
class Suggestion {
  const Suggestion({
    required this.key,
    required this.type,
    required this.severity,
    required this.title,
    required this.desc,
    required this.actions,
    this.itemId,
    this.spaceId,
    this.name,
    this.itemIds = const [],
  });

  final String key;
  final String type; // idle / warranty / duplicate / space / lent / unplaced
  final String severity; // high / medium / low
  final String title;
  final String desc;
  final String? itemId;
  final String? spaceId;
  final String? name;
  final List<String> itemIds;
  final List<String> actions;
}

class AppStore extends ChangeNotifier {
  AppStore(this._prefs) {
    _instance = this;
    _recovery = RecoveryStore.load(_prefs);
  }

  /// 全局单例（便于无 context 的服务层访问，如 CSV 导入）
  static AppStore? _instance;
  static AppStore get instance => _instance!;

  final SharedPreferences _prefs;

  /// 偏好存储访问（搜索历史 / 同步配置等轻量键值用）
  SharedPreferences get prefs => _prefs;

  static const storageKey = 'guiwu.data.v2';
  static const welcomeKey = 'guiwu.seen-welcome';

  List<Item> items = [];
  List<Category> categories = [];
  List<Space> spaces = [];
  AppSettings settings = AppSettings();

  /// 最近一次持久化失败的提示（UI 上以轻提示呈现）
  String? saveError;

  /// 已写入的恢复备份（与本地存储里的一致，最新在前）
  List<RecoveryBackup> _recovery = const [];

  /// 读取失败的原数据：写进恢复备份之前一直留着，每次保存都会先重试
  RecoveryBackup? _pendingRecovery;
  Future<void>? _recoveryFlush;

  /// 本次启动时读取失败过（界面据此提示一次）
  bool _freshRecovery = false;

  /// 从本地存储载入；读不出有效数据时载入示例数据。
  ///
  /// 读不出（解析失败或内容为空）时不会直接覆盖原数据：先把原始文本留存为恢复备份，
  /// 备份写成功才让示例数据落盘；写不成则原数据原样留着，之后的每次保存都先重试备份
  /// （见 [_save]）。
  void load() {
    _recovery = RecoveryStore.load(_prefs);
    final raw = _prefs.getString(storageKey);
    if (raw != null && raw.isNotEmpty) {
      // 读不出有效数据的原因（解析失败 / 内容为空），此时原数据要先留存
      var problem = RecoveryBackup.reasonEmpty;
      try {
        final parsed = jsonDecode(raw) as Map<String, dynamic>;
        final loadedItems =
            (parsed['items'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Item.fromJson).toList();
        final loadedCats =
            (parsed['categories'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Category.fromJson).toList();
        final loadedSpaces =
            (parsed['spaces'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Space.fromJson).toList();
        if (loadedItems.isNotEmpty || loadedCats.isNotEmpty || loadedSpaces.isNotEmpty) {
          items = loadedItems;
          categories = loadedCats;
          spaces = loadedSpaces;
          settings = AppSettings.fromJson(parsed['settings'] as Map<String, dynamic>?);
          return;
        }
      } catch (err) {
        debugPrint('数据解析失败，使用示例数据：$err');
        problem = RecoveryBackup.reasonParse;
      }
      _useSeed(raw, problem);
      return;
    }
    _replace(seedData());
    _save();
    notifyListeners();
  }

  /// 原数据读不出来：留存为恢复备份，用示例数据顶上
  void _useSeed(String raw, String reason) {
    _pendingRecovery = RecoveryBackup(at: DateTime.now().toIso8601String(), reason: reason, raw: raw);
    _freshRecovery = reason == RecoveryBackup.reasonParse;
    _replace(seedData());
    _save(); // 内部会先把恢复备份写成功，再落盘示例数据
    notifyListeners();
  }

  void _replace(Map<String, dynamic> data) {
    items = data['items'] as List<Item>;
    categories = data['categories'] as List<Category>;
    spaces = data['spaces'] as List<Space>;
    settings = data['settings'] as AppSettings? ?? AppSettings();
    saveError = null;
  }

  Map<String, dynamic> toJson() => {
        'items': items.map((e) => e.toJson()).toList(),
        'categories': categories.map((e) => e.toJson()).toList(),
        'spaces': spaces.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
      };

  /// 导出完整备份（与 Web 版字段一致）
  ///
  /// 注意：'app': 'guiwu' 与存储键 [storageKey] 是数据互通的兼容标识，
  /// 应用更名为「物盒册」后仍保持不变，请勿随显示名修改。
  String exportJson() {
    final encoder = JsonEncoder.withIndent('  ');
    return encoder.convert({
      'app': 'guiwu',
      'version': 1,
      'exportedAt': nowIso(),
      ...toJson(),
    });
  }

  /// 导入备份（覆盖当前全部数据），格式错误时抛异常
  void importJson(String text) {
    final data = jsonDecode(text) as Map<String, dynamic>;
    final importedItems =
        (data['items'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Item.fromJson).toList();
    final importedCats =
        (data['categories'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Category.fromJson).toList();
    final importedSpaces =
        (data['spaces'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>().map(Space.fromJson).toList();
    if (data['items'] is! List || data['categories'] is! List || data['spaces'] is! List) {
      throw const FormatException('文件格式不正确');
    }
    items = importedItems;
    categories = importedCats;
    spaces = importedSpaces;
    settings = AppSettings.fromJson(data['settings'] as Map<String, dynamic>?);
    _commit();
  }

  /// 重置为示例数据
  void resetToSeed() {
    _replace(seedData());
    _commit();
  }

  /// 清空全部数据
  void clearAll() {
    _replace(emptyData());
    _commit();
  }

  /// 粗略估算本地数据大小（设置页展示用）
  int storageBytes() => utf8.encode(jsonEncode(toJson())).length;

  bool get seenWelcome => _prefs.getBool(welcomeKey) ?? false;

  Future<void> markWelcomeSeen() => _prefs.setBool(welcomeKey, true);

  /* ------------------------- 恢复备份 ------------------------- */

  /// 本次启动时本地数据读取失败、原数据已留存为恢复备份（界面据此提示一次）
  bool get hasFreshRecovery => _freshRecovery;

  /// 还没写进恢复备份的原数据（备份写入失败时留在内存里，可先导出）。
  /// 它备份成功之前，应用不会往本地存储写入任何新数据。
  RecoveryBackup? get pendingRecovery => _pendingRecovery;

  /// 恢复备份（最新在前），还没写进去的那份排在最前
  List<RecoveryBackup> get recoveryBackups => [?_pendingRecovery, ..._recovery];

  /// 删除一份恢复备份（[index] 对应 [recoveryBackups] 的下标）。
  /// 删的若是最前面那份还没写进备份的原数据，等于放弃它：应用随后照常保存当前数据。
  Future<void> removeRecoveryBackup(int index) async {
    if (_pendingRecovery != null && index == 0) {
      _pendingRecovery = null;
      await _save();
    } else {
      final at = index - (_pendingRecovery != null ? 1 : 0);
      if (at < 0 || at >= _recovery.length) return;
      _recovery = await RecoveryStore.replace(_prefs, [..._recovery]..removeAt(at));
    }
    notifyListeners();
  }

  void _commit() {
    notifyListeners();
    _save();
  }

  Future<void> _save() async {
    try {
      await _flushRecovery();
      await _prefs.setString(storageKey, jsonEncode(toJson()));
      saveError = null;
    } catch (err) {
      saveError = _pendingRecovery != null
          ? '本地数据读取失败，恢复备份还没写成：为避免丢失，新数据暂不保存'
          : '本地存储写入失败，数据或图片可能未保存';
    }
  }

  /// 把等待留存的原数据写进恢复备份：写成功才解除等待，写失败时抛出并继续等待。
  /// 并发的保存共用同一次写入。
  Future<void> _flushRecovery() {
    final pending = _pendingRecovery;
    if (pending == null) return Future.value();
    return _recoveryFlush ??= () async {
      try {
        _recovery = await RecoveryStore.replace(
          _prefs,
          [pending, ..._recovery.where((e) => e.raw != pending.raw)],
        );
        if (identical(_pendingRecovery, pending)) _pendingRecovery = null;
      } finally {
        _recoveryFlush = null;
      }
    }();
  }

  /* ------------------------- 物品 ------------------------- */

  Item? getItem(String id) {
    for (final it in items) {
      if (it.id == id) return it;
    }
    return null;
  }

  /// 新建物品（入库到列表头部）
  Item addItem({
    required String name,
    required String categoryId,
    String? spaceId,
    List<String>? tags,
    int quantity = 1,
    double price = 0,
    String? purchaseDate,
    int warrantyMonths = 0,
    String status = 'in_use',
    String? image,
    String note = '',
    String? disposedAt,
    double? disposalPrice,
    String typeName = '',
    String spec = '',
    String purpose = '',
    String purchaseChannel = '',
    bool xianyuListed = false,
    double? listingPrice,
    bool sold = false,
  }) {
    final now = nowIso();
    final item = Item(
      id: uid('it'),
      name: name.trim(),
      categoryId: categoryId.isEmpty ? (categories.isNotEmpty ? categories.first.id : 'cat-other') : categoryId,
      spaceId: spaceId,
      tags: tags ?? const [],
      quantity: quantity < 1 ? 1 : quantity,
      price: price < 0 ? 0 : price,
      purchaseDate: purchaseDate,
      warrantyMonths: warrantyMonths < 0 ? 0 : warrantyMonths,
      // 售出即已处理
      status: sold ? 'discarded' : status,
      image: image,
      note: note.trim(),
      disposedAt: disposedAt,
      disposalPrice: disposalPrice,
      createdAt: now,
      updatedAt: now,
      typeName: typeName.trim(),
      spec: spec.trim(),
      purpose: purpose.trim(),
      purchaseChannel: purchaseChannel.trim(),
      xianyuListed: xianyuListed,
      listingPrice: listingPrice,
      sold: sold,
    )..normalizeSale();
    items.insert(0, item);
    _commit();
    return item;
  }

  /// 批量新增（CSV / Excel 导入），返回导入数量
  int addItemsBulk(List<Item> newItems) {
    final valid = newItems.where((it) => it.name.trim().isNotEmpty).toList();
    if (valid.isEmpty) return 0;
    for (final it in valid) {
      it.normalizeSale();
    }
    items = [...valid, ...items];
    _commit();
    return valid.length;
  }

  /// 编辑物品（草稿字段写回 + 更新时间戳）
  void updateItem(String id, Item edited) {
    final idx = items.indexWhere((it) => it.id == id);
    if (idx < 0) return;
    final target = items[idx];
    edited.applyTo(target);
    target.normalizeSale();
    target.updatedAt = nowIso();
    _commit();
  }

  /// 直接修改物品（轻量 patch，例如标记闲置）
  void patchItem(String id, void Function(Item item) patch) {
    final item = getItem(id);
    if (item == null) return;
    patch(item);
    item.normalizeSale();
    item.updatedAt = nowIso();
    _commit();
  }

  void deleteItem(String id) {
    items.removeWhere((it) => it.id == id);
    _commit();
  }

  /// 记录使用 / 借出 / 归还
  void logUsage(String id, {String type = 'use', String note = ''}) {
    final item = getItem(id);
    if (item == null) return;
    item.logs.insert(0, UsageLog(id: uid('log'), type: type, at: nowIso(), note: note));
    if (type == 'lend') item.status = 'lent';
    if (type == 'return') item.status = 'in_use';
    item.updatedAt = nowIso();
    _commit();
  }

  /* ------------------------- 空间 ------------------------- */

  Space? getSpace(String id) {
    for (final s in spaces) {
      if (s.id == id) return s;
    }
    return null;
  }

  Space addSpace({required String name, String type = 'area', String? parentId, int capacity = 0}) {
    final space = Space(
      id: uid('sp'),
      name: name.trim().isEmpty ? '未命名空间' : name.trim(),
      type: type,
      parentId: parentId,
      capacity: capacity < 0 ? 0 : capacity,
    );
    spaces.add(space);
    _commit();
    return space;
  }

  void updateSpace(String id, Space edited) {
    final idx = spaces.indexWhere((s) => s.id == id);
    if (idx < 0) return;
    final space = spaces[idx];
    space.name = edited.name;
    space.type = edited.type;
    space.parentId = edited.parentId;
    space.capacity = edited.capacity;
    _commit();
  }

  /// 删除空间（含子级），其下物品变为未归位
  void deleteSpace(String id) {
    final ids = collectDescendantIds(id);
    spaces.removeWhere((s) => ids.contains(s.id));
    for (final it in items) {
      if (ids.contains(it.spaceId)) it.spaceId = null;
    }
    _commit();
  }

  List<String> collectDescendantIds(String id) {
    final result = [id];
    void walk(String parentId) {
      for (final s in spaces) {
        if (s.parentId == parentId) {
          result.add(s.id);
          walk(s.id);
        }
      }
    }
    walk(id);
    return result;
  }

  List<Space> childSpaces(String? parentId) => spaces.where((s) => s.parentId == parentId).toList();

  List<Space> rootSpaces() => spaces.where((s) => s.parentId == null || s.parentId!.isEmpty).toList();

  /// 深度优先平铺（带层级深度）
  List<SpaceDepth> flattenSpaces() {
    final rows = <SpaceDepth>[];
    void walk(String? parentId, int depth) {
      for (final s in childSpaces(parentId)) {
        rows.add(SpaceDepth(space: s, depth: depth));
        walk(s.id, depth + 1);
      }
    }
    walk(null, 0);
    return rows;
  }

  List<Space> spacePath(String id) {
    final path = <Space>[];
    var current = getSpace(id);
    var guard = 0;
    while (current != null && guard < 12) {
      path.insert(0, current);
      current = current.parentId == null ? null : getSpace(current.parentId!);
      guard += 1;
    }
    return path;
  }

  String spacePathLabel(String? id, [String divider = ' / ']) {
    if (id == null) return '未归位';
    final path = spacePath(id);
    return path.isEmpty ? '未归位' : path.map((s) => s.name).join(divider);
  }

  /* ------------------------- 分类 ------------------------- */

  Category? getCategory(String id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  Category addCategory(String name, String color) {
    final cat = Category(id: uid('cat'), name: name.trim(), color: color);
    categories.add(cat);
    _commit();
    return cat;
  }

  void updateCategory(String id, {String? name, String? color}) {
    final cat = getCategory(id);
    if (cat == null) return;
    if (name != null) cat.name = name;
    if (color != null) cat.color = color;
    _commit();
  }

  /// 按名称查找分类，不存在则创建（CSV 导入用）
  String? ensureCategory(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return categories.isNotEmpty ? categories.first.id : null;
    for (final c in categories) {
      if (c.name == clean) return c.id;
    }
    final cat = Category(id: uid('cat'), name: clean, color: '#9a9a9a');
    categories.add(cat);
    return cat.id;
  }

  bool deleteCategory(String id) {
    if (categories.length <= 1) return false;
    final fallback = categories.firstWhere((c) => c.id != id);
    categories.removeWhere((c) => c.id == id);
    for (final it in items) {
      if (it.categoryId == id) it.categoryId = fallback.id;
    }
    _commit();
    return true;
  }

  /* ------------------------- 偏好 ------------------------- */

  void updateSettings({
    int? idleDays,
    String? currency,
    String? owner,
    String? aiApiKey,
    String? aiModel,
    bool? aiQuickAnswer,
    String? themeMode,
  }) {
    if (idleDays != null) settings.idleDays = idleDays;
    if (currency != null) settings.currency = currency;
    if (owner != null) settings.owner = owner;
    if (aiApiKey != null) settings.aiApiKey = aiApiKey.isEmpty ? null : aiApiKey;
    if (aiModel != null) settings.aiModel = aiModel;
    if (aiQuickAnswer != null) settings.aiQuickAnswer = aiQuickAnswer;
    if (themeMode != null) settings.themeMode = themeMode;
    _commit();
  }

  /* ------------------------- 搜索历史 ------------------------- */

  static const _searchHistoryKey = 'guiwu.search-history';

  List<String> searchHistory() {
    return List<String>.of(_prefs.getStringList(_searchHistoryKey) ?? const []);
  }

  /// 记录一次搜索（去重、最新在前、最多 10 条）
  void addSearchHistory(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    final list = searchHistory()
      ..remove(q)
      ..insert(0, q);
    if (list.length > 10) list.removeRange(10, list.length);
    _prefs.setStringList(_searchHistoryKey, list);
  }

  void clearSearchHistory() {
    _prefs.remove(_searchHistoryKey);
  }

  /* ------------------------- 标签 ------------------------- */

  /// 所有标签及使用计数（按频次降序）
  Map<String, int> tagStats() {
    final map = <String, int>{};
    for (final it in items) {
      for (final t in it.tags) {
        map[t] = (map[t] ?? 0) + 1;
      }
    }
    final entries = map.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return Map.fromEntries(entries);
  }

  /// 批量重命名标签（保持原顺序并去重）
  void renameTag(String oldTag, String newTag) {
    final clean = newTag.trim();
    if (clean.isEmpty || oldTag == clean) return;
    var changed = false;
    for (final it in items) {
      if (it.tags.contains(oldTag)) {
        final seen = <String>{};
        it.tags = it.tags
            .map((t) => t == oldTag ? clean : t)
            .where((t) => seen.add(t))
            .toList();
        changed = true;
      }
    }
    if (changed) _commit();
  }

  /// 从所有物品移除标签
  void removeTag(String tag) {
    var changed = false;
    for (final it in items) {
      if (it.tags.contains(tag)) {
        it.tags = it.tags.where((t) => t != tag).toList();
        changed = true;
      }
    }
    if (changed) _commit();
  }

  /* ------------------------- 统计 ------------------------- */

  /// 在库（名下已有）：不含已处理与待购。资产类统计都以在库为准。
  static bool inLibrary(Item it) => it.status != 'discarded' && !it.isWishlist;

  List<Item> activeItems() => items.where(inLibrary).toList();

  double totalValue([List<Item>? source]) {
    return (source ?? activeItems()).fold(0.0, (sum, it) => sum + it.value);
  }

  int totalQuantity([List<Item>? source]) {
    return (source ?? activeItems()).fold(0, (sum, it) => sum + it.quantity);
  }

  List<CategoryStat> categoryStats() {
    final map = <String, CategoryStatBuilder>{};
    for (final c in categories) {
      map[c.id] = CategoryStatBuilder(c);
    }
    for (final it in activeItems()) {
      map.putIfAbsent(
        it.categoryId,
        () => CategoryStatBuilder(Category(id: it.categoryId, name: '未分类', color: '#8b8377')),
      );
      map[it.categoryId]!.count += 1;
      map[it.categoryId]!.qty += it.quantity;
      map[it.categoryId]!.value += it.value;
    }
    return map.values
        .map((b) => CategoryStat(category: b.category, count: b.count, qty: b.qty, value: b.value))
        .toList();
  }

  List<StatusCount> statusStats() {
    return kStatusMeta.keys.map((key) {
      return StatusCount(
        key: key,
        label: kStatusMeta[key]!.label,
        tone: kStatusMeta[key]!.tone,
        count: items.where((it) => it.status == key).length,
      );
    }).toList();
  }

  int spaceItemCount(String spaceId, {bool includeChildren = true}) {
    final ids = includeChildren ? collectDescendantIds(spaceId) : [spaceId];
    return items.where((it) => ids.contains(it.spaceId) && inLibrary(it)).length;
  }

  SpaceUsage spaceUsage(String spaceId, {bool includeChildren = true}) {
    final space = getSpace(spaceId);
    final count = spaceItemCount(spaceId, includeChildren: includeChildren);
    final capacity = space?.capacity ?? 0;
    int? pct;
    if (capacity > 0) {
      pct = (count / capacity * 100).round();
      pct = pct > 999 ? 999 : pct;
    }
    return SpaceUsage(space: space, count: count, capacity: capacity, pct: pct);
  }

  List<Item> unplacedItems() {
    return activeItems().where((it) => it.spaceId == null || getSpace(it.spaceId!) == null).toList();
  }

  String? lastUsedAt(Item item) {
    String? best;
    for (final l in item.logs) {
      if (best == null || l.at.compareTo(best) > 0) best = l.at;
    }
    return best ?? item.purchaseDate ?? item.createdAt;
  }

  int daysSinceLastUse(Item item) => daysSince(lastUsedAt(item)) ?? 0;

  String? warrantyEnd(Item item) {
    if (item.purchaseDate == null || item.purchaseDate!.isEmpty || item.warrantyMonths <= 0) return null;
    return addMonths(item.purchaseDate, item.warrantyMonths);
  }

  List<Item> recentItems([int limit = 5]) {
    final list = activeItems().toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.take(limit).toList();
  }

  /// 高频使用排行（按 use 记录数）
  List<UsageRankRow> usageRanking([int limit = 6]) {
    final rows = <UsageRankRow>[];
    for (final it in activeItems()) {
      final uses = it.logs.where((l) => l.type == 'use').length;
      if (uses > 0) rows.add(UsageRankRow(item: it, uses: uses));
    }
    rows.sort((a, b) => b.uses.compareTo(a.uses));
    return rows.take(limit).toList();
  }

  List<YearStat> purchaseYearStats() {
    final map = <String, YearStat>{};
    for (final it in activeItems()) {
      if (it.purchaseDate == null || it.purchaseDate!.length < 4) continue;
      final year = it.purchaseDate!.substring(0, 4);
      final row = map.putIfAbsent(year, () => YearStat(year: year));
      row.count += 1;
      row.value += it.value;
    }
    final list = map.values.toList()..sort((a, b) => a.year.compareTo(b.year));
    return list;
  }

  /* ------------------------- 处置与资产曲线 ------------------------- */

  /// 已处置物品（状态 discarded）
  List<Item> disposedItems() => items.where((it) => it.status == 'discarded').toList();

  /// 处置统计：件数 / 原值合计 / 残值合计 / 回收率（%）
  ({int count, double originalValue, double salvage, int recoveryPct}) disposalStats() {
    final disposed = disposedItems();
    final original = disposed.fold(0.0, (s, it) => s + it.value);
    final salvage = disposed.fold(0.0, (s, it) => s + (it.disposalPrice ?? 0));
    final priced = disposed.where((it) => it.disposalPrice != null).toList();
    final originalOfPriced = priced.fold(0.0, (s, it) => s + it.value);
    final pct = originalOfPriced > 0 ? (salvage / originalOfPriced * 100).round() : 0;
    return (count: disposed.length, originalValue: original, salvage: salvage, recoveryPct: pct);
  }

  /// 月度资产净投入曲线：按月累计购入金额 − 处置回收
  List<AssetMonthPoint> monthlyAssetSeries() {
    final changes = <String, double>{};
    for (final it in items) {
      // 待购物品还没花钱，不计入
      if (it.isWishlist) continue;
      final buy = it.purchaseDate;
      if (buy != null && buy.length >= 7) {
        final m = buy.substring(0, 7);
        changes[m] = (changes[m] ?? 0) + it.value;
      }
      final dis = it.disposedAt;
      if (dis != null && dis.length >= 7) {
        final m = dis.substring(0, 7);
        changes[m] = (changes[m] ?? 0) - (it.disposalPrice ?? 0);
      }
    }
    if (changes.isEmpty) return const [];

    final months = changes.keys.toList()..sort();
    final first = months.first;
    final now = DateTime.now();
    var cursor = DateTime(int.parse(first.substring(0, 4)), int.parse(first.substring(5, 7)));
    final end = DateTime(now.year, now.month);
    final points = <AssetMonthPoint>[];
    var cumulative = 0.0;
    var guard = 0;
    while (!cursor.isAfter(end) && guard < 600) {
      final key =
          '${cursor.year.toString().padLeft(4, '0')}-${cursor.month.toString().padLeft(2, '0')}';
      cumulative += changes[key] ?? 0;
      points.add(AssetMonthPoint(month: key, cumulativeInvested: cumulative));
      cursor = DateTime(cursor.year, cursor.month + 1);
      guard += 1;
    }
    return points;
  }

  /* ------------------------- 待购 / 闲鱼转卖 / 购入支出 ------------------------- */

  /// 待购物品（需要但尚未购入），最新在前
  List<Item> wishlistItems() => items.where((it) => it.isWishlist).toList();

  /// 闲鱼在售（已挂出且未售出），最新在前
  List<Item> xianyuListedItems() => items.where((it) => it.isOnSale).toList();

  /// 已售出物品，按出售日期从近到远
  List<Item> soldItems() {
    final list = items.where((it) => it.sold).toList();
    list.sort((a, b) => (b.disposedAt ?? '').compareTo(a.disposedAt ?? ''));
    return list;
  }

  /// 闲鱼转卖统计：在售件数与标价合计、已售件数与到账合计、已售原值与回收率（%）。
  /// 回收率口径与 [disposalStats] 一致：只算填了到账金额的售出物品。
  ({int listedCount, double listedAsk, int soldCount, double soldIncome, double soldCost, int recoveryPct})
      xianyuStats() {
    final listed = xianyuListedItems();
    final sold = soldItems();
    final ask = listed.fold(0.0, (s, it) => s + (it.listingPrice ?? 0));
    final income = sold.fold(0.0, (s, it) => s + (it.disposalPrice ?? 0));
    final priced = sold.where((it) => it.disposalPrice != null).toList();
    final cost = priced.fold(0.0, (s, it) => s + it.value);
    final pct = cost > 0 ? (income / cost * 100).round() : 0;
    return (
      listedCount: listed.length,
      listedAsk: ask,
      soldCount: sold.length,
      soldIncome: income,
      soldCost: cost,
      recoveryPct: pct,
    );
  }

  /// 某分类下已使用的物品类型（按使用次数降序，同次数按名称）
  List<String> typesForCategory(String categoryId) {
    final counts = <String, int>{};
    for (final it in items) {
      if (it.categoryId != categoryId || it.typeName.isEmpty) continue;
      counts[it.typeName] = (counts[it.typeName] ?? 0) + 1;
    }
    final names = counts.keys.toList()
      ..sort((a, b) {
        final byCount = counts[b]!.compareTo(counts[a]!);
        return byCount != 0 ? byCount : a.compareTo(b);
      });
    return names;
  }

  /// 购入支出：本月 / 今年 / 累计的购入金额与件数，以及近 [recentMonths] 个月
  /// 每月的购入件数与金额（逐月补齐）。只算买过的物品，待购不计。
  PurchaseSpendStats purchaseSpendStats({int recentMonths = 12}) {
    final now = DateTime.now();
    final thisMonth = toISODate(now).substring(0, 7);
    final thisYear = thisMonth.substring(0, 4);
    final countByMonth = <String, int>{};
    final amountByMonth = <String, double>{};
    var month = 0.0;
    var monthCount = 0;
    var year = 0.0;
    var yearCount = 0;
    var total = 0.0;
    var totalCount = 0;
    for (final it in items) {
      if (it.isWishlist) continue;
      final date = it.purchaseDate;
      if (date == null || date.length < 7) continue;
      final month0 = date.substring(0, 7);
      final amount = it.value;
      countByMonth[month0] = (countByMonth[month0] ?? 0) + 1;
      amountByMonth[month0] = (amountByMonth[month0] ?? 0) + amount;
      total += amount;
      totalCount += 1;
      if (month0 == thisMonth) {
        month += amount;
        monthCount += 1;
      }
      if (month0.startsWith(thisYear)) {
        year += amount;
        yearCount += 1;
      }
    }
    final points = <PurchaseMonthPoint>[];
    var cursor = DateTime(now.year, now.month - (recentMonths - 1));
    for (var i = 0; i < recentMonths; i++) {
      final key = toISODate(cursor).substring(0, 7);
      points.add(PurchaseMonthPoint(
        month: key,
        count: countByMonth[key] ?? 0,
        amount: amountByMonth[key] ?? 0,
      ));
      cursor = DateTime(cursor.year, cursor.month + 1);
    }
    return PurchaseSpendStats(
      month: month,
      monthCount: monthCount,
      year: year,
      yearCount: yearCount,
      total: total,
      totalCount: totalCount,
      months: points,
    );
  }

  /* ------------------------- 整理建议引擎 ------------------------- */

  List<Suggestion> getSuggestions() {
    final idleLimit = settings.idleDays;
    final out = <Suggestion>[];

    for (final it in activeItems()) {
      final days = daysSinceLastUse(it);

      if (it.status == 'lent') {
        String? lastLend;
        for (final l in it.logs) {
          if (l.type == 'lend' && (lastLend == null || l.at.compareTo(lastLend) > 0)) lastLend = l.at;
        }
        final lendDays = lastLend != null ? (daysSince(lastLend) ?? 0) : days;
        if (lendDays >= 30) {
          out.add(Suggestion(
            key: 'lent-${it.id}',
            type: 'lent',
            severity: 'high',
            itemId: it.id,
            title: '「${it.name}」借出 $lendDays 天仍未归还',
            desc: '长期外借容易遗忘，建议联系对方确认归还时间，或登记为已归还。',
            actions: const ['return', 'view'],
          ));
        }
        continue;
      }

      if (it.status != 'idle' && days >= idleLimit) {
        out.add(Suggestion(
          key: 'idle-${it.id}',
          type: 'idle',
          severity: days >= idleLimit * 2 ? 'high' : 'medium',
          itemId: it.id,
          title: '「${it.name}」已 $days 天未使用',
          desc: '可以移到更低频的收纳区，或标记为闲置准备转赠、出售，为常用物品腾出位置。',
          actions: const ['mark_idle', 'log_use', 'view'],
        ));
      } else if (it.status == 'idle' && days >= 60) {
        out.add(Suggestion(
          key: 'idle2-${it.id}',
          type: 'idle',
          severity: 'medium',
          itemId: it.id,
          title: '闲置物品「${it.name}」已在库 $days 天',
          desc: '如果近半年都没有使用，建议处理掉：转赠、二手出售或回收。',
          actions: const ['mark_discarded', 'log_use', 'view'],
        ));
      }

      final end = warrantyEnd(it);
      if (end != null) {
        final endTime = DateTime.tryParse(end);
        if (endTime != null) {
          // 与 Web 版一致：按自然日计算保修剩余/超出天数
          final now = DateTime.now();
          final diff = DateTime(endTime.year, endTime.month, endTime.day)
              .difference(DateTime(now.year, now.month, now.day))
              .inDays;
          if (diff >= 0 && diff <= 30) {
            out.add(Suggestion(
              key: 'warranty-soon-${it.id}',
              type: 'warranty',
              severity: 'medium',
              itemId: it.id,
              title: '「${it.name}」保修将在 $diff 天后到期',
              desc: '保修截止 $end，到期前记得检查设备状态，必要时申请维修。',
              actions: const ['view'],
            ));
          } else if (diff < 0 && diff >= -60) {
            out.add(Suggestion(
              key: 'warranty-expired-${it.id}',
              type: 'warranty',
              severity: 'low',
              itemId: it.id,
              title: '「${it.name}」保修已过期 ${-diff} 天',
              desc: '保修已于 $end 结束，可以整理并归档相关票据，减少纸质留存。',
              actions: const ['view'],
            ));
          }
        }
      }
    }

    // 重复购买风险：同分类 + 名称去掉括号备注后相同
    final groups = <String, List<Item>>{};
    for (final it in activeItems()) {
      final key = '${it.categoryId}|${stripParens(it.name)}';
      groups.putIfAbsent(key, () => []).add(it);
    }
    groups.forEach((key, list) {
      if (list.length > 1) {
        final name = stripParens(list.first.name);
        out.add(Suggestion(
          key: 'dup-$key',
          type: 'duplicate',
          severity: 'low',
          itemIds: list.map((it) => it.id).toList(),
          name: name,
          title: '「$name」有 ${list.length} 件同类物品',
          desc: '合计 ${list.fold(0, (s, it) => s + it.quantity)} 件，建议保留状态最好的一件，其余处理掉。',
          actions: const ['view'],
        ));
      }
    });

    // 空间超载
    for (final space in spaces) {
      if (space.capacity <= 0) continue;
      final usage = spaceUsage(space.id);
      if (usage.pct != null && usage.pct! >= 90) {
        out.add(Suggestion(
          key: 'space-${space.id}',
          type: 'space',
          severity: usage.pct! >= 100 ? 'high' : 'medium',
          spaceId: space.id,
          title: '${spacePathLabel(space.id, ' · ')} 利用率 ${usage.pct}%',
          desc: '已放 ${usage.count} 件 / 容量 ${usage.capacity}，建议增加收纳单元或精简低频物品。',
          actions: const ['view_space', 'add_container'],
        ));
      }
    }

    // 未归位物品
    final unplaced = unplacedItems();
    if (unplaced.isNotEmpty) {
      final names = unplaced.take(4).map((it) => it.name).join('、');
      out.add(Suggestion(
        key: 'unplaced',
        type: 'unplaced',
        severity: unplaced.length >= 5 ? 'high' : 'medium',
        title: '${unplaced.length} 件物品还没有固定位置',
        desc:
            '$names${unplaced.length > 4 ? ' 等' : ''}，为它们指定收纳位置，下次就能快速找到。',
        actions: const ['open_unplaced'],
      ));
    }

    const weight = {'high': 0, 'medium': 1, 'low': 2};
    out.sort((a, b) => (weight[a.severity] ?? 3).compareTo(weight[b.severity] ?? 3));
    return out;
  }

  /// 日期差按自然日计算
  SiteStats siteStats() {
    final active = activeItems();
    final rooms = rootSpaces();
    final usages = rooms.map((r) => spaceUsage(r.id)).where((u) => u.pct != null).toList();
    final avgPct = usages.isEmpty
        ? 0
        : (usages.fold(0, (s, u) => s + u.pct!) / usages.length).round();
    return SiteStats(
      itemCount: active.length,
      quantity: totalQuantity(active),
      value: totalValue(active),
      unplaced: unplacedItems().length,
      spaceCount: spaces.length,
      roomCount: rooms.length,
      capacity: spaces.fold(0, (s, sp) => s + sp.capacity),
      avgPct: avgPct,
      suggestions: getSuggestions().length,
      images: items.where((it) => it.image != null && it.image!.isNotEmpty).length,
    );
  }
}

/// 去掉名称中的括号备注（重复判定用）
String stripParens(String name) =>
    name.replaceAll(RegExp('（.*?）|\\(.*?\\)'), '').trim();

class CategoryStatBuilder {
  CategoryStatBuilder(this.category);
  final Category category;
  int count = 0;
  int qty = 0;
  double value = 0;
}

class SpaceDepth {
  const SpaceDepth({required this.space, required this.depth});
  final Space space;
  final int depth;
}

class StatusCount {
  const StatusCount({required this.key, required this.label, required this.tone, required this.count});
  final String key;
  final String label;
  final String tone;
  final int count;
}

class UsageRankRow {
  const UsageRankRow({required this.item, required this.uses});
  final Item item;
  final int uses;
}

class YearStat {
  YearStat({required this.year});
  final String year;
  int count = 0;
  double value = 0;
}

/// 资产曲线的月度点
class AssetMonthPoint {
  const AssetMonthPoint({required this.month, required this.cumulativeInvested});
  final String month; // yyyy-MM
  final double cumulativeInvested;
}

/// 某个月的购入支出
class PurchaseMonthPoint {
  const PurchaseMonthPoint({required this.month, required this.count, required this.amount});
  final String month; // yyyy-MM
  final int count;
  final double amount;
}

/// 购入支出统计（本月 / 今年 / 累计 + 近 N 个月逐月）
class PurchaseSpendStats {
  const PurchaseSpendStats({
    required this.month,
    required this.monthCount,
    required this.year,
    required this.yearCount,
    required this.total,
    required this.totalCount,
    required this.months,
  });

  final double month;
  final int monthCount;
  final double year;
  final int yearCount;
  final double total;
  final int totalCount;
  final List<PurchaseMonthPoint> months;
}

class SiteStats {
  const SiteStats({
    required this.itemCount,
    required this.quantity,
    required this.value,
    required this.unplaced,
    required this.spaceCount,
    required this.roomCount,
    required this.capacity,
    required this.avgPct,
    required this.suggestions,
    required this.images,
  });
  final int itemCount;
  final int quantity;
  final double value;
  final int unplaced;
  final int spaceCount;
  final int roomCount;
  final int capacity;
  final int avgPct;
  final int suggestions;
  final int images;
}
