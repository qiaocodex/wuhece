/// Excel（.xlsx）只读解析：把工作簿里的每张非空工作表读成「表头 + 行」的
/// 文本表格，供 [csv.dart] 的 `mapCsvRows` 复用。
///
/// 只做导入所需的最小实现（zip + XML，依赖 archive / xml，四端可用）：
/// 共享字符串、内联字符串、富文本、数字、布尔、公式缓存值、稀疏单元格定位，
/// 以及按列名识别的日期列（Excel 把日期存成序列号）。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// 一张工作表读出的文本表格（rows[0] 为首个非空行，通常是表头）
class XlsxSheet {
  const XlsxSheet({required this.name, required this.rows});

  final String name;
  final List<List<String>> rows;

  /// 首个非空行之外的行数
  int get dataRows => rows.isEmpty ? 0 : rows.length - 1;
}

/// 解析 xlsx 字节，按工作簿顺序返回所有非空工作表。
/// 不是有效的 xlsx 时抛 [FormatException]。
List<XlsxSheet> readXlsxSheets(Uint8List bytes) {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    throw const FormatException('不是有效的 Excel 文件，请另存为 .xlsx 格式后再导入');
  }

  String? entry(String path) {
    for (final file in zip) {
      if (file.name != path) continue;
      final data = file.readBytes();
      if (data == null || data.isEmpty) return null;
      return utf8.decode(data, allowMalformed: true);
    }
    return null;
  }

  final workbook = _parse(entry('xl/workbook.xml'));
  if (workbook == null) throw const FormatException('Excel 文件结构不完整，无法读取工作表');

  // 工作表 → 文件路径 的对应关系（rels 里的 Target）
  final targetById = <String, String>{};
  final rels = _parse(entry('xl/_rels/workbook.xml.rels'));
  if (rels != null) {
    for (final rel in _children(rels.rootElement, 'Relationship')) {
      final id = rel.getAttribute('Id');
      final target = rel.getAttribute('Target');
      if (id != null && target != null) targetById[id] = target;
    }
  }

  final shared = _sharedStrings(entry('xl/sharedStrings.xml'));
  final sheets = <XlsxSheet>[];
  // <workbook><sheets><sheet name=… r:id=…/>…</sheets></workbook>
  final sheetList = _child(workbook.rootElement, 'sheets');
  if (sheetList == null) throw const FormatException('Excel 文件结构不完整，无法读取工作表');
  for (final sheet in _children(sheetList, 'sheet')) {
    // r:id 的前缀不固定，按本地名取
    String? relId;
    for (final attr in sheet.attributes) {
      if (attr.name.local == 'id') relId = attr.value;
    }
    final target = targetById[relId ?? ''];
    if (target == null) continue;
    final path = target.startsWith('/') ? target.replaceFirst('/xl/', '') : target;
    final text = entry('xl/$path');
    if (text == null) continue;
    final parsed = _readSheet(text, sheet.getAttribute('name') ?? 'Sheet${sheets.length + 1}', shared);
    if (parsed != null) sheets.add(parsed);
  }
  if (sheets.isEmpty) throw const FormatException('Excel 文件里没有可读取的工作表');
  return sheets;
}

/* ------------------------- 内部实现 ------------------------- */

XmlDocument? _parse(String? text) {
  if (text == null || text.isEmpty) return null;
  try {
    return XmlDocument.parse(text);
  } catch (_) {
    return null;
  }
}

/// 直接子元素中本地名为 [local] 的元素（忽略命名空间前缀）
Iterable<XmlElement> _children(XmlElement parent, String local) =>
    parent.childElements.where((e) => e.name.local == local);

XmlElement? _child(XmlElement parent, String local) {
  for (final e in parent.childElements) {
    if (e.name.local == local) return e;
  }
  return null;
}

/// 元素的直接文本
String _text(XmlElement e) => e.children.map((n) => n.value ?? '').join();

Iterable<XmlElement> _descendants(XmlElement e) sync* {
  for (final c in e.childElements) {
    yield c;
    yield* _descendants(c);
  }
}

/// 元素内所有 `t` 元素的文本拼接（富文本字符串会拆成多段）
String _allText(XmlElement e) => _descendants(e).where((d) => d.name.local == 't').map(_text).join();

List<String> _sharedStrings(String? text) {
  final doc = _parse(text);
  if (doc == null) return const [];
  return [for (final si in _children(doc.rootElement, 'si')) _allText(si)];
}

/// 单元格引用（如 `B12`）→ 列下标（A=0）；无法识别返回 null
int? _colIndex(String? ref) {
  if (ref == null || ref.isEmpty) return null;
  var col = 0;
  var i = 0;
  for (; i < ref.length; i++) {
    final code = ref.codeUnitAt(i);
    if (code >= 65 && code <= 90) {
      col = col * 26 + (code - 64);
    } else if (code >= 97 && code <= 122) {
      col = col * 26 + (code - 96);
    } else {
      break;
    }
  }
  return i == 0 ? null : col - 1;
}

String _cellText(XmlElement cell, List<String> shared) {
  if (cell.getAttribute('t') == 'inlineStr') {
    final inline = _child(cell, 'is');
    return inline == null ? '' : _allText(inline);
  }
  final value = _child(cell, 'v');
  final raw = value == null ? '' : _text(value).trim();
  if (raw.isEmpty) return '';
  switch (cell.getAttribute('t')) {
    case 's': // 共享字符串下标
      final index = int.tryParse(raw);
      return index != null && index >= 0 && index < shared.length ? shared[index] : '';
    case 'b': // 布尔
      return raw == '1' ? '是' : '否';
    case 'e': // 错误值（#N/A 等）
      return '';
    default: // 数字 / 公式结果 / ISO 日期文本
      return raw;
  }
}

/// 表头是否为日期列（Excel 把日期存成序列号，需要换算）
bool _isDateHeader(String header) => header.contains('日期') || header.contains('时间');

/// Excel 日期序列号 → `yyyy-MM-dd`；超出合理年份范围（1954–2119）原样返回
String _serialToDate(String text) {
  final serial = double.tryParse(text.trim());
  if (serial == null || serial < 20000 || serial > 80000) return text;
  // 1900 日期系统：序列号 1 = 1900-01-01（含 1900 闰年 bug，历元取 1899-12-30）
  final date = DateTime.utc(1899, 12, 30).add(Duration(microseconds: (serial * 86400 * 1000000).round()));
  String p(int n) => n.toString().padLeft(2, '0');
  return '${date.year}-${p(date.month)}-${p(date.day)}';
}

XlsxSheet? _readSheet(String xmlText, String name, List<String> shared) {
  final doc = _parse(xmlText);
  if (doc == null) return null;
  final sheetData = _child(doc.rootElement, 'sheetData');
  if (sheetData == null) return null;

  // 每行先按列下标摆放（Excel 会省略空单元格），再统一裁掉行尾空格
  final raw = <List<String?>>[];
  var width = 0;
  for (final row in _children(sheetData, 'row')) {
    final cells = <String?>[];
    var any = false;
    for (final cell in _children(row, 'c')) {
      final index = _colIndex(cell.getAttribute('r'));
      if (index == null || index > 10000) continue;
      final value = _cellText(cell, shared);
      if (value.isEmpty) continue;
      while (cells.length <= index) {
        cells.add(null);
      }
      cells[index] = value;
      any = true;
      if (index + 1 > width) width = index + 1;
    }
    if (any) raw.add(cells);
  }
  if (raw.isEmpty) return null;

  final dateColumns = <int>[
    for (var i = 0; i < width; i++)
      if (_isDateHeader(i < raw[0].length ? raw[0][i] ?? '' : '')) i,
  ];
  if (dateColumns.isNotEmpty) {
    for (final row in raw.skip(1)) {
      for (final i in dateColumns) {
        if (i < row.length && row[i] != null) row[i] = _serialToDate(row[i]!);
      }
    }
  }

  final rows = <List<String>>[];
  for (final cells in raw) {
    var end = cells.length;
    while (end > 0 && (cells[end - 1] ?? '').trim().isEmpty) {
      end--;
    }
    if (end == 0) continue;
    rows.add([for (var i = 0; i < end; i++) cells[i] ?? '']);
  }
  return rows.isEmpty ? null : XlsxSheet(name: name, rows: rows);
}
