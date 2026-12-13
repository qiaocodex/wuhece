/// 数据分析（对应 Web 版 analytics.js）
library;

import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

import '../../models/models.dart';
import '../../services/dates.dart';
import '../../services/format.dart';
import '../../store/app_store.dart';
import '../shell.dart';
import '../theme.dart';
import '../widgets.dart';
import 'item_detail.dart';
import '../widgets/line_chart.dart';

class AnalyticsPage extends StatelessWidget {
  const AnalyticsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppStore.instance;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final stats = store.siteStats();
        final cats = store.categoryStats().where((c) => c.count > 0).toList()
          ..sort((a, b) => b.value.compareTo(a.value));
        // 待购还没买到，不算状态分布
        final statuses =
            store.statusStats().where((s) => s.count > 0 && s.key != 'discarded' && s.key != 'wishlist').toList();
        final List<({Space room, SpaceUsage usage})> rooms =
            store.rootSpaces().map((r) => (room: r, usage: store.spaceUsage(r.id))).toList()
              ..sort((a, b) => (b.usage.pct ?? 0).compareTo(a.usage.pct ?? 0));
        final years = store.purchaseYearStats();
        final ranking = store.usageRanking(6);
        final active = store.activeItems();
        final inUseCount = active.where((it) => it.status == 'in_use').length;
        final idleValue = active.where((it) => it.status == 'idle').fold(0.0, (s, it) => s + it.value);
        final avgValue = active.isEmpty ? 0.0 : stats.value / active.length;
        final inUsePct = active.isEmpty ? 0 : (inUseCount / active.length * 100).round();
        final maxCatValue = cats.isEmpty ? 1.0 : cats.map((c) => c.value).reduce(max);
        final maxYearCount = years.isEmpty ? 1 : years.map((y) => y.count).reduce(max);
        final disposal = store.disposalStats();
        final series = store.monthlyAssetSeries();
        final recentDisposed = store.disposedItems().toList()
          ..sort((a, b) => (b.disposedAt ?? '').compareTo(a.disposedAt ?? ''));
        final wishlist = store.wishlistItems();
        final wishValue = wishlist.fold(0.0, (s, it) => s + it.value);
        final spend = store.purchaseSpendStats();

        return pageContainer(
          context,
          children: [
            const PageHeader(title: '数据分析', sub: '看清资产结构、空间压力与使用习惯'),
            StatGrid(children: [
              StatCard(
                icon: Icons.account_balance_wallet_outlined,
                label: '在用资产总值',
                value: money(stats.value),
                hint: '共 ${stats.quantity} 件物品',
              ),
              StatCard(
                icon: Icons.sell_outlined,
                label: '平均单件价值',
                value: money(avgValue),
                hint: '按物品条目数计算',
                iconBg: context.gc.blueWeak,
                iconColor: context.gc.blue,
              ),
              StatCard(
                icon: Icons.check_circle_outline,
                label: '在用比例',
                value: '$inUsePct',
                valueSuffix: '%',
                hint: '$inUseCount 件处于在用状态',
                iconBg: context.gc.primaryWeak,
                iconColor: context.gc.primary,
              ),
              StatCard(
                icon: Icons.schedule,
                label: '闲置资产价值',
                value: money(idleValue),
                hint: '可考虑转售或转赠',
                iconBg: context.gc.amberWeak,
                iconColor: context.gc.amber,
              ),
            ]),
            const SizedBox(height: kSectionGap),
            twoColumns(
              context,
              _categoryValueCard(cats, maxCatValue),
              _categoryDonutCard(cats, active.length),
            ),
            const SizedBox(height: kSectionGap),
            twoColumns(
              context,
              _roomUsageCard(context, rooms),
              _statusCard(context, statuses, active.length),
            ),
            const SizedBox(height: kSectionGap),
            twoColumns(
              context,
              _yearCard(context, years, maxYearCount),
              _rankingCard(context, ranking),
            ),
            const SizedBox(height: kSectionGap),
            StatGrid(children: [
              StatCard(
                icon: Icons.delete_sweep_outlined,
                label: '已处置物品',
                value: '${disposal.count}',
                valueSuffix: '件',
                hint: '原值合计 ${money(disposal.originalValue)}',
                iconBg: context.gc.bgDeep,
                iconColor: context.gc.inkSoft,
              ),
              StatCard(
                icon: Icons.savings_outlined,
                label: '处置残值',
                value: money(disposal.salvage),
                hint: '卖出 / 回收所得',
                iconBg: context.gc.primaryWeak,
                iconColor: context.gc.primary,
              ),
              StatCard(
                icon: Icons.trending_down,
                label: '残值回收率',
                value: '${disposal.recoveryPct}',
                valueSuffix: '%',
                hint: '残值 ÷ 对应原值',
                iconBg: context.gc.accentWeak,
                iconColor: context.gc.accent,
              ),
              StatCard(
                icon: Icons.shopping_cart_outlined,
                label: '待购物品',
                value: '${wishlist.length}',
                valueSuffix: '件',
                hint: wishValue > 0 ? '预计花费 ${money(wishValue)}，不计入资产' : '尚未购入，不计入资产',
                iconBg: context.gc.amberWeak,
                iconColor: context.gc.amber,
              ),
            ]),
            const SizedBox(height: kSectionGap),
            twoColumns(
              context,
              _resaleCard(context, store.xianyuStats()),
              _spendCard(context, spend),
            ),
            const SizedBox(height: kSectionGap),
            twoColumns(
              context,
              _disposalCard(context, recentDisposed),
              _trendCard(series),
            ),
          ],
        );
      },
    );
  }

  Widget _categoryValueCard(List<CategoryStat> cats, double maxCatValue) {
    return SectionCard(
      title: '分类资产价值',
      sub: '按当前在用物品计算',
      child: cats.isEmpty
          ? const EmptyState(title: '暂无数据', desc: '添加物品后即可看到分类价值分布。', icon: Icons.sell_outlined)
          : Column(
              children: [
                for (final c in cats.take(8))
                  MeterBar(
                    name: c.category.name,
                    valueText: '${money(c.value)} · ${c.count} 件',
                    pct: (c.value / maxCatValue * 100).round(),
                    color: hexToColor(c.category.color),
                    leading: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: hexToColor(c.category.color),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _categoryDonutCard(List<CategoryStat> cats, int activeCount) {
    return SectionCard(
      title: '分类数量分布',
      sub: '各分类物品条目占比',
      child: cats.isEmpty
          ? const EmptyState(title: '暂无数据', icon: Icons.donut_large)
          : Row(
              children: [
                DonutChart(
                  segments: [
                    for (final c in cats) DonutSegment(value: c.count.toDouble(), color: hexToColor(c.category.color)),
                  ],
                  centerTitle: '$activeCount',
                  centerSub: '件物品',
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: LegendList(
                    rows: [
                      for (final c in cats.take(6))
                        LegendRow(
                          color: hexToColor(c.category.color),
                          label: c.category.name,
                          value: '${c.count} 件',
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _roomUsageCard(BuildContext context, List<({Space room, SpaceUsage usage})> rooms) {
    return SectionCard(
      title: '房间利用率',
      sub: '库存容量压力排行',
      action: TextButton(
        onPressed: () => ShellNav.maybeOf(context)?.go(2),
        style: TextButton.styleFrom(padding: EdgeInsets.symmetric(horizontal: 6), minimumSize: Size.zero, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('管理空间', style: TextStyle(fontSize: 12.5, color: context.gc.muted)),
          Icon(Icons.chevron_right, size: 14, color: context.gc.muted2),
        ]),
      ),
      child: rooms.isEmpty
          ? const EmptyState(
              title: '还没有空间',
              desc: '创建房间与收纳单元后，可以查看容量使用情况。',
              icon: Icons.space_dashboard_outlined,
            )
          : Column(
              children: [
                for (final row in rooms)
                  MeterBar(
                    name: row.room.name,
                    valueText: '${row.usage.count} 件${row.usage.capacity > 0 ? ' / ${row.usage.capacity}' : ''}'
                        '${row.usage.pct == null ? '' : ' · ${row.usage.pct}%'}',
                    pct: row.usage.pct,
                  ),
              ],
            ),
    );
  }

  Widget _statusCard(BuildContext context, List<StatusCount> statuses, int activeCount) {
    return SectionCard(
      title: '物品状态',
      sub: '在用 / 闲置 / 借出分布',
      child: statuses.isEmpty
          ? const EmptyState(title: '暂无数据', icon: Icons.sell_outlined)
          : Column(
              children: [
                for (final s in statuses)
                  MeterBar(
                    name: s.label,
                    valueText: '${s.count} 件 · ${activeCount == 0 ? 0 : (s.count / activeCount * 100).round()}%',
                    pct: activeCount == 0 ? 0 : (s.count / activeCount * 100).round(),
                    color: switch (s.key) {
                      'in_use' => context.gc.primary,
                      'idle' => context.gc.amber,
                      'lent' => context.gc.blue,
                      _ => context.gc.muted2,
                    },
                  ),
              ],
            ),
    );
  }

  Widget _yearCard(BuildContext context, List<YearStat> years, int maxYearCount) {
    return SectionCard(
      title: '购入年份分布',
      sub: '了解物品的新旧结构与沉没成本',
      child: years.isEmpty
          ? const EmptyState(title: '暂无购入时间数据', icon: Icons.schedule)
          : Column(
              children: [
                for (final y in years)
                  MeterBar(
                    name: '${y.year} 年',
                    valueText: '${y.count} 件 · ${money(y.value)}',
                    pct: (y.count / maxYearCount * 100).round(),
                    color: context.gc.accent,
                  ),
              ],
            ),
    );
  }

  Widget _rankingCard(BuildContext context, List<UsageRankRow> ranking) {
    return SectionCard(
      title: '高频使用物品',
      sub: '按使用记录次数统计',
      child: ranking.isEmpty
          ? const EmptyState(
              title: '还没有使用记录',
              desc: '在物品详情里记录使用，可以更好判断使用频率。',
              icon: Icons.bar_chart,
            )
          : Column(
              children: [
                for (var i = 0; i < ranking.length; i++)
                  InkWell(
                    onTap: () => openItemDetail(context, ranking[i].item.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                      child: Row(
                        children: [
                          Container(
                            width: 22,
                            height: 22,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: i < 3 ? context.gc.primaryWeak : context.gc.bgDeep,
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: i < 3 ? context.gc.primary : context.gc.muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        ranking[i].item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 12.5, color: context.gc.inkSoft),
                                      ),
                                    ),
                                    Text(
                                      '${ranking[i].uses} 次',
                                      style: TextStyle(fontSize: 11.5, color: context.gc.muted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: ranking[0].uses == 0
                                        ? 0
                                        : ranking[i].uses / ranking[0].uses,
                                    minHeight: 6,
                                    backgroundColor: context.gc.bgDeep,
                                    valueColor: AlwaysStoppedAnimation(context.gc.primary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _disposalCard(BuildContext context, List<Item> recentDisposed) {
    return SectionCard(
      title: '处置记录',
      sub: '最近处置 / 售出的物品与回收金额',
      child: recentDisposed.isEmpty
          ? const EmptyState(
              title: '还没有处置记录',
              desc: '在整理建议或物品详情里「处理掉」或「登记售出」物品后，这里会记录回收金额与回收率。',
              icon: Icons.delete_sweep_outlined,
            )
          : Column(
              children: [
                for (final item in recentDisposed.take(6))
                  InkWell(
                    onTap: () => openItemDetail(context, item.id),
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: context.gc.ink,
                                        ),
                                      ),
                                    ),
                                    // 售出与送人 / 回收 / 丢弃区分开
                                    if (item.sold) ...[
                                      const SizedBox(width: 6),
                                      MiniBadge(
                                        label: '已售',
                                        color: context.gc.primary,
                                        bg: context.gc.primaryWeak,
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  item.sold
                                      ? '售出于 ${item.disposedAt != null ? formatDate(item.disposedAt) : '—'}'
                                          ' · 原值 ${money(item.value)}'
                                      : '处置于 ${item.disposedAt != null ? formatDate(item.disposedAt) : '—'}'
                                          ' · 原值 ${money(item.value)}',
                                  style: TextStyle(fontSize: 11.5, color: context.gc.muted),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                item.sold ? '到账' : '残值',
                                style: TextStyle(fontSize: 10.5, color: context.gc.muted2),
                              ),
                              Text(
                                item.disposalPrice != null ? money(item.disposalPrice!) : '—',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: item.disposalPrice != null ? context.gc.primary : context.gc.muted2,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  /* ------------------------- 闲鱼转卖 / 购入支出 ------------------------- */

  Widget _resaleCard(
    BuildContext context,
    ({int listedCount, double listedAsk, int soldCount, double soldIncome, double soldCost, int recoveryPct}) stats,
  ) {
    final store = AppStore.instance;
    // 在售的排前面，其后是按出售日期从近到远的已售物品；与右侧「购入支出」等高，只列最近 5 条，
    // 完整清单在物品库的「闲鱼在售 / 已售出」筛选里
    final rows = [...store.xianyuListedItems(), ...store.soldItems()];
    return SectionCard(
      title: '闲鱼转卖',
      sub: '挂闲鱼的标价、售出到账与回收率',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _tile(context, '闲鱼在售', '${stats.listedCount} 件', '标价合计 ${money(stats.listedAsk)}',
                  color: context.gc.accent, weak: context.gc.accentWeak),
              const SizedBox(width: 8),
              _tile(context, '已售出', '${stats.soldCount} 件', '到账合计 ${money(stats.soldIncome)}',
                  color: context.gc.primary, weak: context.gc.primaryWeak),
              const SizedBox(width: 8),
              _tile(context, '转卖回收率', '${stats.recoveryPct}%', '到账 ÷ 售出原值',
                  color: context.gc.blue, weak: context.gc.blueWeak),
            ],
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            const EmptyState(
              title: '还没有转卖记录',
              desc: '在物品表单里打开「挂闲鱼」，卖出后点「登记售出」，这里会汇总标价、到账与回收率。',
              icon: Icons.storefront_outlined,
            )
          else
            for (final item in rows.take(5))
              InkWell(
                onTap: () => openItemDetail(context, item.id),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                            ),
                            Text(
                              item.sold
                                  ? '售出于 ${item.disposedAt != null ? formatDate(item.disposedAt) : '—'}'
                                      ' · 购入 ${money(item.price)}'
                                  : '挂闲鱼中 · 购入 ${money(item.price)}',
                              style: TextStyle(fontSize: 11.5, color: context.gc.muted),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            item.sold ? '到账' : '在售',
                            style: TextStyle(fontSize: 10.5, color: context.gc.muted2),
                          ),
                          Text(
                            item.sold
                                ? (item.disposalPrice != null ? money(item.disposalPrice!) : '—')
                                : (item.listingPrice != null ? money(item.listingPrice!) : '—'),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: item.sold ? context.gc.primary : context.gc.accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _spendCard(BuildContext context, PurchaseSpendStats spend) {
    return SectionCard(
      title: '购入支出',
      sub: '按购入日期统计已购入物品的花费（不含待购）',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _tile(context, '本月', money(spend.month), '${spend.monthCount} 件',
                  color: context.gc.primary, weak: context.gc.primaryWeak),
              const SizedBox(width: 8),
              _tile(context, '今年', money(spend.year), '${spend.yearCount} 件',
                  color: context.gc.blue, weak: context.gc.blueWeak),
              const SizedBox(width: 8),
              _tile(context, '累计', money(spend.total), '${spend.totalCount} 件有购入日期',
                  color: context.gc.ink, weak: context.gc.surfaceSoft),
            ],
          ),
          const SizedBox(height: 14),
          Text('近 12 个月', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.gc.ink)),
          const SizedBox(height: 8),
          _monthBars(context, spend.months),
        ],
      ),
    );
  }

  /// 区块顶部的小统计块（等宽三列）
  Widget _tile(
    BuildContext context,
    String label,
    String value,
    String hint, {
    required Color color,
    required Color weak,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(color: weak, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 11.5, color: context.gc.muted)),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: color, height: 1.2),
            ),
            const SizedBox(height: 2),
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: context.gc.muted),
            ),
          ],
        ),
      ),
    );
  }

  /// 近 N 个月的购入支出柱状图（长按 / 悬停看明细）
  Widget _monthBars(BuildContext context, List<PurchaseMonthPoint> months) {
    final maxAmount = months.fold<double>(0, (m, p) => p.amount > m ? p.amount : m);
    if (maxAmount <= 0) {
      return const EmptyState(
        title: '还没有购入日期数据',
        desc: '给物品填写购入日期后，这里会按月统计购入支出。',
        icon: Icons.calendar_month_outlined,
      );
    }
    return SizedBox(
      height: 140,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final p in months)
            Expanded(
              child: Tooltip(
                message: '${p.month}：${p.count} 件 · ${money(p.amount)}',
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: Column(
                    children: [
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final height = constraints.maxHeight;
                            return Align(
                              alignment: Alignment.bottomCenter,
                              child: Container(
                                // 当月高亮；没有购入的月份留一条细线占位
                                width: double.infinity,
                                height: p.amount <= 0 ? 2 : (p.amount / maxAmount * height).clamp(3.0, height),
                                decoration: BoxDecoration(
                                  color: p.amount <= 0
                                      ? context.gc.lineStrong
                                      : (p == months.last ? context.gc.primary : context.gc.primary.withValues(alpha: 0.45)),
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${int.parse(p.month.substring(5))}月',
                        style: TextStyle(fontSize: 10, color: context.gc.muted2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _trendCard(List<AssetMonthPoint> series) {
    return SectionCard(
      title: '月度资产变化',
      sub: '按月累计购入 − 处置回收',
      child: series.isEmpty
          ? const EmptyState(
              title: '暂无资产数据',
              desc: '录入物品后即可看到资产变化曲线。',
              icon: Icons.show_chart,
            )
          : AssetTrendChart(points: series),
    );
  }
}
