/// CSV 解析与生成（对应 Web 版 utils.js 的 parseCSV / toCSV 及 settings.js 的导入映射）
///
/// v1.8 起导出列与「物品模板」对齐：新增 物品类型 / 配置 / 购入渠道 / 用处 /
/// 是否挂闲鱼 / 在售价格 / 是否已售出 / 出售日期 / 售出到账金额 等列；导入同时
/// 接受模板表头与原有列名。Excel 导入（xlsx_reader.dart）把工作表转成同样的
/// 「表头 + 行」后复用这里的 [mapCsvRows]。
library;

import '../models/models.dart';
import '../store/app_store.dart';
import 'format.dart';

/// 解析 CSV 文本（支持引号包裹、换行、BOM）
List<List<String>> parseCSV(String text) {
  final clean = text.replaceFirst(RegExp(r'^\ufeff'), '');
  final rows = <List<String>>[];
  var row = <String>[];
  final field = StringBuffer();
  var quoted = false;

  for (var i = 0; i < clean.length; i++) {
    final ch = clean[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < clean.length && clean[i + 1] == '"') {
          field.write('"');
          i += 1;
        } else {
          quoted = false;
        }
      } else {
        field.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == ',') {
      row.add(field.toString());
      field.clear();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < clean.length && clean[i + 1] == '\n') i += 1;
      row.add(field.toString());
      if (row.any((cell) => cell.trim().isNotEmpty)) rows.add(row);
      row = <String>[];
      field.clear();
    } else {
      field.write(ch);
    }
  }
  row.add(field.toString());
  if (row.any((cell) => cell.trim().isNotEmpty)) rows.add(row);
  return rows;
}

/// 生成 CSV 文本
String toCSV(List<List<Object?>> rows) {
  return rows.map((row) {
    return row.map((cell) {
      final text = cell?.toString() ?? '';
      return RegExp(r'[",\n]').hasMatch(text) ? '"${text.replaceAll('"', '""')}"' : text;
    }).join(',');
  }).join('\r\n');
}

/// 导入时的列别名（原有列名全部保留，并加入「物品模板」的表头）
const Map<String, List<String>> kCsvColumns = {
  'name': ['名称', '物品名称', 'name'],
  'category': ['分类', '类别', 'category'],
  'typeName': ['物品类型', '类型', 'typename'],
  'spec': ['配置', '规格', 'spec'],
  'purpose': ['用处', '用途', 'purpose'],
  'space': ['存放位置', '位置', '空间', 'location'],
  'quantity': ['数量', 'quantity'],
  'price': ['单价', '价格', '价值', '购入价格', '购入金额', '金额', 'price'],
  'purchaseChannel': ['购入渠道', '入手渠道', '购买渠道', '渠道', 'channel'],
  'purchaseDate': ['购入日期', '购买日期', '日期', 'purchasedate'],
  'warranty': ['保修期(月)', '保修期', '保修月数', 'warranty'],
  'status': ['状态', 'status'],
  'inUse': ['是否还在使用', '还在使用', '是否在用', '是否使用中'],
  'xianyuListed': ['是否挂闲鱼', '挂闲鱼', '闲鱼在售'],
  'listingPrice': ['在售价格', '挂售价格', '售价'],
  'sold': ['是否已售出', '已售出', '是否卖出', '已卖出'],
  'soldAt': ['出售日期', '卖出日期', '售出日期'],
  'soldPrice': ['售出到账金额', '到账金额', '出售金额', '售出金额'],
  'tags': ['标签', 'tags'],
  'note': ['备注', 'note'],
  'disposedAt': ['处置日期', 'disposedate'],
  'disposalPrice': ['残值', '残值(元)', 'disposalprice'],
};

/// 状态列的取值 → 状态键（中英文都认；不区分大小写）
const Map<String, String> kCsvStatus = {
  '在用': 'in_use',
  '使用中': 'in_use',
  'in_use': 'in_use',
  '闲置': 'idle',
  'idle': 'idle',
  '借出': 'lent',
  'lent': 'lent',
  '待购': 'wishlist',
  '想要': 'wishlist',
  'wishlist': 'wishlist',
  '已处理': 'discarded',
  '已处置': 'discarded',
  'discarded': 'discarded',
};

/// 导出表头（原有列全部保留；「名称」「单价」按模板改叫「物品名称」「购入价格」）
const List<String> kExportHeader = [
  '序号', '物品名称', '分类', '物品类型', '配置', '存放位置', '数量', '购入价格', '总价值',
  '购入渠道', '购入日期', '用处', '保修期(月)', '状态', '是否还在使用', '是否挂闲鱼',
  '在售价格', '是否已售出', '出售日期', '售出到账金额', '标签', '备注', '处置日期', '残值(元)',
];

/// 表头归一化：去空白、全角括号转半角、转小写（别名与表头都比较归一化后的值）
String normalizeHeader(String raw) => raw
    .trim()
    .toLowerCase()
    .replaceAll('（', '(')
    .replaceAll('）', ')')
    .replaceAll(RegExp(r'\s+'), '');

/// 是 / 否 类单元格 → true / false；空白或无法识别返回 null
///
/// 先判否定再判肯定，避免「未售出」因为含「售出」被当成肯定。
bool? parseYesNo(String raw) {
  final text = raw.trim().toLowerCase();
  if (text.isEmpty) return null;
  const no = ['否', '无', 'n', 'no', 'false', '×', '✗', '0', '未售', '未挂', '未卖', '下架'];
  const yes = ['是', '有', 'y', 'yes', 'true', '√', '✓', '1', '已售', '售出', '卖出', '在售', '已挂', '挂了'];
  if (no.any(text.contains)) return false;
  if (yes.any(text.contains)) return true;
  return null;
}

/// CSV 导入的一行解析结果
class CsvRowDraft {
  CsvRowDraft({
    required this.name,
    required this.categoryName,
    required this.spaceId,
    required this.quantity,
    required this.price,
    required this.purchaseDate,
    required this.warrantyMonths,
    required this.status,
    required this.tags,
    required this.note,
    this.disposedAt,
    this.disposalPrice,
    this.typeName = '',
    this.spec = '',
    this.purpose = '',
    this.purchaseChannel = '',
    this.xianyuListed = false,
    this.listingPrice,
    this.sold = false,
  });

  final String name;
  final String categoryName;
  final String? spaceId;
  final int quantity;
  final double price;
  final String? purchaseDate;
  final int warrantyMonths;
  final String status;
  final List<String> tags;
  final String note;

  /// 处置信息（可选）
  final String? disposedAt;
  final double? disposalPrice;

  /// v1.8 扩展字段
  final String typeName;
  final String spec;
  final String purpose;
  final String purchaseChannel;
  final bool xianyuListed;
  final double? listingPrice;
  final bool sold;
}

double _toNumber(String value) {
  final n = double.tryParse(value.replaceAll(RegExp(r'[¥￥,\s]'), ''));
  return n ?? 0;
}

/// 空白或无法解析返回 null
double? _optNumber(String value) {
  final clean = value.replaceAll(RegExp(r'[¥￥,\s]'), '');
  if (clean.isEmpty) return null;
  return double.tryParse(clean);
}

/// `2024.3.5` / `2024/3/5` / `2024年3月5日` / `2024-03-05 14:00` → `2024-03-05`
String? normalizeDate(String raw) {
  final text = raw
      .trim()
      .replaceAll(RegExp(r'[年月./]'), '-')
      .replaceAll(RegExp(r'日'), '');
  final m = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})').firstMatch(text);
  if (m == null) return null;
  String p(String s) => s.padLeft(2, '0');
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  // 月份 / 日期超出范围视为无效，不猜
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  return '${m.group(1)}-${p(m.group(2)!)}-${p(m.group(3)!)}';
}

/// 按路径标签匹配空间（完全匹配 → 末段名称匹配）
Space? resolveSpaceByLabel(String label) {
  final parts = label.split('/').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  if (parts.isEmpty) return null;
  final target = parts.join(' / ');
  for (final s in AppStore.instance.spaces) {
    if (AppStore.instance.spacePathLabel(s.id) == target) return s;
  }
  Space? byName;
  for (final s in AppStore.instance.spaces) {
    if (s.name == parts.last) {
      byName = s;
      break;
    }
  }
  return byName;
}

/// 把表格行映射为物品草稿（缺少「物品名称」列时抛 FormatException）
///
/// 状态优先级：已售出（→ 已处理）>「状态」列 > [statusHint]（按来源推断，如
/// Excel 的「需要暂未购入」表 → 待购）>「是否还在使用」（是=在用，否=闲置）。
/// 已售出时，出售日期 / 售出到账金额写入处置字段。
List<CsvRowDraft> mapCsvRows(List<String> header, List<List<String>> rows, {String? statusHint}) {
  final normalizedHeader = header.map(normalizeHeader).toList();
  final index = <String, int>{};
  kCsvColumns.forEach((key, aliases) {
    index[key] = normalizedHeader.indexWhere((h) => aliases.any((a) => normalizeHeader(a) == h));
  });
  if ((index['name'] ?? -1) < 0) {
    throw const FormatException('表格缺少「物品名称」列');
  }

  String cell(List<String> row, String key) {
    final i = index[key] ?? -1;
    if (i < 0 || i >= row.length) return '';
    return row[i].trim();
  }

  final result = <CsvRowDraft>[];
  for (final row in rows) {
    final name = cell(row, 'name');
    if (name.isEmpty) continue;
    final space = resolveSpaceByLabel(cell(row, 'space'));
    final qty = _toNumber(cell(row, 'quantity')).round();
    final price = _toNumber(cell(row, 'price'));

    final sold = parseYesNo(cell(row, 'sold')) == true;
    var status = kCsvStatus[cell(row, 'status').toLowerCase()] ?? statusHint;
    status ??= switch (parseYesNo(cell(row, 'inUse'))) {
      true => 'in_use',
      false => 'idle',
      null => 'in_use',
    };
    if (sold) status = 'discarded'; // 售出即已处理

    final soldAt = normalizeDate(cell(row, 'soldAt'));
    final disposeAt = normalizeDate(cell(row, 'disposedAt'));
    final soldPrice = _optNumber(cell(row, 'soldPrice'));
    final salvage = _optNumber(cell(row, 'disposalPrice'));
    final disposed = status == 'discarded';

    result.add(CsvRowDraft(
      name: name,
      categoryName: cell(row, 'category'),
      spaceId: space?.id,
      quantity: qty < 1 ? 1 : qty,
      price: price < 0 ? 0 : price,
      purchaseDate: normalizeDate(cell(row, 'purchaseDate')),
      warrantyMonths: max0(_toNumber(cell(row, 'warranty')).round()),
      status: status,
      tags: parseTags(cell(row, 'tags').replaceAll(RegExp(r'\s*/\s*'), '，')),
      note: cell(row, 'note'),
      disposedAt: disposed ? (sold ? (soldAt ?? disposeAt) : (disposeAt ?? soldAt)) : null,
      disposalPrice: disposed ? (sold ? (soldPrice ?? salvage) : (salvage ?? soldPrice)) : null,
      typeName: cell(row, 'typeName'),
      spec: cell(row, 'spec'),
      purpose: cell(row, 'purpose'),
      purchaseChannel: cell(row, 'purchaseChannel'),
      xianyuListed: parseYesNo(cell(row, 'xianyuListed')) == true,
      listingPrice: _optNumber(cell(row, 'listingPrice')),
      sold: sold,
    ));
  }
  return result;
}

int max0(int n) => n < 0 ? 0 : n;

/// 导出物品清单 CSV（带 BOM，Excel 直接打开不乱码）
String buildItemsCsv() {
  final store = AppStore.instance;
  var seq = 0;
  final rows = store.items.map<List<Object?>>((it) {
    final cat = store.getCategory(it.categoryId);
    seq += 1;
    return [
      seq,
      it.name,
      cat?.name ?? '未分类',
      it.typeName,
      it.spec,
      it.spaceId != null ? store.spacePathLabel(it.spaceId) : '未归位',
      it.quantity,
      it.price,
      it.value,
      it.purchaseChannel,
      it.purchaseDate ?? '',
      it.purpose,
      it.warrantyMonths,
      kStatusMeta[it.status]?.label ?? it.status,
      (it.status == 'in_use' || it.status == 'lent') ? '是' : '否',
      it.xianyuListed ? '是' : '否',
      it.listingPrice ?? '',
      it.sold ? '是' : '否',
      it.sold ? (it.disposedAt ?? '') : '',
      it.sold ? (it.disposalPrice ?? '') : '',
      it.tags.join(' / '),
      it.note,
      it.disposedAt ?? '',
      it.disposalPrice ?? '',
    ];
  }).toList();
  return '\ufeff${toCSV([kExportHeader, ...rows])}';
}
