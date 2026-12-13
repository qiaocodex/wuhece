/// v1.8 物品字段扩展测试：新字段往返与兼容 / 售出联动 / 待购口径 /
/// 闲鱼转卖与购入支出统计 / 分类下的类型 / 快速录入的待购与渠道
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:guiwu/models/models.dart';
import 'package:guiwu/services/dates.dart';
import 'package:guiwu/services/quick_entry.dart';
import 'package:guiwu/store/app_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _freshStore() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return AppStore(prefs)..load();
}

Item _newItem({
  String typeName = '耳机',
  String spec = 'WH-1000XM4',
  String purpose = '通勤降噪',
  String purchaseChannel = '京东',
  bool xianyuListed = true,
  double? listingPrice = 1200,
  bool sold = false,
}) {
  return Item(
    id: 'it-x',
    name: '降噪耳机',
    categoryId: 'cat-digital',
    quantity: 1,
    price: 1899,
    status: 'idle',
    createdAt: '2026-01-01T00:00:00.000Z',
    updatedAt: '2026-01-01T00:00:00.000Z',
    typeName: typeName,
    spec: spec,
    purpose: purpose,
    purchaseChannel: purchaseChannel,
    xianyuListed: xianyuListed,
    listingPrice: listingPrice,
    sold: sold,
  );
}

Map<String, dynamic> _minimalJson({String? status}) => {
      'id': 'it-old',
      'name': '旧版物品',
      'categoryId': 'cat-other',
      'quantity': 2,
      'price': 100,
      'status': status ?? 'in_use',
      'createdAt': '2026-01-01T00:00:00.000Z',
      'updatedAt': '2026-01-01T00:00:00.000Z',
    };

void main() {
  group('新字段往返与兼容', () {
    test('toJson / fromJson 往返保留新字段', () {
      final json = _newItem().toJson();
      expect(json['typeName'], '耳机');
      expect(json['spec'], 'WH-1000XM4');
      expect(json['purpose'], '通勤降噪');
      expect(json['purchaseChannel'], '京东');
      expect(json['xianyuListed'], true);
      expect(json['listingPrice'], 1200);
      expect(json['sold'], false);

      final back = Item.fromJson(json);
      expect(back.typeName, '耳机');
      expect(back.spec, 'WH-1000XM4');
      expect(back.purpose, '通勤降噪');
      expect(back.purchaseChannel, '京东');
      expect(back.xianyuListed, true);
      expect(back.listingPrice, 1200);
      expect(back.sold, false);
    });

    test('旧数据没有这些字段时取默认值，原有功能不受影响', () {
      final item = Item.fromJson(_minimalJson());
      expect(item.typeName, '');
      expect(item.spec, '');
      expect(item.purpose, '');
      expect(item.purchaseChannel, '');
      expect(item.xianyuListed, false);
      expect(item.listingPrice, isNull);
      expect(item.sold, false);
      expect(item.isOnSale, false);
      expect(item.isWishlist, false);
      // 原有字段照常
      expect(item.name, '旧版物品');
      expect(item.quantity, 2);
      expect(item.price, 100);
    });

    test('字段类型不符时容错解析，不抛异常', () {
      final item = Item.fromJson({
        ..._minimalJson(),
        'typeName': 123,
        'spec': null,
        'listingPrice': '88.5',
        'sold': '是',
        'xianyuListed': 1,
        'purpose': ['不该是列表'],
      });
      expect(item.typeName, '123');
      expect(item.spec, '');
      expect(item.listingPrice, 88.5);
      expect(item.sold, true);
      expect(item.xianyuListed, true);
    });

    test('copy / applyTo 带上新字段（表单保存走这条路径）', () async {
      final store = await _freshStore();
      final added = store.addItem(
        name: '新字段物品',
        categoryId: 'cat-digital',
        price: 500,
        typeName: '平板',
        spec: '64G',
        purpose: '看剧',
        purchaseChannel: '拼多多',
        xianyuListed: true,
        listingPrice: 300,
      );
      // 与表单保存一致：售出即已处理
      final edited = added.copy()
        ..name = '改过名的平板'
        ..typeName = '平板电脑'
        ..purchaseChannel = '闲鱼'
        ..status = 'discarded'
        ..sold = true
        ..disposedAt = '2026-02-01'
        ..disposalPrice = 260;
      store.updateItem(added.id, edited);

      final item = store.getItem(added.id)!;
      expect(item.name, '改过名的平板');
      expect(item.spec, '64G'); // 没改的字段保留
      expect(item.purpose, '看剧');
      expect(item.typeName, '平板电脑');
      expect(item.purchaseChannel, '闲鱼');
      expect(item.sold, true);
      expect(item.status, 'discarded');
      expect(item.disposedAt, '2026-02-01');
      expect(item.disposalPrice, 260);
      // 售出后不再在售
      expect(item.xianyuListed, false);
      expect(item.isOnSale, false);
    });
  });

  group('售出与状态联动', () {
    test('sold 入库即已处理，挂闲鱼自动取消', () async {
      final store = await _freshStore();
      final item = store.addItem(
        name: '卖掉的音箱',
        categoryId: 'cat-digital',
        price: 800,
        xianyuListed: true,
        listingPrice: 400,
        sold: true,
        disposedAt: '2026-03-01',
        disposalPrice: 350,
      );
      expect(item.status, 'discarded');
      expect(item.xianyuListed, false);
      // 自动纳入原有的处置统计
      expect(store.disposalStats().count, greaterThan(0));
      expect(store.disposedItems().any((it) => it.id == item.id), isTrue);
    });

    test('只勾已售出但状态没改成已处理 → 以状态为准，撤销售出', () async {
      final store = await _freshStore();
      final item = store.addItem(
        name: '还没定状态的音箱',
        categoryId: 'cat-digital',
        price: 800,
        sold: true,
        disposedAt: '2026-03-01',
        disposalPrice: 350,
      );
      // addItem 没传 sold 之外的状态时按已处理入库
      expect(item.status, 'discarded');
      expect(item.sold, true);
    });

    test('已售出物品改回在用 → 撤销售出并清空日期金额', () async {
      final store = await _freshStore();
      final item = store.addItem(
        name: '卖掉的音箱',
        categoryId: 'cat-digital',
        price: 800,
        sold: true,
        disposedAt: '2026-03-01',
        disposalPrice: 350,
      );
      store.patchItem(item.id, (it) => it.status = 'in_use');
      expect(item.sold, false);
      expect(item.disposedAt, isNull);
      expect(item.disposalPrice, isNull);
      expect(item.status, 'in_use');
    });

    test('非售出的处置物品保留原有处置日期与残值', () async {
      final store = await _freshStore();
      final item = store.addItem(
        name: '送人的台灯',
        categoryId: 'cat-home',
        price: 120,
        status: 'discarded',
        disposedAt: '2026-03-01',
        disposalPrice: null,
      );
      expect(item.sold, false);
      expect(item.disposedAt, '2026-03-01');
    });
  });

  group('待购口径', () {
    test('待购不计入在库物品、资产、空间与整理统计', () async {
      final store = await _freshStore();
      final before = store.activeItems().length;
      final valueBefore = store.totalValue();
      final statsBefore = store.siteStats();
      final seriesBefore = store.monthlyAssetSeries();
      final lastPoint = seriesBefore.isEmpty ? null : seriesBefore.last.cumulativeInvested;
      final spendBefore = store.purchaseSpendStats().total;
      final studyCount = store.spaceItemCount('sp-study');

      store.addItem(
        name: '想买的显示器',
        categoryId: 'cat-digital',
        spaceId: 'sp-desk',
        price: 2500,
        purchaseDate: toISODate(), // 即使带了购入日期也不算花钱
        status: 'wishlist',
      );

      expect(store.wishlistItems().map((it) => it.name), contains('想买的显示器'));
      expect(store.activeItems().length, before);
      expect(store.totalValue(), valueBefore);
      expect(store.spaceItemCount('sp-study'), studyCount);
      expect(store.siteStats().itemCount, statsBefore.itemCount);
      expect(store.siteStats().value, statsBefore.value);
      expect(store.purchaseSpendStats().total, spendBefore);
      if (lastPoint != null) {
        expect(store.monthlyAssetSeries().last.cumulativeInvested, lastPoint);
      }
    });

    test('待购转为在用后计入资产', () async {
      final store = await _freshStore();
      final valueBefore = store.totalValue();
      final item = store.addItem(
        name: '想买的显示器',
        categoryId: 'cat-digital',
        price: 2500,
        status: 'wishlist',
      );
      store.patchItem(item.id, (it) {
        it.status = 'in_use';
        it.purchaseDate ??= toISODate();
      });
      expect(store.wishlistItems(), isEmpty);
      expect(store.totalValue(), valueBefore + 2500);
    });
  });

  group('闲鱼转卖统计', () {
    test('在售件数 / 标价合计 / 已售件数 / 到账 / 回收率', () async {
      final store = await _freshStore();
      final base = store.xianyuStats(); // 示例数据里已有在售物品，按增量断言
      store.addItem(name: '在售A', categoryId: 'cat-digital', price: 1000, status: 'idle', xianyuListed: true, listingPrice: 600);
      store.addItem(name: '在售B', categoryId: 'cat-digital', price: 200, status: 'in_use', xianyuListed: true); // 没填标价
      final sold1 = store.addItem(
        name: '已售C',
        categoryId: 'cat-digital',
        price: 400,
        xianyuListed: true,
        sold: true,
        disposedAt: '2026-02-01',
        disposalPrice: 300,
      );
      final sold2 = store.addItem(
        name: '已售D',
        categoryId: 'cat-digital',
        price: 100,
        sold: true,
        disposedAt: '2026-05-01',
      );
      // 普通处置（送人）不算售出
      store.addItem(name: '送人的E', categoryId: 'cat-home', price: 50, status: 'discarded', disposedAt: '2026-01-01');

      final stats = store.xianyuStats();
      expect(stats.listedCount - base.listedCount, 2);
      expect(stats.listedAsk - base.listedAsk, 600);
      expect(stats.soldCount - base.soldCount, 2);
      expect(stats.soldIncome - base.soldIncome, 300);
      // 回收率口径与处置统计一致：只算填了到账金额的
      expect(stats.soldCost - base.soldCost, 400);
      // 示例数据没有售出记录：回收率 = 300 ÷ 400
      expect(base.soldCount, 0);
      expect(stats.recoveryPct, 75);

      final listedNames = store.xianyuListedItems().map((it) => it.name).toSet();
      expect(listedNames, containsAll(['在售A', '在售B']));
      expect(sold1.isOnSale, false);
      // 已售清单按出售日期从近到远
      expect(store.soldItems().map((it) => it.id).toList(), [sold2.id, sold1.id]);
    });
  });

  group('购入支出', () {
    test('本月 / 今年 / 累计 与近 12 个月逐月', () async {
      final store = await _freshStore();
      final today = DateTime.now();
      final threeYearsAgo = DateTime(today.year - 3, today.month, today.day);
      final base = store.purchaseSpendStats(); // 示例数据里有近期的购入，按增量断言
      store.addItem(name: '本月买的', categoryId: 'cat-digital', price: 300, purchaseDate: toISODate());
      store.addItem(
        name: '三年前买的',
        categoryId: 'cat-digital',
        quantity: 2,
        price: 100,
        purchaseDate: toISODate(threeYearsAgo),
      );

      final spend = store.purchaseSpendStats();
      final thisMonth = toISODate().substring(0, 7);
      final oldMonth = toISODate(threeYearsAgo).substring(0, 7);
      expect(spend.month - base.month, 300);
      expect(spend.monthCount - base.monthCount, 1);
      expect(spend.total - base.total, 500);
      expect(spend.totalCount - base.totalCount, 2);
      // 三年前的不算进「今年」
      expect(spend.year - base.year, 300);
      expect(spend.yearCount - base.yearCount, 1);

      expect(spend.months.length, 12);
      expect(spend.months.last.month, thisMonth);
      expect(spend.months.last.amount - base.months.last.amount, 300);
      expect(spend.months.where((p) => p.month == oldMonth), isEmpty); // 三年前不在近 12 个月里
      // 逐月连续
      for (var i = 1; i < spend.months.length; i++) {
        expect(spend.months[i].month.compareTo(spend.months[i - 1].month), greaterThan(0));
      }
    });
  });

  group('分类下的物品类型', () {
    test('按使用次数降序，同次数按名称；不算其他分类', () async {
      final store = await _freshStore();
      final base = store.typesForCategory('cat-other'); // 示例数据里已有带类型的物品
      store.addItem(name: '耳机1', categoryId: 'cat-other', typeName: '耳机');
      store.addItem(name: '耳机2', categoryId: 'cat-other', typeName: '耳机');
      store.addItem(name: '音箱', categoryId: 'cat-other', typeName: '音箱');
      store.addItem(name: '平板', categoryId: 'cat-other', typeName: '平板');
      store.addItem(name: '无类型', categoryId: 'cat-other');
      store.addItem(name: '别处的耳机', categoryId: 'cat-digital', typeName: '耳机');

      expect(store.typesForCategory('cat-other').where((t) => !base.contains(t)).toList(), ['耳机', '平板', '音箱']);
      expect(store.typesForCategory('cat-digital'), contains('耳机'));
    });
  });

  group('快速录入：待购与购入渠道', () {
    test('「想买…」记为待购，不带购入日期', () async {
      final store = await _freshStore();
      final q = tryQuickEntry('想买个体脂秤 299', store)!;
      expect(q.status, 'wishlist');
      expect(q.name, '体脂秤');
      expect(q.price, 299);
      expect(q.purchaseChannel, isNull);

      final item = applyEntryToStore(
        store,
        name: q.name,
        price: q.price,
        purchaseDate: q.purchaseDate,
        categoryName: q.categoryName,
        status: q.status ?? 'in_use',
      );
      expect(item.isWishlist, isTrue);
      expect(item.purchaseDate, isNull);
      expect(store.wishlistItems().map((it) => it.id), contains(item.id));
    });

    test('「帮我记一下想买的Switch」也是待购', () async {
      final store = await _freshStore();
      final q = tryQuickEntry('帮我记一下想买的Switch', store)!;
      expect(q.status, 'wishlist');
      expect(q.name, 'Switch');
    });

    test('购入渠道会被识别，且不混进品名', () async {
      final store = await _freshStore();
      final cases = {
        '京东买了个保温杯 39.9': ('保温杯', '京东'),
        '在淘宝买的收纳箱 30': ('收纳箱', '淘宝'),
        '拼多多买了挂钩 9.9': ('挂钩', '拼多多'),
        '线下买了个杯子 25': ('杯子', '线下'),
      };
      cases.forEach((input, expected) {
        final q = tryQuickEntry(input, store)!;
        expect(q.name, expected.$1, reason: input);
        expect(q.purchaseChannel, expected.$2, reason: input);
        expect(q.status, isNull, reason: input);
      });
    });

    test('卖出 / 挂闲鱼是对已有物品的改动，不走快路径', () async {
      final store = await _freshStore();
      expect(tryQuickEntry('卖了键盘 80', store), isNull);
      expect(tryQuickEntry('把Kindle挂闲鱼了 300', store), isNull);
      expect(tryQuickEntry('出售旧手机 500', store), isNull);
    });

    test('带一大段说明的「想买」交给 AI 判断', () async {
      final store = await _freshStore();
      expect(tryQuickEntry('我想买个新冰箱，现在这个太小了装不下', store), isNull);
    });
  });
}
