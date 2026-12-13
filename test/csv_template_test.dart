/// CSV 导入导出测试：按「物品模板」的 15 列导入、是/否 取值、已售出映射、
/// 导出再导入往返、旧列名兼容
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:guiwu/services/csv.dart';
import 'package:guiwu/services/item_import.dart';
import 'package:guiwu/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 「物品模板.xlsx」物品总表的表头（15 列，原样）
const _templateHeader = '序号,物品名称,物品类型,配置,用处,备注,是否还在使用,入手渠道,购买日期,购入金额,'
    '是否挂闲鱼,在售价格,是否已售出,出售日期,售出到账金额';

/// 模板其余物品表的表头（13 列，没有购买日期）
const _templateViewHeader = '序号,物品名称,物品类型,配置,用处,备注,是否还在使用,入手渠道,购入金额,'
    '是否挂闲鱼,在售价格,是否已售出,出售日期,售出到账金额';

Future<AppStore> _freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return AppStore(prefs)..load();
}

List<CsvRowDraft> _drafts(String csv) {
  final rows = parseCSV(csv);
  return mapCsvRows(rows.first, rows.sublist(1));
}

void main() {
  group('物品模板导入', () {
    test('15 列原样导入：类型 / 配置 / 用处 / 渠道 / 日期 / 挂闲鱼', () {
      final drafts = _drafts('$_templateHeader\n'
          '1,索尼 WH-1000XM4,耳机,黑色,通勤降噪,保修卡在抽屉,是,京东,2024年3月5日,1899,是,1200,否,,\n'
          '2,炖锅,锅具,,煲汤,,是,线下门店,,199,否,,否,,\n'
          '3,旧台灯,,,照明用,,否,淘宝,2023/6/1,88,否,,否,,');

      final d = drafts[0];
      expect(d.name, '索尼 WH-1000XM4');
      expect(d.typeName, '耳机');
      expect(d.spec, '黑色');
      expect(d.purpose, '通勤降噪');
      expect(d.note, '保修卡在抽屉');
      expect(d.status, 'in_use'); // 是否还在使用 = 是
      expect(d.purchaseChannel, '京东');
      expect(d.purchaseDate, '2024-03-05');
      expect(d.price, 1899);
      expect(d.xianyuListed, true);
      expect(d.listingPrice, 1200);
      expect(d.sold, false);
      expect(d.disposedAt, isNull);

      expect(drafts[1].status, 'in_use');
      expect(drafts[1].listingPrice, isNull);
      expect(drafts[1].purchaseDate, isNull);
      expect(drafts[2].status, 'idle'); // 是否还在使用 = 否
    });

    test('已售出 = 是 → 已处理，出售日期与到账金额写入处置字段', () async {
      final store = await _freshStore();
      final drafts = _drafts('$_templateHeader\n'
          '1,iPad Air 3,平板,64G,看剧,,否,京东,2023-06-01,2588,是,900,是,2025-08-08,650\n'
          '2,旧风扇,,,,,否,,,,,,是,,');
      final d = drafts[0];
      expect(d.sold, true);
      expect(d.status, 'discarded');
      expect(d.disposedAt, '2025-08-08');
      expect(d.disposalPrice, 650);

      // 入库后：售出为真，且不再算在售
      final items = buildItems(drafts, store);
      store.addItemsBulk(items);
      expect(items[0].sold, true);
      expect(items[0].status, 'discarded');
      expect(items[0].xianyuListed, false);
      expect(items[0].isOnSale, false);
      // 没填出售日期 / 到账金额
      expect(drafts[1].sold, true);
      expect(drafts[1].disposedAt, isNull);
      expect(drafts[1].disposalPrice, isNull);
    });

    test('13 列的视图表（没有购买日期）同样可导入', () {
      final drafts = _drafts('$_templateViewHeader\n'
          '1,Kindle,电子书阅读器,8G,看小说,,否,京东,998,是,300,否,,');
      expect(drafts.single.typeName, '电子书阅读器');
      expect(drafts.single.xianyuListed, true);
      expect(drafts.single.listingPrice, 300);
      expect(drafts.single.purchaseDate, isNull);
    });
  });

  group('是 / 否 取值', () {
    test('各种写法都能识别，空白算未填', () {
      for (final yes in ['是', '√', '✓', 'y', 'Y', 'yes', 'true', '1', '有', '已售出', '在售', '已挂']) {
        expect(parseYesNo(yes), true, reason: yes);
      }
      for (final no in ['否', '×', '✗', 'n', 'N', 'no', 'false', '0', '无', '未售出', '未挂', '下架']) {
        expect(parseYesNo(no), false, reason: no);
      }
      expect(parseYesNo(''), isNull);
      expect(parseYesNo('  '), isNull);
      expect(parseYesNo('随便写的'), isNull);
    });

    test('「未售出」不会被当成「售出」', () {
      final drafts = _drafts('物品名称,是否已售出\n相机,未售出\n镜头,已售出\n三脚架,否');
      expect(drafts[0].sold, false);
      expect(drafts[1].sold, true);
      expect(drafts[2].sold, false);
    });
  });

  group('状态来源的优先级', () {
    test('状态列 > 是否还在使用 > 默认在用', () {
      final drafts = _drafts('物品名称,状态,是否还在使用\nA,闲置,是\nB,借出,否\nC,,否\nD,,');
      expect(drafts.map((d) => d.status).toList(), ['idle', 'lent', 'idle', 'in_use']);
    });

    test('状态列认中英文；「待购」表按表名推断为待购', () {
      final drafts = _drafts('物品名称,状态\nA,in_use\nB,Discarded\nC,待购');
      expect(drafts.map((d) => d.status).toList(), ['in_use', 'discarded', 'wishlist']);

      final fromSheet = mapCsvRows(['物品名称', '购入金额'], [
        ['显示器', '2500'],
      ], statusHint: 'wishlist');
      expect(fromSheet.single.status, 'wishlist');
      // 行里写了状态则以行为准
      final explicit = mapCsvRows(['物品名称', '状态'], [
        ['键盘', '在用'],
      ], statusHint: 'wishlist');
      expect(explicit.single.status, 'in_use');
    });

    test('已售出优先于状态列', () {
      final drafts = _drafts('物品名称,状态,是否已售出,出售日期\nA,在用,是,2025-01-01');
      expect(drafts.single.status, 'discarded');
      expect(drafts.single.disposedAt, '2025-01-01');
    });
  });

  group('导出', () {
    test('表头与模板列名对得上，原有列都还在', () {
      // 模板的列名：导出里要么原样出现，要么导入时认得
      const templateColumns = [
        '序号', '物品名称', '物品类型', '配置', '用处', '备注', '是否还在使用', '入手渠道', '购买日期', '购入金额',
        '是否挂闲鱼', '在售价格', '是否已售出', '出售日期', '售出到账金额',
      ];
      for (final column in templateColumns) {
        final exported = kExportHeader.contains(column);
        final importable = kCsvColumns.values.any((aliases) => aliases.contains(normalizeHeader(column)));
        expect(exported || importable, true, reason: column);
      }
      // 模板叫法不同的四列：导出用应用的统一叫法
      expect(kExportHeader, containsAll(['购入价格', '购入渠道', '购入日期']));
      // 原有列一个不少
      expect(
        kExportHeader,
        containsAll(['分类', '存放位置', '数量', '总价值', '保修期(月)', '状态', '标签', '处置日期', '残值(元)']),
      );
    });

    test('导出再导入：新字段原样回来', () async {
      final store = await _freshStore();
      final total = store.items.length;
      store.addItem(
        name: '往返测试耳机',
        categoryId: 'cat-digital',
        spaceId: 'sp-desk',
        quantity: 2,
        price: 499.5,
        purchaseDate: '2025-10-08',
        warrantyMonths: 12,
        typeName: '耳机',
        spec: '黑色',
        purpose: '通勤',
        purchaseChannel: '京东',
        xianyuListed: true,
        listingPrice: 300,
        tags: ['通勤', '数码'],
        note: '备注,带逗号',
      );
      store.addItem(
        name: '往返测试已售',
        categoryId: 'cat-digital',
        price: 1000,
        typeName: '手机',
        purchaseChannel: '线下',
        sold: true,
        disposedAt: '2025-09-01',
        disposalPrice: 600,
      );

      final csv = buildItemsCsv();
      expect(csv, startsWith('\ufeff')); // 带 BOM，Excel 直接打开不乱码
      final rows = parseCSV(csv);
      expect(rows.first, kExportHeader);
      expect(rows.length, total + 2 + 1);

      final drafts = mapCsvRows(rows.first, rows.sublist(1));
      final onSale = drafts.firstWhere((d) => d.name == '往返测试耳机');
      expect(onSale.typeName, '耳机');
      expect(onSale.spec, '黑色');
      expect(onSale.purpose, '通勤');
      expect(onSale.purchaseChannel, '京东');
      expect(onSale.price, 499.5);
      expect(onSale.quantity, 2);
      expect(onSale.warrantyMonths, 12);
      expect(onSale.purchaseDate, '2025-10-08');
      expect(onSale.xianyuListed, true);
      expect(onSale.listingPrice, 300);
      expect(onSale.sold, false);
      expect(onSale.tags, ['通勤', '数码']);
      expect(onSale.note, '备注,带逗号');
      expect(onSale.spaceId, 'sp-desk');

      final sold = drafts.firstWhere((d) => d.name == '往返测试已售');
      expect(sold.sold, true);
      expect(sold.status, 'discarded');
      expect(sold.typeName, '手机');
      expect(sold.purchaseChannel, '线下');
      expect(sold.disposedAt, '2025-09-01');
      expect(sold.disposalPrice, 600);
    });

    test('未售出物品的导出行里「是否已售出」为否、出售日期为空', () async {
      final store = await _freshStore();
      store.addItem(name: '未售出导出', categoryId: 'cat-other', price: 10);
      final rows = parseCSV(buildItemsCsv());
      final header = rows.first;
      final row = rows.firstWhere((r) => r[header.indexOf('物品名称')] == '未售出导出');
      expect(row[header.indexOf('是否已售出')], '否');
      expect(row[header.indexOf('出售日期')], '');
      expect(row[header.indexOf('售出到账金额')], '');
      expect(row[header.indexOf('是否还在使用')], '是');
    });
  });

  group('旧列名兼容', () {
    test('原有列名（名称 / 单价 / 位置 / 购入日期…）仍然可用', () {
      final drafts = _drafts('名称,分类,位置,数量,单价,购入日期,保修期(月),状态,标签,备注\n'
          '保温杯,厨房用品,厨房 / 吊柜,2,99,2025-01-05,12,在用,日常；通勤,好用');
      final d = drafts.single;
      expect(d.name, '保温杯');
      expect(d.categoryName, '厨房用品');
      expect(d.price, 99);
      expect(d.quantity, 2);
      expect(d.purchaseDate, '2025-01-05');
      expect(d.warrantyMonths, 12);
      expect(d.status, 'in_use');
      expect(d.tags, containsAll(['日常', '通勤']));
      expect(d.note, '好用');
    });

    test('表头归一化：空格、大小写、全角括号都不影响', () {
      final drafts = _drafts('物品名称 , 购入价格 , 保修期（月）, TypeName\n台灯,45,6,灯具');
      expect(drafts.single.price, 45);
      expect(drafts.single.warrantyMonths, 6);
      expect(drafts.single.typeName, '灯具');
    });

    test('缺「物品名称」列时给出明确提示', () {
      expect(
        () => mapCsvRows(['分类', '数量'], [
          ['数码', '1'],
        ]),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', contains('物品名称'))),
      );
    });

    test('日期写法：年月日 / 点 / 斜杠 / 带时间；不合理的日期不猜', () {
      expect(normalizeDate('2024年3月5日'), '2024-03-05');
      expect(normalizeDate('2024年12月31日'), '2024-12-31');
      expect(normalizeDate('2024.3.5'), '2024-03-05');
      expect(normalizeDate('2024/3/5'), '2024-03-05');
      expect(normalizeDate('2024-03-05 14:00'), '2024-03-05');
      expect(normalizeDate(' 2025-1-9 '), '2025-01-09');
      expect(normalizeDate('2024-13-01'), isNull); // 没有 13 月
      expect(normalizeDate('2024-00-10'), isNull);
      expect(normalizeDate('2024-02-32'), isNull);
      expect(normalizeDate('43961'), isNull); // Excel 序列号在 CSV 里不猜
      expect(normalizeDate('去年'), isNull);
      expect(normalizeDate(''), isNull);
    });

    test('金额里的 ¥ 与千分位、日期的多种写法', () {
      final drafts = _drafts('物品名称,购入价格,购买日期,售出到账金额\n相机,"¥1,299",2025.8.8,¥500');
      expect(drafts.single.price, 1299);
      expect(drafts.single.purchaseDate, '2025-08-08');
      expect(drafts.single.disposalPrice, isNull); // 未售出，不写入
      final sold = _drafts('物品名称,是否已售出,售出到账金额\n相机,是,¥500');
      expect(sold.single.disposalPrice, 500);
    });
  });
}
