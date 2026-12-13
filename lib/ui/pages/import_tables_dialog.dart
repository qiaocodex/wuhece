/// 选择要导入的工作表：Excel 里有多张带数据的物品表时弹出
library;

import 'package:material_ui/material_ui.dart';

import '../../services/item_import.dart';
import '../theme.dart';
import '../widgets.dart';

/// 返回选中的表名；取消返回 null
Future<List<String>?> chooseImportTables(BuildContext context, List<ItemTable> tables) {
  return showResponsive<List<String>>(
    context,
    maxWidth: 480,
    builder: (_) => _ImportTablesDialog(tables: tables),
  );
}

class _ImportTablesDialog extends StatefulWidget {
  const _ImportTablesDialog({required this.tables});

  final List<ItemTable> tables;

  @override
  State<_ImportTablesDialog> createState() => _ImportTablesDialogState();
}

class _ImportTablesDialogState extends State<_ImportTablesDialog> {
  late final Set<String> _selected;

  @override
  void initState() {
    super.initState();
    // 默认只勾「总表」（有则取之），否则勾第一张：其余表常是同一批物品的不同视图，
    // 全选会把同一件物品重复导入
    final mains = widget.tables.where((t) => t.name.contains('总表')).toList();
    _selected = {
      if (widget.tables.isNotEmpty) (mains.isNotEmpty ? mains.first : widget.tables.first).name,
    };
  }

  @override
  Widget build(BuildContext context) {
    return FormScaffold(
      title: '选择要导入的工作表',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '这份 Excel 里有 ${widget.tables.length} 张带数据的物品表。'
            '如果其他表只是同一批物品的不同视图，只勾「总表」即可，避免重复导入。',
            style: TextStyle(fontSize: 12.5, color: context.gc.muted, height: 1.6),
          ),
          const SizedBox(height: 6),
          for (final table in widget.tables)
            CheckboxListTile(
              value: _selected.contains(table.name),
              onChanged: (checked) => setState(() {
                if (checked == true) {
                  _selected.add(table.name);
                } else {
                  _selected.remove(table.name);
                }
              }),
              title: Text(table.name, style: TextStyle(fontSize: 13.5, color: context.gc.ink)),
              subtitle: Text('${table.rows.length} 行', style: TextStyle(fontSize: 12, color: context.gc.muted)),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: const EdgeInsets.symmetric(horizontal: 4),
              activeColor: context.gc.primary,
            ),
        ],
      ),
      actions: [
        OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected.toList()),
          child: Text('导入所选 ${_selected.length} 张'),
        ),
      ],
    );
  }
}
