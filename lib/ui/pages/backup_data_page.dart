/// 备份数据页：导出完整备份（JSON）/ 从备份文件恢复（JSON）/ 恢复备份（读不出来的原始数据）
/// （自设置页「数据管理」迁出，与 Web 版备份格式互通）
library;

import 'package:material_ui/material_ui.dart';

import '../../services/dates.dart';
import '../../services/file_io.dart' as file_io;
import '../../services/format.dart';
import '../../store/app_store.dart';
import '../../store/recovery_store.dart';
import '../theme.dart';
import '../widgets.dart';

/// 打开备份数据页
Future<void> openBackupDataPage(BuildContext context) {
  return Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BackupDataPage()));
}

/// 留存时间 → 文件名里的时间戳（`20261213-172001`）
String _fileStamp(String at) {
  final d = DateTime.tryParse(at);
  if (d == null) return toISODate();
  String p2(int n) => n.toString().padLeft(2, '0');
  return '${d.year}${p2(d.month)}${p2(d.day)}-${p2(d.hour)}${p2(d.minute)}${p2(d.second)}';
}

class BackupDataPage extends StatefulWidget {
  const BackupDataPage({super.key});

  @override
  State<BackupDataPage> createState() => _BackupDataPageState();
}

class _BackupDataPageState extends State<BackupDataPage> {
  AppStore get store => AppStore.instance;

  @override
  Widget build(BuildContext context) {
    final canPick = file_io.filePickSupported;

    return Scaffold(
      backgroundColor: context.gc.bg,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        backgroundColor: context.gc.bg,
        surfaceTintColor: context.gc.bg,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, size: 20),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('备份数据', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: context.gc.ink)),
        actions: const [SizedBox(width: 8)],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final backups = store.recoveryBackups;
          return pageContainer(
            context,
            children: [
              PageHeader(
                title: '备份数据',
                sub: '备份文件与 Web 版互通 · 包含物品、空间、分类与使用记录',
              ),
              SectionCard(
                title: '导出备份',
                sub: '生成 JSON 备份文件（手机端走系统分享，桌面端弹保存对话框）',
                child: SettingRow(
                  title: '导出完整备份',
                  desc: '包含 ${store.items.length} 件物品与全部设置，恢复时整体覆盖',
                  action: FilledButton.icon(
                    onPressed: () => _exportJson(context),
                    icon: const Icon(Icons.download_outlined, size: 14),
                    label: const Text('导出 JSON'),
                  ),
                ),
              ),
              const SizedBox(height: kSectionGap),
              SectionCard(
                title: '导入备份',
                sub: canPick
                    ? '从 JSON 备份恢复，会覆盖当前全部数据（恢复前建议先导出一份）'
                    : '手机端暂不支持文件导入，请使用 Web 或桌面端操作',
                child: SettingRow(
                  title: '从备份文件恢复',
                  desc: '选择 guiwu-backup-*.json 或 Web 版导出的备份',
                  action: OutlinedButton.icon(
                    onPressed: canPick ? () => _importJson(context) : null,
                    icon: const Icon(Icons.upload_outlined, size: 14),
                    label: const Text('选择文件'),
                  ),
                ),
              ),
              // 有恢复备份（本地数据读不出来时自动留存）才显示这一区
              if (backups.isNotEmpty) ...[
                const SizedBox(height: kSectionGap),
                SectionCard(
                  title: '恢复备份',
                  sub: '本地数据读不出来时自动留存的原始数据，可导出保存',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (store.pendingRecovery != null) _pendingNotice(context),
                      for (final (index, backup) in backups.indexed) ...[
                        _recoveryRow(
                          context,
                          backup,
                          index,
                          pending: store.pendingRecovery != null && index == 0,
                        ),
                        if (index != backups.length - 1) const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Future<void> _exportJson(BuildContext context) async {
    final store = AppStore.instance;
    final ok = await file_io.exportTextFile(
      fileName: 'guiwu-backup-${toISODate()}.json',
      content: store.exportJson(),
      mime: 'application/json',
    );
    if (ok && context.mounted) toast(context, '备份已导出');
  }

  Future<void> _importJson(BuildContext context) async {
    final content = await file_io.pickTextFileContent(
      label: 'JSON 备份',
      extensions: ['json'],
      mime: 'application/json',
    );
    if (content == null || !context.mounted) return;
    final ok = await confirmDialog(
      context,
      title: '导入备份',
      message: '导入会覆盖当前全部数据，建议先导出一次备份。确定继续吗？',
      confirmText: '继续导入',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    try {
      AppStore.instance.importJson(content);
      toast(context, '数据已导入');
    } catch (err) {
      toast(context, err is FormatException ? err.message : '导入失败，文件格式不正确', error: true);
    }
  }

  /* ------------------------- 恢复备份 ------------------------- */

  /// 原数据还没能写进备份时的说明（此时应用不会保存新数据）
  Widget _pendingNotice(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: context.gc.amberWeak, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 18, color: context.gc.amber),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '有一份原始数据还没能写进备份（多半是本地存储空间不足）。在它备份成功之前，应用不会保存新的数据。'
                '可以先把它导出保存，或者删除它让应用继续保存。',
                style: TextStyle(fontSize: 12.5, color: context.gc.inkSoft, height: 1.6),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _recoveryRow(BuildContext context, RecoveryBackup backup, int index, {required bool pending}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(
            pending ? Icons.hourglass_top_rounded : Icons.history_rounded,
            size: 17,
            color: pending ? context.gc.amber : context.gc.muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        formatDateTime(backup.at),
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: context.gc.ink),
                      ),
                    ),
                    const SizedBox(width: 6),
                    MiniBadge(label: backup.reasonLabel, color: context.gc.amber, bg: context.gc.amberWeak),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  pending ? '原始数据 · ${bytesText(backup.bytes)}（还没写进备份）' : '原始数据 · ${bytesText(backup.bytes)}',
                  style: TextStyle(fontSize: 12, color: context.gc.muted, height: 1.4),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 30,
            height: 30,
            child: IconButton(
              onPressed: () => _exportRecovery(backup),
              icon: const Icon(Icons.download_outlined, size: 15),
              tooltip: '导出这份原始数据',
              color: context.gc.primary,
              padding: EdgeInsets.zero,
            ),
          ),
          SizedBox(
            width: 30,
            height: 30,
            child: IconButton(
              onPressed: () => _deleteRecovery(backup, index, pending: pending),
              icon: const Icon(Icons.delete_outline, size: 15),
              tooltip: pending ? '放弃这份原始数据' : '删除恢复备份',
              color: context.gc.danger,
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportRecovery(RecoveryBackup backup) async {
    final ok = await file_io.exportTextFile(
      fileName: 'guiwu-recovery-${_fileStamp(backup.at)}.json',
      content: backup.raw,
      mime: 'application/json',
    );
    if (ok && mounted) toast(context, '恢复备份已导出');
  }

  Future<void> _deleteRecovery(RecoveryBackup backup, int index, {required bool pending}) async {
    final ok = await confirmDialog(
      context,
      title: pending ? '放弃这份原始数据' : '删除恢复备份',
      message: pending
          ? '这份原始数据还没能写进备份，删除后无法找回。应用会改为保存当前显示的数据，确定删除吗？'
          : '删除 ${formatDateTime(backup.at)} 留存的这份原始数据？删除后无法恢复。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await store.removeRecoveryBackup(index);
    } catch (_) {
      if (mounted) toast(context, '删除失败，本地存储可能暂时写不进去', error: true);
    }
  }
}
