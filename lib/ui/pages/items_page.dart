/// 物品库：搜索、筛选、网格/列表视图（对应 Web 版 items.js）
library;

import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/format.dart';
import '../../store/app_store.dart';
import '../theme.dart';
import '../widgets.dart';
import 'image_viewer_page.dart';
import 'item_detail.dart';
import 'item_form.dart';

const _sorts = {
  'recent': '最近添加',
  'value': '价值从高到低',
  'unused': '最久未使用',
  'name': '名称排序',
  'purchaseRecent': '购入日期最近',
  'purchaseEarly': '购入日期最早',
};

class ItemsPage extends StatefulWidget {
  const ItemsPage({super.key});

  @override
  State<ItemsPage> createState() => ItemsPageState();
}

class ItemsPageState extends State<ItemsPage> {
  String _q = '';
  String _category = 'all';
  String _status = 'all'; // all | 状态键 | listed（闲鱼在售）| sold（已售出）
  String _type = 'all';
  String _sort = 'recent';
  String _view = 'grid'; // grid | list | photos
  bool _searchFocused = false;
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();

  /// 是否有生效中的搜索或筛选
  bool get _filtered =>
      _q.trim().isNotEmpty || _category != 'all' || _type != 'all' || _status != 'all';

  /// 快捷键：聚焦搜索框
  void focusSearch() => _searchFocus.requestFocus();

  /// 清空搜索与全部筛选
  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _q = '';
      _category = 'all';
      _type = 'all';
      _status = 'all';
    });
  }

  /// 供外壳调用（如「查看同类物品」直接带词搜索）
  void applySearch(String query) {
    setState(() {
      _q = query;
      _category = 'all';
      _type = 'all';
      _status = 'all';
      _searchCtrl.text = query;
    });
    AppStore.instance.addSearchHistory(query);
  }

  @override
  void initState() {
    super.initState();
    _searchFocus.addListener(() {
      if (mounted) setState(() => _searchFocused = _searchFocus.hasFocus);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final active = store.activeItems();
        final totalValue = store.totalValue(active);
        final list = _currentList(store);

        return pageContainer(
          context,
          children: [
            PageHeader(
              title: '物品库',
              sub: '${active.length} 件在用物品 · 共 ${store.totalQuantity(active)} 件 · 资产价值 ${money(totalValue)}',
              actions: [
                FilledButton.icon(
                  onPressed: () => openItemForm(context),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('新增物品'),
                ),
              ],
            ),
            _toolbar(context),
            const SizedBox(height: 12),
            _categoryChips(store),
            if (_category != 'all') _typeChips(store),
            const SizedBox(height: 10),
            // 转卖类筛选下显示汇总条
            if (_status == 'listed' || _status == 'sold') ...[
              _saleSummary(context, store),
              const SizedBox(height: 12),
            ],
            Text(
              _q.isEmpty
                  ? '共 ${list.length} 件物品'
                  : '搜索「$_q」找到 ${list.length} 件物品',
              style: TextStyle(fontSize: 12.5, color: context.gc.muted),
            ),
            const SizedBox(height: 12),
            if (list.isEmpty)
              EmptyState(
                icon: _filtered ? Icons.search : Icons.inventory_2_outlined,
                title: _filtered ? '没有找到匹配的物品' : '这里还没有物品',
                desc: _filtered ? '换个关键词，或清空筛选条件再试试。' : '从新增第一件物品开始，为它指定一个固定的家。',
                action: _filtered
                    ? OutlinedButton.icon(
                        onPressed: _clearFilters,
                        icon: const Icon(Icons.filter_alt_off_outlined, size: 14),
                        label: const Text('清空筛选'),
                      )
                    : FilledButton.icon(
                        onPressed: () => openItemForm(context),
                        icon: const Icon(Icons.add, size: 14),
                        label: const Text('新增物品'),
                      ),
              )
            else
              _list(context, store, list),
          ],
        );
      },
    );
  }

  /// 状态筛选项：全部 + 全部状态（由 kStatusMeta 生成）+ 转卖类筛选
  List<DropdownMenuItem<String>> _statusItems() => [
    const DropdownMenuItem(value: 'all', child: Text('全部状态')),
    for (final e in kStatusMeta.entries) DropdownMenuItem(value: e.key, child: Text(e.value.label)),
    const DropdownMenuItem(value: 'listed', child: Text('闲鱼在售')),
    const DropdownMenuItem(value: 'sold', child: Text('已售出')),
  ];

  /// 是否匹配当前状态筛选（全部 = 未处理，含待购）
  bool _matchesStatus(Item it) => switch (_status) {
    'all' => it.status != 'discarded',
    'listed' => it.isOnSale,
    'sold' => it.sold,
    _ => it.status == _status,
  };

  /// 当前状态筛选下的全部物品（不含分类 / 类型 / 搜索条件）
  Iterable<Item> _statusScope(AppStore store) => store.items.where(_matchesStatus);

  /// 选中「闲鱼在售 / 已售出」时的汇总条
  Widget _saleSummary(BuildContext context, AppStore store) {
    final stats = store.xianyuStats();
    final listed = _status == 'listed';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: listed ? context.gc.accentWeak : context.gc.primaryWeak,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Wrap(
        spacing: 18,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (listed) ...[
            _summaryItem(context, '在售件数', '${stats.listedCount} 件'),
            _summaryItem(context, '标价合计', money(stats.listedAsk)),
            _summaryItem(context, '已售出', '${stats.soldCount} 件'),
            _summaryItem(context, '到账合计', money(stats.soldIncome)),
          ] else ...[
            _summaryItem(context, '已售件数', '${stats.soldCount} 件'),
            _summaryItem(context, '到账合计', money(stats.soldIncome)),
            _summaryItem(context, '售出原值', money(stats.soldCost)),
            _summaryItem(context, '回收率', '${stats.recoveryPct}%'),
          ],
        ],
      ),
    );
  }

  Widget _summaryItem(BuildContext context, String label, String value) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: context.gc.muted)),
        const SizedBox(width: 6),
        Text(value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: context.gc.ink)),
      ],
    );
  }

  Widget _toolbar(BuildContext context) {
    final wide = isWide(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                onChanged: (v) => setState(() => _q = v),
                onSubmitted: (v) {
                  AppStore.instance.addSearchHistory(v);
                  _searchFocus.unfocus();
                },
                decoration: InputDecoration(
                  hintText: '搜索名称、类型、用处、渠道、位置或备注',
                  prefixIcon: Icon(Icons.search, size: 18, color: context.gc.muted),
                  prefixIconConstraints: const BoxConstraints(minWidth: 40),
                  suffixIcon: _q.isEmpty
                      ? null
                      : IconButton(
                          icon: Icon(Icons.close, size: 15, color: context.gc.muted),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _q = '');
                          },
                        ),
                ),
              ),
            ),
            if (wide) const SizedBox(width: 10),
            if (wide) _viewToggle(),
          ],
        ),
        const SizedBox(height: 10),
        if (_searchFocused && _q.isEmpty) _searchHistory(),
        Row(
          children: [
            Expanded(
              child: SelectField<String>(
                value: _status,
                items: _statusItems(),
                onChanged: (v) => setState(() => _status = v ?? 'all'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SelectField<String>(
                value: _sort,
                items: [
                  for (final e in _sorts.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) => setState(() => _sort = v ?? 'recent'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// 搜索历史（仅聚焦且输入为空时显示）
  Widget _searchHistory() {
    final history = AppStore.instance.searchHistory();
    if (history.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.gc.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.gc.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('最近搜索', style: TextStyle(fontSize: 11.5, color: context.gc.muted2)),
              const Spacer(),
              TextButton(
                onPressed: () {
                  AppStore.instance.clearSearchHistory();
                  setState(() {});
                },
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text('清空', style: TextStyle(fontSize: 11.5, color: context.gc.muted)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in history)
                PillChip(
                  label: q,
                  active: false,
                  onTap: () {
                    _searchCtrl.text = q;
                    setState(() {
                      _q = q;
                      _category = 'all';
                      _type = 'all';
                      _status = 'all';
                    });
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _viewToggle() {
    return Container(
      decoration: BoxDecoration(
        color: context.gc.surfaceSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.gc.lineStrong),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _toggleBtn(Icons.grid_view, _view == 'grid', () => setState(() => _view = 'grid')),
          _toggleBtn(Icons.format_list_bulleted, _view == 'list', () => setState(() => _view = 'list')),
          _toggleBtn(Icons.photo_library_outlined, _view == 'photos', () => setState(() => _view = 'photos')),
        ],
      ),
    );
  }

  Widget _toggleBtn(IconData icon, bool active, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        margin: const EdgeInsets.all(3),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: active ? context.gc.primaryWeak : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 15, color: active ? context.gc.primary : context.gc.muted),
      ),
    );
  }

  Widget _categoryChips(AppStore store) {
    // 在用类筛选沿用资产口径的分类统计；待购 / 已处理 / 转卖类筛选按该范围的物品计数，
    // 否则只有待购物品的分类不会出现在这里
    final scoped = switch (_status) {
      'wishlist' || 'discarded' || 'listed' || 'sold' => true,
      _ => false,
    };
    final rows = <({Category category, int count})>[
      if (!scoped) ...[
        for (final r in store.categoryStats())
          if (r.count > 0) (category: r.category, count: r.count),
      ] else
        ..._scopedCategoryCounts(store),
    ];
    final total = scoped ? _statusScope(store).length : store.activeItems().length;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          PillChip(
            label: '全部 $total',
            active: _category == 'all',
            onTap: () => setState(() {
              _category = 'all';
              _type = 'all';
            }),
          ),
          const SizedBox(width: 8),
          for (final row in rows) ...[
            PillChip(
              label: '${row.category.name} ${row.count}',
              active: _category == row.category.id,
              dotColor: hexToColor(row.category.color),
              onTap: () => setState(() {
                _category = row.category.id;
                _type = 'all';
              }),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  /// 当前状态筛选下各分类的物品数（多的在前）
  List<({Category category, int count})> _scopedCategoryCounts(AppStore store) {
    final counts = <String, int>{};
    for (final it in _statusScope(store)) {
      counts[it.categoryId] = (counts[it.categoryId] ?? 0) + 1;
    }
    final rows = [
      for (final e in counts.entries)
        (
          category: store.getCategory(e.key) ?? Category(id: e.key, name: '未分类', color: '#8b8377'),
          count: e.value,
        ),
    ];
    rows.sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0 ? byCount : a.category.name.compareTo(b.category.name);
    });
    return rows;
  }

  /// 选中分类后的物品类型子筛选（该分类下没有类型时不显示）
  Widget _typeChips(AppStore store) {
    final types = store.typesForCategory(_category).toList();
    // 选中的类型暂时没有物品了也保留，避免筛选项凭空消失
    if (_type != 'all' && !types.contains(_type)) types.add(_type);
    if (types.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            PillChip(
              label: '全部类型',
              active: _type == 'all',
              onTap: () => setState(() => _type = 'all'),
            ),
            for (final t in types) ...[
              const SizedBox(width: 8),
              PillChip(label: t, active: _type == t, onTap: () => setState(() => _type = t)),
            ],
          ],
        ),
      ),
    );
  }

  List<Item> _currentList(AppStore store) {
    var items = _statusScope(store).toList();
    if (_category != 'all') {
      items = items.where((it) => it.categoryId == _category).toList();
    }
    if (_type != 'all') {
      items = items.where((it) => it.typeName == _type).toList();
    }
    final q = _q.trim().toLowerCase();
    if (q.isNotEmpty) {
      items = items.where((it) {
        final cat = store.getCategory(it.categoryId)?.name ?? '';
        final space = store.spacePathLabel(it.spaceId);
        final haystack = [
          it.name,
          cat,
          it.typeName,
          it.spec,
          it.purpose,
          it.purchaseChannel,
          space,
          it.tags.join(' '),
          it.note,
        ].join(' ').toLowerCase();
        return haystack.contains(q);
      }).toList();
    }
    switch (_sort) {
      case 'value':
        items.sort((a, b) => b.value.compareTo(a.value));
      case 'unused':
        items.sort((a, b) => store.daysSinceLastUse(b).compareTo(store.daysSinceLastUse(a)));
      case 'name':
        items.sort((a, b) => a.name.compareTo(b.name));
      case 'purchaseRecent':
        // 未填购入日期的排在最后
        items.sort((a, b) => (b.purchaseDate ?? '').compareTo(a.purchaseDate ?? ''));
      case 'purchaseEarly':
        items.sort((a, b) {
          final ka = a.purchaseDate ?? '';
          final kb = b.purchaseDate ?? '';
          if (ka.isEmpty != kb.isEmpty) return ka.isEmpty ? 1 : -1;
          return ka.compareTo(kb);
        });
      default:
        items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }
    return items;
  }

  /// 图片墙：只展示有照片的物品
  Widget _photosView(BuildContext context, AppStore store, List<Item> items) {
    final photoItems = items.where((it) => (it.image ?? '').isNotEmpty).toList();
    if (photoItems.isEmpty) {
      return EmptyState(
        icon: Icons.photo_library_outlined,
        title: '还没有带图片的物品',
        desc: '给物品拍张照，就能在这里快速浏览。',
        action: FilledButton.icon(
          onPressed: () => openItemForm(context),
          icon: const Icon(Icons.add, size: 14),
          label: const Text('新增物品'),
        ),
      );
    }
    final wide = isWide(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = wide ? 4 : 3;
        const gap = 10.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var i = 0; i < photoItems.length; i++)
              SizedBox(width: width, child: _photoCell(context, store, photoItems, i)),
          ],
        );
      },
    );
  }

  Widget _photoCell(BuildContext context, AppStore store, List<Item> photoItems, int index) {
    final item = photoItems[index];
    return Material(
      color: GColors.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => openImageViewer(context, photoItems, index),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              child: AspectRatio(
                aspectRatio: 1,
                child: ItemThumb(image: item.image, color: GColors.primary, size: double.infinity, iconSize: 32, fill: true),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    store.spacePathLabel(item.spaceId),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: context.gc.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(BuildContext context, AppStore store, List<Item> items) {
    if (_view == 'photos') {
      return _photosView(context, store, items);
    }
    if (_view == 'list') {
      return Column(
        children: [
          for (final item in items) ...[
            _listRow(context, store, item),
            const SizedBox(height: 10),
          ],
        ],
      );
    }
    final wide = isWide(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = wide ? 4 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items) SizedBox(width: width, child: _itemCard(context, store, item)),
          ],
        );
      },
    );
  }

  /* ------------------------- 网格卡片 ------------------------- */

  Widget _itemCard(BuildContext context, AppStore store, Item item) {
    final cat = store.getCategory(item.categoryId);
    final catColor = hexToColor(cat?.color);
    final unplaced = item.spaceId == null;
    final typeName = item.typeName.trim();
    return Material(
      key: ValueKey('item-card-${item.id}'),
      color: context.gc.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => openItemDetail(context, item.id),
        borderRadius: BorderRadius.circular(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _cardThumb(context, item, catColor, withOverlay: true),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Icon(Icons.push_pin, size: 11, color: unplaced ? context.gc.amber : context.gc.muted2),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          unplaced ? '尚未归位' : store.spacePathLabel(item.spaceId),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: unplaced ? context.gc.amber : context.gc.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  // 分类 · 物品类型：固定单行，放不下就省略，保证同一行卡片等高
                  const SizedBox(height: 7),
                  Row(
                    children: [
                      Flexible(
                        child: _chip(
                          context,
                          cat?.name ?? '未分类',
                          color: catColor,
                          bg: catColor.withValues(alpha: 0.12),
                          maxWidth: double.infinity,
                        ),
                      ),
                      if (typeName.isNotEmpty) ...[
                        const SizedBox(width: 5),
                        Flexible(child: _chip(context, typeName, maxWidth: double.infinity)),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      // 价格独占按钮左侧的剩余宽度：正常完整显示，金额极大时才省略
                      Expanded(
                        child: Text(
                          money(item.value),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                        ),
                      ),
                      // 待购物品还没买到，不能记使用
                      if (!item.isWishlist) ...[
                        _cardAction(context, store, item, Icons.check, '记一次使用', () {
                          store.logUsage(item.id, type: 'use');
                          toast(context, '已记录使用「${item.name}」');
                        }),
                        const SizedBox(width: 2),
                      ],
                      _cardAction(context, store, item, Icons.edit_outlined, '编辑', () {
                        openItemForm(context, item);
                      }),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cardThumb(BuildContext context, Item item, Color catColor, {required bool withOverlay}) {
    final saleLabel = _saleLabel(item);
    return Container(
      decoration: BoxDecoration(
        color: catColor.withValues(alpha: 0.07),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
      ),
      child: AspectRatio(
        aspectRatio: 1.55,
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: item.image != null
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: ItemThumb(
                          image: item.image,
                          color: catColor,
                          size: double.infinity,
                          iconSize: 30,
                          fill: true,
                        ),
                      )
                    : Center(child: Icon(Icons.inventory_2_outlined, size: 30, color: catColor)),
              ),
            ),
            if (withOverlay)
              // 左上：闲鱼在售 / 已售标签；右上：状态徽章
              Positioned(
                top: 8,
                left: 8,
                right: 8,
                child: Row(
                  // 转卖标签是唯一的弹性子项，能用到状态徽章之外的整行宽度；多余的空间靠两端对齐分掉
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (saleLabel != null)
                      Flexible(
                        child: _chip(
                          context,
                          saleLabel,
                          color: _saleColor(context, item),
                          bg: _saleWeakColor(context, item),
                          maxWidth: double.infinity,
                        ),
                      ),
                    StatusBadge(status: item.status),
                  ],
                ),
              ),
            if (withOverlay && item.quantity > 1)
              Positioned(
                bottom: 8,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '×${item.quantity}',
                    style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 在售 / 已售标签（「闲鱼 ¥x」/「已售 ¥x」），其余物品返回 null
  String? _saleLabel(Item item) {
    if (item.isOnSale) {
      final price = item.listingPrice;
      return price == null ? '闲鱼在售' : '闲鱼 ${money(price)}';
    }
    if (item.sold) {
      final price = item.disposalPrice;
      return price == null ? '已售出' : '已售 ${money(price)}';
    }
    return null;
  }

  Color _saleColor(BuildContext context, Item item) =>
      item.sold ? context.gc.primary : context.gc.accent;

  Color _saleWeakColor(BuildContext context, Item item) =>
      item.sold ? context.gc.primaryWeak : context.gc.accentWeak;

  /// 单行小标签（超长省略）：不传 [color] 为灰底描边样式
  Widget _chip(BuildContext context, String text, {Color? color, Color? bg, double maxWidth = 110}) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bg ?? context.gc.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
          border: color == null ? Border.all(color: context.gc.line) : null,
        ),
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            fontWeight: color == null ? null : FontWeight.w600,
            color: color ?? context.gc.muted,
          ),
        ),
      ),
    );
  }

  Widget _cardAction(BuildContext context, AppStore store, Item item, IconData icon, String tip, VoidCallback onTap) {
    return SizedBox(
      width: 30,
      height: 30,
      child: IconButton(
        onPressed: onTap,
        icon: Icon(icon, size: 15),
        color: context.gc.muted,
        tooltip: tip,
        padding: EdgeInsets.zero,
        iconSize: 15,
      ),
    );
  }

  /* ------------------------- 列表行 ------------------------- */

  Widget _listRow(BuildContext context, AppStore store, Item item) {
    final cat = store.getCategory(item.categoryId);
    final catColor = hexToColor(cat?.color);
    final typeName = item.typeName.trim();
    final saleLabel = _saleLabel(item);
    return Material(
      color: context.gc.surface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: () => openItemDetail(context, item.id),
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              item.image != null
                  ? ItemThumb(image: item.image, color: catColor, size: 54, iconSize: 22, fill: true)
                  : ItemThumb(image: null, color: catColor, size: 54, iconSize: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [cat?.name ?? '未分类', if (typeName.isNotEmpty) typeName, store.spacePathLabel(item.spaceId)]
                          .join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, color: context.gc.muted),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        StatusBadge(status: item.status),
                        if (item.quantity > 1) ...[
                          const SizedBox(width: 6),
                          TagChip(text: '×${item.quantity}'),
                        ],
                        if (saleLabel != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: _chip(
                              context,
                              saleLabel,
                              color: _saleColor(context, item),
                              bg: _saleWeakColor(context, item),
                              maxWidth: double.infinity,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(money(item.value), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.gc.ink)),
              const SizedBox(width: 4),
              // 待购物品还没买到，不能记使用
              if (!item.isWishlist)
                _cardAction(context, store, item, Icons.check, '记一次使用', () {
                  store.logUsage(item.id, type: 'use');
                  toast(context, '已记录使用「${item.name}」');
                }),
              _cardAction(context, store, item, Icons.edit_outlined, '编辑', () {
                openItemForm(context, item);
              }),
            ],
          ),
        ),
      ),
    );
  }
}
