/// v1.8 界面冒烟与交互测试：物品表单的新字段与售出联动、详情页、处置表单售出模式、
/// 物品库的新筛选与类型子筛选、数据分析新区块、选表弹窗，以及手机宽度下没有布局溢出
library;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:guiwu/services/dates.dart';
import 'package:guiwu/services/item_import.dart';
import 'package:guiwu/store/app_store.dart';
import 'package:guiwu/ui/pages/analytics_page.dart';
import 'package:guiwu/ui/pages/import_tables_dialog.dart';
import 'package:guiwu/ui/pages/dispose_form.dart';
import 'package:guiwu/ui/pages/item_detail.dart';
import 'package:guiwu/ui/pages/item_form.dart';
import 'package:guiwu/ui/pages/items_page.dart';
import 'package:guiwu/ui/theme.dart';
import 'package:guiwu/ui/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 足够高的画布：表单、列表不用滚动就能看到全部内容
const _tall = Size(1400, 3200);

Future<AppStore> _pump(WidgetTester tester, Widget home, {Size logical = _tall}) async {
  tester.view.physicalSize = logical;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final store = AppStore(prefs)..load();
  await tester.pumpWidget(
    MaterialApp(
      theme: buildGuiwuTheme(),
      locale: const Locale('zh', 'CN'),
      home: home,
    ),
  );
  await tester.pump();
  return store;
}

/// 只有一个「打开」按钮的页面，点了执行 [open]
Widget _opener(Future<void> Function(BuildContext context) open) {
  return Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(onPressed: () => open(context), child: const Text('打开')),
      ),
    ),
  );
}

Finder _fieldWithHint(String hint) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

/// 这段单行文字是否完整显示（没有被省略号截断）
bool _fullyShown(WidgetTester tester, Finder finder) {
  final paragraph = tester.renderObject<RenderParagraph>(finder);
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: paragraph.textDirection,
    textScaler: paragraph.textScaler,
    maxLines: 1,
  )..layout();
  final full = paragraph.size.width + 0.5 >= painter.width;
  painter.dispose();
  return full;
}

/// 等提示条（SnackBar）自动消失，避免测试结束时还挂着计时器
Future<void> _settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 3));
  await tester.pumpAndSettle();
}

void main() {
  group('物品表单', () {
    testWidgets('新增物品：新字段都在，「单价」改叫「购入价格」', (tester) async {
      await _pump(tester, _opener((ctx) => openItemForm(ctx)));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('新增物品'), findsOneWidget);
      for (final label in ['物品类型', '配置', '用处', '购入渠道', '购入价格（元）', '是否挂闲鱼', '在售价格（元）', '是否已售出']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // 原有字段一个不少
      for (final label in ['分类', '状态', '存放位置', '数量', '购入日期', '保修期（月）', '标签', '备注']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('单价'), findsNothing);
    });

    testWidgets('勾选已售出 → 状态自动变已处理，保存后按已售出入库', (tester) async {
      final store = await _pump(tester, _opener((ctx) => openItemForm(ctx)));
      final before = store.items.length;
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      await tester.enterText(_fieldWithHint('例如：羊毛大衣、MacBook Air'), '表单售出的音箱');
      await tester.enterText(_fieldWithHint('0'), '800');
      await tester.enterText(_fieldWithHint('例如：手机、笔记本、锅具'), '音箱');
      await tester.enterText(_fieldWithHint('例如：京东、淘宝、线下门店'), '京东');
      // 两个开关：是否挂闲鱼、是否已售出
      expect(find.byType(Switch), findsNWidgets(2));
      await tester.tap(find.byType(Switch).at(0)); // 先挂闲鱼
      await tester.pumpAndSettle();
      await tester.enterText(_fieldWithHint('挂出的标价'), '500');
      await tester.tap(find.byType(Switch).at(1)); // 再售出
      await tester.pumpAndSettle();

      expect(find.text('已处理'), findsOneWidget, reason: '状态自动变为已处理');
      expect(find.text('处置日期'), findsNothing, reason: '售出不再显示普通处置字段');
      await tester.enterText(_fieldWithHint('实际收到的钱'), '450');
      await tester.tap(find.text('保存物品'));
      await _settle(tester);

      expect(store.items.length, before + 1);
      final item = store.items.first;
      expect(item.name, '表单售出的音箱');
      expect(item.price, 800);
      expect(item.typeName, '音箱');
      expect(item.purchaseChannel, '京东');
      expect(item.sold, true);
      expect(item.status, 'discarded');
      expect(item.disposedAt, toISODate());
      expect(item.disposalPrice, 450);
      expect(item.xianyuListed, false, reason: '已售出，不再在售');
      expect(item.listingPrice, 500, reason: '在售价格保留，方便回看');
    });

    testWidgets('选「待购」后清空购入日期，保存为待购', (tester) async {
      final store = await _pump(tester, _opener((ctx) => openItemForm(ctx)));
      final before = store.items.length;
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      await tester.enterText(_fieldWithHint('例如：羊毛大衣、MacBook Air'), '表单待购的显示器');
      await tester.enterText(_fieldWithHint('0'), '2500');
      // 出售日期（未启用）本来就显示「未设置」
      expect(find.text('未设置'), findsOneWidget);
      await tester.tap(find.text('在用'));
      await tester.pumpAndSettle();
      expect(find.text('待购'), findsOneWidget, reason: '状态下拉里有待购');
      await tester.tap(find.text('待购').last);
      await tester.pumpAndSettle();
      // 购入日期也被清空
      expect(find.text('未设置'), findsNWidgets(2));

      await tester.tap(find.text('保存物品'));
      await _settle(tester);

      final item = store.items.first;
      expect(store.items.length, before + 1);
      expect(item.isWishlist, isTrue);
      expect(item.purchaseDate, isNull);
      expect(item.price, 2500);
    });

    testWidgets('编辑在售物品：回填类型 / 渠道 / 在售价格', (tester) async {
      final store = await _pump(tester, Scaffold(body: const SizedBox()));
      final item = store.addItem(
        name: '在售的平板',
        categoryId: 'cat-digital',
        price: 2000,
        status: 'idle',
        typeName: '平板',
        spec: '64G',
        purpose: '看剧',
        purchaseChannel: '京东',
        xianyuListed: true,
        listingPrice: 800,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openItemForm(ctx, item)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('编辑物品'), findsOneWidget);
      expect(find.text('已挂出在售'), findsOneWidget);
      expect(tester.widget<TextField>(_fieldWithHint('例如：手机、笔记本、锅具')).controller!.text, '平板');
      expect(tester.widget<TextField>(_fieldWithHint('规格 / 型号，例如：16G+512G 银色')).controller!.text, '64G');
      expect(tester.widget<TextField>(_fieldWithHint('挂出的标价')).controller!.text, '800');
      // 在售价格低于购入价格时给出差额提示
      expect(find.text('比购入价格低 ¥1,200'), findsOneWidget);
    });
  });

  group('物品详情', () {
    testWidgets('已售出物品显示闲鱼转卖信息，不再提供登记售出', (tester) async {
      final store = await _pump(tester, const Scaffold(body: SizedBox()));
      final item = store.addItem(
        name: '已售的耳机',
        categoryId: 'cat-digital',
        price: 800,
        typeName: '耳机',
        sold: true,
        disposedAt: '2026-10-01',
        disposalPrice: 500,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openItemDetail(ctx, item.id)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('闲鱼转卖'), findsOneWidget);
      expect(find.text('已售出'), findsOneWidget);
      expect(find.text('出售日期'), findsOneWidget);
      expect(find.text('售出到账金额'), findsOneWidget);
      expect(find.text('比购入价格低 ¥300'), findsOneWidget);
      expect(find.text('登记售出'), findsNothing);
      expect(find.text('处置信息'), findsNothing, reason: '售出不再显示普通处置信息');
    });

    testWidgets('在售物品可以登记售出；售出后从在售清单移除', (tester) async {
      final store = await _pump(tester, const Scaffold(body: SizedBox()));
      final item = store.addItem(
        name: '在售的音箱',
        categoryId: 'cat-digital',
        price: 600,
        status: 'idle',
        xianyuListed: true,
        listingPrice: 300,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openItemDetail(ctx, item.id)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('闲鱼在售'), findsOneWidget);
      expect(find.text('登记售出'), findsOneWidget);

      // 登记售出：打开售出模式的表单，默认带入在售标价
      await tester.tap(find.text('登记售出'));
      await tester.pumpAndSettle();
      expect(find.text('登记「在售的音箱」售出'), findsOneWidget);
      expect(find.text('登记售出'), findsOneWidget);
      expect(tester.widget<TextField>(_fieldWithHint('0')).controller!.text, '300');
      await tester.tap(find.text('登记售出'));
      await _settle(tester);

      expect(item.sold, true);
      expect(item.xianyuListed, false);
      expect(item.isOnSale, false);
      expect(item.status, 'discarded');
      expect(item.disposedAt, toISODate());
      expect(item.disposalPrice, 300);
    });

    testWidgets('待购物品：显示「已购入」，不能记使用；点已购入转为在用', (tester) async {
      final store = await _pump(tester, const Scaffold(body: SizedBox()));
      final item = store.addItem(name: '想要的相机', categoryId: 'cat-digital', price: 6000, status: 'wishlist');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openItemDetail(ctx, item.id)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('待购'), findsWidgets);
      expect(find.text('已购入'), findsOneWidget);
      expect(find.text('记一次使用'), findsNothing);
      expect(find.text('处理掉'), findsNothing);

      await tester.tap(find.text('已购入'));
      await _settle(tester);
      expect(item.status, 'in_use');
      expect(item.isWishlist, false);
      expect(item.purchaseDate, toISODate());
    });
  });

  group('处置表单售出模式', () {
    testWidgets('填写出售日期与到账金额，物品记为已售出', (tester) async {
      final store = await _pump(tester, const Scaffold(body: SizedBox()));
      final item = store.addItem(
        name: '闲鱼卖掉的键盘',
        categoryId: 'cat-digital',
        price: 399,
        status: 'idle',
        xianyuListed: true,
        listingPrice: 200,
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openDisposeForm(ctx, item, asSold: true)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('出售日期'), findsOneWidget);
      expect(find.text('售出到账金额（元，可空）'), findsOneWidget);
      expect(find.text('处置日期'), findsNothing);
      expect(find.text('残值（元，可空）'), findsNothing);
      await tester.enterText(_fieldWithHint('0'), '180');
      await tester.tap(find.text('登记售出'));
      await _settle(tester);

      expect(item.sold, true);
      expect(item.status, 'discarded');
      expect(item.disposalPrice, 180);
      expect(item.disposedAt, toISODate());
    });

    testWidgets('普通处置模式照旧（处置日期 + 残值），不会被标成售出', (tester) async {
      final store = await _pump(tester, const Scaffold(body: SizedBox()));
      final item = store.addItem(name: '送人的台灯', categoryId: 'cat-home', price: 120);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openDisposeForm(ctx, item)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('处置「送人的台灯」'), findsOneWidget);
      expect(find.text('处置日期'), findsOneWidget);
      expect(find.text('残值（元，可空）'), findsOneWidget);
      await tester.tap(find.text('标记已处理'));
      await _settle(tester);

      expect(item.status, 'discarded');
      expect(item.sold, false);
    });
  });

  group('物品库', () {
    testWidgets('状态筛选含待购 / 闲鱼在售 / 已售出；后两项显示汇总条', (tester) async {
      await _pump(tester, const Scaffold(body: ItemsPage()));

      await tester.tap(find.text('全部状态'));
      await tester.pumpAndSettle();
      expect(find.text('待购'), findsOneWidget);
      expect(find.text('闲鱼在售'), findsOneWidget);
      expect(find.text('已售出'), findsOneWidget);
      expect(find.text('标价合计'), findsNothing);

      await tester.tap(find.text('闲鱼在售').last);
      await tester.pumpAndSettle();
      expect(find.text('标价合计'), findsOneWidget);
      expect(find.text('在售件数'), findsOneWidget);
      // 示例数据里在售的物品卡片带「闲鱼 ¥x」标签
      expect(find.textContaining('闲鱼 ¥'), findsWidgets);
      expect(find.textContaining('已售 ¥'), findsNothing);

      await tester.tap(find.text('闲鱼在售'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('已售出').last);
      await tester.pumpAndSettle();
      expect(find.text('到账合计'), findsWidgets);
      expect(find.text('回收率'), findsOneWidget);
      expect(find.textContaining('闲鱼 ¥'), findsNothing, reason: '已售出筛选下不显示在售物品');
    });

    testWidgets('分类 chips 在各筛选下都有内容，并按该范围的物品计数', (tester) async {
      final store = await _pump(tester, const Scaffold(body: ItemsPage()));

      // 默认：按在库物品计数（原有行为）
      final activeDigital = store.categoryStats().firstWhere((c) => c.category.id == 'cat-digital').count;
      expect(activeDigital, greaterThan(0));
      expect(find.widgetWithText(PillChip, '数码电子 $activeDigital'), findsOneWidget);

      // 闲鱼在售：只数在售的
      final listed = store.xianyuListedItems();
      final byCategory = <String, int>{};
      for (final it in listed) {
        byCategory[it.categoryId] = (byCategory[it.categoryId] ?? 0) + 1;
      }
      await tester.tap(find.text('全部状态'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('闲鱼在售').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PillChip, '全部 ${listed.length}'), findsOneWidget);
      for (final entry in byCategory.entries) {
        final name = store.getCategory(entry.key)!.name;
        expect(find.widgetWithText(PillChip, '$name ${entry.value}'), findsOneWidget, reason: name);
      }
      // 点分类 chip 继续收窄
      final target = byCategory.entries.first;
      final chipText = '${store.getCategory(target.key)!.name} ${target.value}';
      await tester.tap(find.widgetWithText(PillChip, chipText));
      await tester.pumpAndSettle();
      expect(find.text('共 ${target.value} 件物品'), findsOneWidget);

      // 已售出：没有记录时只剩「全部 0」
      await tester.tap(find.text('闲鱼在售'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('已售出').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(PillChip, '全部 ${store.soldItems().length}'), findsOneWidget);
      // 分类筛选与状态筛选相互独立：刚才点的分类仍然选着，类型子筛选也还在
      expect(find.text('全部类型'), findsOneWidget);
    });

    testWidgets('同一行卡片等高：转卖标签在缩略图上，分类 / 类型标签固定单行', (tester) async {
      final store = await _pump(tester, const Scaffold(body: ItemsPage()));
      store.addItem(
        name: '类型名很长的在售物品',
        categoryId: 'cat-home',
        price: 2399,
        status: 'idle',
        typeName: '这是一个特别特别长的物品类型名称',
        xianyuListed: true,
        listingPrice: 1500,
      );
      await tester.pumpAndSettle();

      // 新物品排在最前，与后面三张卡片同一行：有无转卖标签、类型名长短都不该影响高度
      final firstRow = store.items.take(4).toList();
      final heights = [
        for (final it in firstRow) tester.getSize(find.byKey(ValueKey('item-card-${it.id}'))).height,
      ];
      expect(heights.toSet(), hasLength(1), reason: '同一行卡片高度应一致：$heights');
      expect(find.textContaining('闲鱼 ¥'), findsWidgets);
    });

    testWidgets('选中分类后出现类型子筛选', (tester) async {
      await _pump(tester, const Scaffold(body: ItemsPage()));
      expect(find.text('全部类型'), findsNothing);

      final digitalChip = find.descendant(of: find.byType(PillChip), matching: find.textContaining('数码电子'));
      expect(digitalChip, findsOneWidget);
      await tester.tap(digitalChip);
      await tester.pumpAndSettle();
      expect(find.text('全部类型'), findsOneWidget);
      // 卡片上也带类型标签，所以只认筛选 chip
      expect(find.widgetWithText(PillChip, '耳机'), findsOneWidget);

      await tester.tap(find.widgetWithText(PillChip, '耳机'));
      await tester.pumpAndSettle();
      expect(find.text('索尼头戴降噪耳机'), findsOneWidget);
      expect(find.text('MacBook Air M2'), findsNothing);
      expect(find.textContaining('件物品'), findsOneWidget);
    });

    testWidgets('搜索范围包含类型 / 配置 / 用处 / 渠道', (tester) async {
      await _pump(tester, const Scaffold(body: ItemsPage()));
      for (final keyword in ['耳机', 'WH-1000XM4', '通勤降噪', '拼多多']) {
        await tester.enterText(_fieldWithHint('搜索名称、类型、用处、渠道、位置或备注'), keyword);
        await tester.pumpAndSettle();
        expect(find.textContaining('搜索「$keyword」找到'), findsOneWidget, reason: keyword);
      }
      await tester.enterText(_fieldWithHint('搜索名称、类型、用处、渠道、位置或备注'), '通勤降噪');
      await tester.pumpAndSettle();
      expect(find.text('索尼头戴降噪耳机'), findsOneWidget);
    });

    testWidgets('筛选没有结果时提供「清空筛选」', (tester) async {
      final store = await _pump(tester, const Scaffold(body: ItemsPage()));
      expect(store.wishlistItems(), isEmpty);
      await tester.tap(find.text('全部状态'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('待购').last);
      await tester.pumpAndSettle();
      expect(find.text('没有找到匹配的物品'), findsOneWidget);
      expect(find.text('清空筛选'), findsOneWidget);

      await tester.tap(find.text('清空筛选'));
      await tester.pumpAndSettle();
      expect(find.text('全部状态'), findsOneWidget);
      expect(find.textContaining('件物品'), findsOneWidget);
    });
  });

  group('数据分析', () {
    testWidgets('闲鱼转卖与购入支出区块', (tester) async {
      final store = await _pump(tester, const Scaffold(body: AnalyticsPage()));
      expect(find.text('闲鱼转卖'), findsOneWidget);
      expect(find.text('购入支出'), findsOneWidget);
      expect(find.text('转卖回收率'), findsOneWidget);
      expect(find.text('近 12 个月'), findsOneWidget);
      expect(find.text('待购物品'), findsOneWidget);
      // 示例数据里有挂闲鱼的在售物品
      expect(find.textContaining('挂闲鱼中'), findsWidgets);
      expect(find.textContaining('售出于'), findsNothing);
      expect(tester.takeException(), isNull);

      store.addItem(
        name: '分析页售出的音箱',
        categoryId: 'cat-digital',
        price: 600,
        sold: true,
        disposedAt: '2026-10-01',
        disposalPrice: 300,
      );
      store.addItem(name: '分析页待购的显示器', categoryId: 'cat-digital', price: 2500, status: 'wishlist');
      await tester.pumpAndSettle();
      expect(find.textContaining('售出于'), findsWidgets);
      expect(find.text('已售'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 待购不计入「在用资产总值」
      expect(store.activeItems().any((it) => it.isWishlist), false);
    });
  });

  group('选表弹窗', () {
    testWidgets('默认只勾「总表」，可以多选', (tester) async {
      final tables = [
        const ItemTable(name: '物品总表', header: ['物品名称'], rows: [
          ['a'],
          ['b'],
        ]),
        const ItemTable(name: '需要暂未购入物品表', header: ['物品名称'], rows: [
          ['c'],
        ]),
      ];
      List<String>? picked;
      await _pump(tester, _opener((ctx) async => picked = await chooseImportTables(ctx, tables)));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.text('选择要导入的工作表'), findsOneWidget);
      expect(find.text('导入所选 1 张'), findsOneWidget);
      await tester.tap(find.text('需要暂未购入物品表'));
      await tester.pumpAndSettle();
      expect(find.text('导入所选 2 张'), findsOneWidget);
      await tester.tap(find.text('导入所选 2 张'));
      await tester.pumpAndSettle();
      expect(picked, ['物品总表', '需要暂未购入物品表']);
    });

    testWidgets('取消不返回任何表', (tester) async {
      final tables = [
        const ItemTable(name: '物品总表', header: ['物品名称'], rows: [
          ['a'],
        ]),
        const ItemTable(name: '另一张表', header: ['物品名称'], rows: [
          ['b'],
        ]),
      ];
      List<String>? picked = ['未清空'];
      await _pump(tester, _opener((ctx) async => picked = await chooseImportTables(ctx, tables)));
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(picked, isNull);
    });
  });

  group('手机宽度', () {
    testWidgets('物品库（含长类型名与转卖标签的卡片）没有布局溢出', (tester) async {
      final store = await _pump(tester, const Scaffold(body: ItemsPage()), logical: const Size(390, 844));
      store.addItem(
        name: '名字特别特别长的在售物品名称测试用',
        categoryId: 'cat-home',
        price: 12345,
        status: 'idle',
        typeName: '类型名字也很长很长很长',
        spec: 'x',
        xianyuListed: true,
        listingPrice: 123456,
      );
      store.addItem(
        name: '窄屏已售出物品',
        categoryId: 'cat-digital',
        price: 999,
        typeName: '手机',
        sold: true,
        disposedAt: '2026-10-01',
        disposalPrice: 500,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('闲鱼 ¥'), findsWidgets);

      // 同一行两张卡片（一个长类型名 + 在售、一个已售）高度一致
      final heights = [
        // 默认视图不含已处理的物品，所以取前两件在库的
        for (final it in store.items.where((it) => it.status != 'discarded').take(2))
          tester.getSize(find.byKey(ValueKey('item-card-${it.id}'))).height,
      ];
      expect(heights.toSet(), hasLength(1), reason: '同一行卡片高度应一致：$heights');

      // 价格完整显示，没有被右侧按钮挤成「¥2,3…」
      final earbuds = store.items.firstWhere((it) => it.name == '索尼头戴降噪耳机');
      final price = find.descendant(of: find.byKey(ValueKey('item-card-${earbuds.id}')), matching: find.text('¥1,899'));
      expect(price, findsOneWidget);
      expect(_fullyShown(tester, price), isTrue, reason: '卡片上的价格不应被省略');

      // 缩略图左上角的转卖标签同样要完整（不能被状态徽章挤成「闲鱼 …」）
      final listedItem = store.items.firstWhere((it) => it.name == 'iPad Air 3'); // 挂价 ¥1,200
      final saleTag = find.descendant(
        of: find.byKey(ValueKey('item-card-${listedItem.id}')),
        matching: find.text('闲鱼 ¥1,200'),
      );
      expect(saleTag, findsOneWidget);
      expect(_fullyShown(tester, saleTag), isTrue, reason: '转卖标签不应被省略');
    });

    testWidgets('数据分析页与物品表单没有布局溢出', (tester) async {
      final store = await _pump(tester, const Scaffold(body: AnalyticsPage()), logical: const Size(390, 844));
      store.addItem(
        name: '窄屏售出物品',
        categoryId: 'cat-digital',
        price: 999,
        sold: true,
        disposedAt: '2026-10-01',
        disposalPrice: 500000,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('闲鱼转卖'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          theme: buildGuiwuTheme(),
          locale: const Locale('zh', 'CN'),
          home: _opener((ctx) => openItemForm(ctx)),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.text('闲鱼转卖'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // 单列布局下滚到底部也不溢出
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('售出到账金额（元）'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
