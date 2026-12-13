/// 物品表格导入：CSV 文本 / Excel 工作表 → 物品草稿 → 待入库的 Item
///
/// 无论来源是 CSV 还是 xlsx，最终都转成「表头 + 行」交给 csv.dart 的
/// [mapCsvRows] 映射，两条路径的列名识别与取值规则完全一致。
library;

import 'dart:convert';
import 'dart:typed_data';

import '../models/models.dart';
import '../store/app_store.dart';
import 'csv.dart';
import 'dates.dart';
import 'id.dart';
import 'xlsx_reader.dart';

/// 一张可导入的物品表（表头已定位）
class ItemTable {
  const ItemTable({required this.name, required this.header, required this.rows, this.statusHint});

  /// 来源名称（文件名或工作表名），用于展示
  final String name;
  final List<String> header;
  final List<List<String>> rows;

  /// 按来源推断的状态（如 Excel 的「需要暂未购入」表 → 待购），
  /// 仅在行里没有明确状态时使用
  final String? statusHint;
}

/// 表头里是否有物品名称列。
/// [strict] 时只认「物品名称」（Excel 工作表用）：模板里的「订阅产品表」等也叫「名称」，
/// 放宽会把它当成物品表；CSV 沿用原有别名，旧版导出的「名称」照样能导入。
bool _hasNameColumn(List<String> header, {bool strict = false}) {
  final normalized = header.map(normalizeHeader).toSet();
  final aliases = strict ? const ['物品名称', 'name', 'itemname'] : kCsvColumns['name']!;
  return aliases.any((alias) => normalized.contains(normalizeHeader(alias)));
}

/// 在前几行里定位表头（兼容表格上方有标题行的情况）；找不到返回 -1
int _findHeaderIndex(List<List<String>> rows, {bool strict = false}) {
  for (var i = 0; i < rows.length && i < 5; i++) {
    if (_hasNameColumn(rows[i], strict: strict)) return i;
  }
  return -1;
}

/// 按来源名称推断状态：只有「需要暂未购入」这类表能确定是待购
String? _statusHint(String sourceName) {
  if (sourceName.contains('暂未购入') || sourceName.contains('待购') || sourceName.contains('想要')) {
    return 'wishlist';
  }
  return null;
}

/// 解析用户选中的文件，返回其中可导入的物品表。
/// 按扩展名区分：.xlsx 读所有带数据的工作表，其余按 CSV 文本处理。
/// 文件无法读取或没有可导入内容时抛 [FormatException]。
List<ItemTable> readItemTables(String fileName, Uint8List bytes) {
  if (fileName.toLowerCase().endsWith('.xlsx')) {
    final tables = itemTablesFromSheets(readXlsxSheets(bytes));
    if (tables.isEmpty) {
      throw const FormatException('Excel 里没有找到带数据的物品表（需要「物品名称」表头和至少一行数据）');
    }
    return tables;
  }
  String text;
  try {
    text = utf8.decode(bytes);
  } on FormatException {
    throw const FormatException('文件不是 UTF-8 编码，无法识别中文。'
        '请在 Excel 里「另存为 CSV UTF-8」，或直接导入 .xlsx 文件');
  }
  return [itemTableFromCsv(text, name: fileName)];
}

/// 从已解析的工作表里挑出物品表（有「物品名称」列且有数据行），保持原顺序
List<ItemTable> itemTablesFromSheets(List<XlsxSheet> sheets) {
  final tables = <ItemTable>[];
  for (final sheet in sheets) {
    final index = _findHeaderIndex(sheet.rows, strict: true);
    if (index < 0 || index + 1 >= sheet.rows.length) continue;
    tables.add(ItemTable(
      name: sheet.name,
      header: sheet.rows[index],
      rows: sheet.rows.sublist(index + 1),
      statusHint: _statusHint(sheet.name),
    ));
  }
  return tables;
}

/// CSV 文本 → 物品表（没有数据行或缺「物品名称」列时抛 FormatException）
ItemTable itemTableFromCsv(String text, {String name = 'CSV'}) {
  final rows = parseCSV(text);
  if (rows.length < 2) throw const FormatException('表格里没有可导入的数据');
  final index = _findHeaderIndex(rows);
  if (index < 0) throw const FormatException('表格缺少「物品名称」列');
  return ItemTable(
    name: name,
    header: rows[index],
    rows: rows.sublist(index + 1),
    statusHint: _statusHint(name),
  );
}

/// 物品表 → 草稿（每张表按自己的表头映射，列顺序可以不同）
List<CsvRowDraft> draftItems(List<ItemTable> tables) =>
    [for (final table in tables) ...mapCsvRows(table.header, table.rows, statusHint: table.statusHint)];

/// 草稿 → 待入库物品（分类按名查找或创建；时间戳统一）
List<Item> buildItems(List<CsvRowDraft> drafts, AppStore store) {
  final now = nowIso();
  return [
    for (final d in drafts)
      Item(
        id: uid('it'),
        name: d.name,
        categoryId: _categoryId(store, d.categoryName),
        spaceId: d.spaceId,
        tags: d.tags,
        quantity: d.quantity,
        price: d.price,
        purchaseDate: d.purchaseDate,
        warrantyMonths: d.warrantyMonths,
        status: d.status,
        note: d.note,
        disposedAt: d.disposedAt,
        disposalPrice: d.disposalPrice,
        createdAt: now,
        updatedAt: now,
        typeName: d.typeName,
        spec: d.spec,
        purpose: d.purpose,
        purchaseChannel: d.purchaseChannel,
        xianyuListed: d.xianyuListed,
        listingPrice: d.listingPrice,
        sold: d.sold,
      ),
  ];
}

/// 行里的分类名 → 分类 id。表里没有分类列（如「物品模板」）时归到「其他」，
/// 而不是随手落进第一个分类。
String _categoryId(AppStore store, String? name) {
  final clean = (name ?? '').trim();
  if (clean.isNotEmpty) return store.ensureCategory(clean) ?? 'cat-other';
  for (final c in store.categories) {
    if (c.id == 'cat-other' || c.name == '其他' || c.name == '未分类') return c.id;
  }
  return store.ensureCategory('其他') ?? 'cat-other';
}
