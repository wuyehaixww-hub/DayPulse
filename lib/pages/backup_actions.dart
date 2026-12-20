import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/store.dart';
import '../logic/calc.dart';
import '../logic/export.dart';
import '../logic/today_controller.dart';

/// Copies full JSON backup to clipboard and updates `lastBackupAt` (PRD §4.4 F-E01).
Future<void> copyJsonBackupAction({
  required TodayController controller,
  required void Function(String message) onMessage,
}) async {
  final jsonStr = await controller.prepareBackupJson();
  await Clipboard.setData(ClipboardData(text: jsonStr));
  await controller.markBackupCompleted();
  final count = controller.repository.records.length;
  unawaited(HapticFeedback.lightImpact());
  onMessage('已复制备份（$count 天）');
}

/// Writes JSON backup to temp file and opens system share sheet (PRD §4.4 F-E01).
Future<void> shareJsonBackupAction({
  required TodayController controller,
  required void Function(String message) onMessage,
}) async {
  try {
    final jsonStr = await controller.prepareBackupJson();
    final tempDir = await getTemporaryDirectory();
    final fileName = buildJsonBackupFileName(controller.now);
    final file = File('${tempDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(jsonStr, flush: true);

    final result = await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile(
            file.path,
            mimeType: 'application/json',
            name: fileName,
          ),
        ],
        fileNameOverrides: <String>[fileName],
      ),
    );
    if (result.status != ShareResultStatus.dismissed) {
      await controller.markBackupCompleted();
    }
  } catch (_) {
    onMessage('分享失败，可改用复制 JSON 备份');
  }
}

/// Validates clipboard JSON backup, previews replacement counts, and restores (PRD §4.4 F-E02).
Future<void> restoreBackupFromClipboardAction({
  required BuildContext context,
  required TodayController controller,
  required void Function(String message) onMessage,
}) async {
  final data = await Clipboard.getData(Clipboard.kTextPlain);
  final raw = data?.text ?? '';
  if (!context.mounted) {
    return;
  }
  if (raw.trim().isEmpty) {
    onMessage('剪贴板为空，请先复制 JSON 备份');
    return;
  }

  final RestorePreview preview;
  try {
    preview = controller.previewRestore(raw);
  } on BackupValidationException catch (e) {
    onMessage('备份校验失败：${e.message}');
    return;
  }

  final timerHint = preview.hasRunningStudyTimer
      ? '\n\n当前进行中的自学计时将被取消。'
      : '';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('确认恢复备份'),
        content: Text(
          '将用备份中的 ${preview.incomingCount} 天替换当前 ${preview.currentCount} 天。$timerHint',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认替换'),
          ),
        ],
      );
    },
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  await controller.applyRestore(preview.payload);
  unawaited(HapticFeedback.mediumImpact());
  onMessage('已恢复 ${preview.incomingCount} 天记录');
}

/// Rolls back to `preRestoreSnapshot` after explicit confirmation (PRD §4.4 F-E03).
Future<void> rollbackBackupAction({
  required BuildContext context,
  required TodayController controller,
  required void Function(String message) onMessage,
}) async {
  final snapshot = controller.meta.preRestoreSnapshot;
  if (snapshot == null) {
    return;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: const Text('回退到恢复前'),
        content: Text(
          '将恢复至备份替换前的 ${snapshot.records.length} 天记录，回退后该快照将被清空。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认回退'),
          ),
        ],
      );
    },
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  final ok = await controller.rollbackRestore();
  if (ok) {
    unawaited(HapticFeedback.mediumImpact());
    onMessage('已回退到恢复前数据');
  }
}

/// Exports UTF-8 BOM CSV to temp directory and invokes system share sheet (PRD §4.4 F-E07 & §6.4).
Future<void> shareCsvExportAction({
  required StatsPeriod period,
  required StatsSummary summary,
  required void Function(String message) onMessage,
}) async {
  if (summary.dailyRows.isEmpty) {
    onMessage('当前范围暂无记录');
    return;
  }

  try {
    final csv = buildCsvExport(summary.dailyRows);
    final fileName = buildCsvFileName(period: period, rows: summary.dailyRows);
    final tempDir = await getTemporaryDirectory();
    final file = File('${tempDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(csv, flush: true);

    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[
          XFile(
            file.path,
            mimeType: 'text/csv',
            name: fileName,
          ),
        ],
        fileNameOverrides: <String>[fileName],
      ),
    );
  } catch (_) {
    onMessage('导出失败，请重试');
  }
}
