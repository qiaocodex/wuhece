/// Excel（.xlsx）导入测试：在内存里生成工作簿，验证读取、物品表识别与入库。
/// 不依赖任何本地文件。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guiwu/services/item_import.dart';
import 'package:guiwu/services/xlsx_reader.dart';
import 'package:guiwu/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return AppStore(prefs)..load();
}

String _escape(String text) =>
    text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');

String _p2(int n) => n.toString().padLeft(2, '0');

String _iso(DateTime d) => '${d.year}-${_p2(d.month)}-${_p2(d.day)}';

/// 列下标 → Excel 列字母（0 → A，26 → AA）
String _col(int index) {
  var letters = '';
  var n = index;
  do {
    letters = String.fromCharCode(65 + n % 26) + letters;
    n = n ~/ 26 - 1;
  } while (n >= 0);
  return letters;
}

/// 一张工作表的 XML。null 表示空单元格（不输出，模拟 Excel 的稀疏存储）；
/// 数字按数字存，布尔按布尔存，其余文字在 [shared] 里能找到就走共享字符串，否则走内联字符串。
String _sheetXml(List<List<Object?>> rows, List<String> shared) {
  final buffer = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>');
  for (var r = 0; r < rows.length; r++) {
    buffer.write('<row r="${r + 1}">');
    for (var c = 0; c < rows[r].length; c++) {
      final value = rows[r][c];
      if (value == null) continue;
      final ref = '${_col(c)}${r + 1}';
      if (value is bool) {
        buffer.write('<c r="$ref" t="b"><v>${value ? 1 : 0}</v></c>');
      } else if (value is num) {
        buffer.write('<c r="$ref"><v>$value</v></c>');
      } else {
        final text = _escape(value.toString());
        final index = shared.indexOf(value.toString());
        if (index >= 0) {
          buffer.write('<c r="$ref" t="s"><v>$index</v></c>');
        } else {
          buffer.write('<c r="$ref" t="inlineStr"><is><t xml:space="preserve">$text</t></is></c>');
        }
      }
    }
    buffer.write('</row>');
  }
  buffer.write('</sheetData></worksheet>');
  return buffer.toString();
}

/// 生成一个最小可读的 xlsx（只含读取器会用到的几个部件）
Uint8List _xlsx(List<({String name, List<List<Object?>> rows})> sheets, {List<String> shared = const []}) {
  final archive = Archive();
  for (var i = 0; i < sheets.length; i++) {
    archive.addFile(ArchiveFile.bytes('xl/worksheets/sheet${i + 1}.xml', utf8.encode(_sheetXml(sheets[i].rows, shared))));
  }
  archive.addFile(ArchiveFile.bytes('xl/workbook.xml', utf8.encode(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      '${[
        for (var i = 0; i < sheets.length; i++) '<sheet name="${_escape(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
      ].join()}'
      '</sheets></workbook>')));
  archive.addFile(ArchiveFile.bytes('xl/_rels/workbook.xml.rels', utf8.encode(
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[
        for (var i = 0; i < sheets.length; i++)
          '<Relationship Id="rId${i + 1}" '
              'Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" '
              'Target="worksheets/sheet${i + 1}.xml"/>',
      ].join()}'
      '</Relationships>')));
  if (shared.isNotEmpty) {
    archive.addFile(ArchiveFile.bytes('xl/sharedStrings.xml', utf8.encode(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'count="${shared.length}" uniqueCount="${shared.length}">'
        '${shared.map((s) => '<si><t>${_escape(s)}</t></si>').join()}'
        '</sst>')));
  }
  return ZipEncoder().encodeBytes(archive);
}

/// Excel 1900 日期系统的序列号换算（与读取器一致，用来算期望值）
String _serialDate(int serial) => _iso(DateTime.utc(1899, 12, 30).add(Duration(days: serial)));

void main() {
  group('xlsx 读取', () {
    test('共享字符串 / 内联字符串 / 数字 / 布尔 / 稀疏单元格', () {
      final bytes = _xlsx(
        [
          (
            name: '物品总表',
            rows: [
              [null, '物品名称', '数量', '是否挂闲鱼', null],
              [1, '保温杯', 2, true],
              [2, '带 <尖> 括号 & 和号', null, false],
            ],
          ),
        ],
        shared: ['物品名称', '数量', '保温杯'],
      );
      final sheets = readXlsxSheets(bytes);
      expect(sheets, hasLength(1));
      expect(sheets.single.name, '物品总表');
      expect(sheets.single.dataRows, 2);
      final rows = sheets.single.rows;
      // 首列首个单元格是空的，行首保留占位；行尾空单元格裁掉
      expect(rows[0], ['', '物品名称', '数量', '是否挂闲鱼']);
      expect(rows[1], ['1', '保温杯', '2', '是']);
      expect(rows[2], ['2', '带 <尖> 括号 & 和号', '', '否']);
    });

    test('日期列把 Excel 序列号换成日期；其他列的数字不动', () {
      final bytes = _xlsx([
        (
          name: 'Sheet1',
          rows: [
            ['物品名称', '购买日期', '出售日期', '购入金额'],
            ['相机', 43961, 45810, 45000],
            ['镜头', '2024-01-05', null, 199],
          ],
        ),
      ]);
      final rows = readXlsxSheets(bytes).single.rows;
      expect(_serialDate(43961), '2020-05-10');
      expect(rows[1], ['相机', '2020-05-10', _serialDate(45810), '45000']);
      expect(rows[2], ['镜头', '2024-01-05', '', '199']);
    });

    test('不是 xlsx 的文件 / 结构不完整的文件给出提示', () {
      expect(
        () => readXlsxSheets(Uint8List.fromList('这不是压缩包'.codeUnits)),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('Excel'))),
      );
      // 是 zip 但没有 workbook.xml
      final archive = Archive()..addFile(ArchiveFile.bytes('hello.txt', utf8.encode('hi')));
      expect(() => readXlsxSheets(ZipEncoder().encodeBytes(archive)), throwsA(isA<FormatException>()));
    });
  });

  group('物品表识别与导入', () {
    test('只认带「物品名称」表头且有数据的表；「需要暂未购入」表推断为待购', () {
      final bytes = _xlsx([
        (
          name: '物品总表',
          rows: [
            ['我的物品清单（示例）'], // 表头上方的标题行
            ['序号', '物品名称', '物品类型', '是否还在使用', '入手渠道', '购入金额'],
            [1, '保温杯', '水杯', '是', '京东', 179],
            [2, '空气炸锅', '小家电', '否', '线下', 599],
          ],
        ),
        (
          name: '需要暂未购入物品表',
          rows: [
            ['序号', '物品名称', '物品类型', '购入金额'],
            [1, '显示器', '显示器', 2500],
          ],
        ),
        (
          name: '订阅产品表', // 没有「物品名称」列，不是物品表
          rows: [
            ['名称', '订阅类型', '价格'],
            ['某云盘会员', '年付', 199],
          ],
        ),
        (
          name: '只有表头',
          rows: [
            ['序号', '物品名称'],
          ],
        ),
      ]);

      final sheets = readXlsxSheets(bytes);
      expect(sheets.map((s) => s.name), ['物品总表', '需要暂未购入物品表', '订阅产品表', '只有表头']);

      final tables = itemTablesFromSheets(sheets);
      expect(tables.map((t) => t.name), ['物品总表', '需要暂未购入物品表']);
      expect(tables[0].header, ['序号', '物品名称', '物品类型', '是否还在使用', '入手渠道', '购入金额']);
      expect(tables[0].rows, hasLength(2));
      expect(tables[0].statusHint, isNull);
      expect(tables[1].statusHint, 'wishlist');

      final drafts = draftItems(tables);
      expect(drafts.map((d) => d.name), ['保温杯', '空气炸锅', '显示器']);
      expect(drafts[0].status, 'in_use');
      expect(drafts[0].typeName, '水杯');
      expect(drafts[0].purchaseChannel, '京东');
      expect(drafts[0].price, 179);
      expect(drafts[1].status, 'idle');
      expect(drafts[2].status, 'wishlist');
    });

    test('表里没有分类列时归到「其他」，不会落进第一个分类', () async {
      final store = await _freshStore();
      final bytes = _xlsx([
        (
          name: '物品总表',
          rows: [
            ['物品名称', '购入金额'],
            ['没写分类的台灯', 45],
          ],
        ),
      ]);
      final items = buildItems(draftItems(readItemTables('模板.xlsx', bytes)), store);
      expect(store.getCategory(items.single.categoryId)?.name, '其他');

      // 写了分类的照常按名查找 / 创建（相邻字符串拼出换行，避免源码里出现真实的换行）
      final csv = Uint8List.fromList(utf8.encode(['物品名称,分类,单价', '台灯,灯具,45', ''].join('\n')));
      final withCategory = buildItems(draftItems(readItemTables('x.csv', csv)), store);
      expect(store.getCategory(withCategory.single.categoryId)?.name, '灯具');

      // 分类列表里没有「其他」时补建一个
      final fresh = await _freshStore();
      fresh.categories.removeWhere((c) => c.id != 'cat-books');
      final noOther = buildItems(draftItems(readItemTables('模板.xlsx', bytes)), fresh);
      expect(fresh.getCategory(noOther.single.categoryId)?.name, '其他');
    });

    test('readItemTables：xlsx 读工作表，CSV 按 UTF-8 文本，读不了时给出提示', () {
      final xlsx = _xlsx([
        (name: '物品总表', rows: [
          ['物品名称'],
          ['台灯'],
        ]),
      ]);
      // 扩展名不区分大小写
      expect(readItemTables('物品模板.XLSX', xlsx).single.rows, [
        ['台灯'],
      ]);

      final csvBytes = Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('物品名称,购入金额\n台灯,45')]);
      final csvTable = readItemTables('物品.csv', csvBytes).single;
      expect(csvTable.name, '物品.csv');
      expect(csvTable.header, ['物品名称', '购入金额']);
      expect(csvTable.rows, [
        ['台灯', '45'],
      ]);

      // GBK 编码的 CSV（「中文」）：不是 UTF-8
      expect(
        () => readItemTables('物品.csv', Uint8List.fromList([0xD6, 0xD0, 0xCE, 0xC4])),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('UTF-8'))),
      );
      // 根本不是 xlsx
      expect(() => readItemTables('物品.xlsx', Uint8List.fromList([1, 2, 3, 4])), throwsA(isA<FormatException>()));
      // 是 xlsx 但里面没有物品表
      final noTable = _xlsx([
        (name: '空壳', rows: [
          ['随便', '写点'],
          ['a', 'b'],
        ]),
      ]);
      expect(
        () => readItemTables('x.xlsx', noTable),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('物品名称'))),
      );
      // CSV 只有表头
      expect(
        () => readItemTables('x.csv', Uint8List.fromList(utf8.encode('物品名称,购入金额\n'))),
        throwsA(isA<FormatException>()),
      );
    });

    test('Excel 里只写「名称」的表不算物品表；CSV 的「名称」仍然可导入', () {
      final xlsx = _xlsx([
        (
          name: '订阅产品表',
          rows: [
            ['名称', '订阅类型', '价格'],
            ['某云盘会员', '年付', 199],
          ],
        ),
      ]);
      expect(() => readItemTables('模板.xlsx', xlsx), throwsA(isA<FormatException>()));

      // 旧版（Web 版）导出的 CSV 表头是「名称」
      final csv = Uint8List.fromList(utf8.encode('名称,单价,数量\n保温杯,99,2\n'));
      final drafts = draftItems(readItemTables('旧导出.csv', csv));
      expect(drafts.single.name, '保温杯');
      expect(drafts.single.price, 99);
      expect(drafts.single.quantity, 2);
    });

    test('导入入库：新字段齐全，日期列正确，售出的不再算在售', () async {
      final store = await _freshStore();
      final before = store.items.length;
      final bytes = _xlsx([
        (
          name: '物品总表',
          rows: [
            ['物品名称', '物品类型', '配置', '用处', '入手渠道', '购买日期', '购入金额', '是否挂闲鱼', '在售价格', '是否已售出', '出售日期', '售出到账金额'],
            ['头戴式测试耳机', '耳机', '黑色', '通勤', '京东', 45321, 1899, '是', 1200, '否', null, null],
            ['测试平板', '平板', '64G', '看剧', '京东', 45000, 2588, '是', 900, '是', 45810, 650],
          ],
        ),
      ]);
      final tables = readItemTables('物品模板.xlsx', bytes);
      final drafts = draftItems(tables);
      final count = store.addItemsBulk(buildItems(drafts, store));
      expect(count, 2);
      expect(store.items.length, before + 2);

      final onSale = store.items.firstWhere((it) => it.name == '头戴式测试耳机');
      expect(onSale.typeName, '耳机');
      expect(onSale.spec, '黑色');
      expect(onSale.purpose, '通勤');
      expect(onSale.purchaseChannel, '京东');
      expect(onSale.price, 1899);
      expect(onSale.purchaseDate, _serialDate(45321));
      expect(onSale.xianyuListed, true);
      expect(onSale.listingPrice, 1200);
      expect(onSale.isOnSale, true);
      expect(onSale.sold, false);
      expect(onSale.disposedAt, isNull);

      final sold = store.items.firstWhere((it) => it.name == '测试平板');
      expect(sold.sold, true);
      expect(sold.status, 'discarded');
      expect(sold.xianyuListed, false); // 已售出，不再在售
      expect(sold.disposedAt, _serialDate(45810));
      expect(sold.disposalPrice, 650);
    });
  });
}
