import 'dart:convert';

import '../models/day_record.dart';
import '../models/settings.dart';
import 'calc.dart';

const String kAppBackupName = 'DayPulse';
const int kBackupSchemaVersion = 1;

/// Builds a visually neutral backup file name (`daypulse_backup_YYYYMMDD_HHmm.json`).
String buildJsonBackupFileName(DateTime now) {
  final y = now.year.toString().padLeft(4, '0');
  final m = now.month.toString().padLeft(2, '0');
  final d = now.day.toString().padLeft(2, '0');
  final hh = now.hour.toString().padLeft(2, '0');
  final mm = now.minute.toString().padLeft(2, '0');
  return 'daypulse_backup_$y$m${d}_$hh$mm.json';
}

/// Thrown when a JSON backup string fails structural or field validation.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);

  final String message;

  @override
  String toString() => 'BackupValidationException: $message';
}

/// Validated backup payload parsed from JSON.
class BackupPayload {
  BackupPayload({
    required this.app,
    required this.schemaVersion,
    required this.exportedAt,
    required this.settings,
    required Map<String, DayRecord> records,
  }) : records = Map<String, DayRecord>.unmodifiable(records);

  final String app;
  final int schemaVersion;
  final String exportedAt;
  final Settings settings;
  final Map<String, DayRecord> records;
}

/// Encodes settings and non-empty records into a formatted JSON backup string.
String encodeBackupJson({
  required Settings settings,
  required Map<String, DayRecord> records,
  required DateTime exportedAt,
}) {
  final nonEmptyKeys = records.entries
      .where((entry) => !entry.value.isEmptyRecord)
      .map((entry) => entry.key)
      .toList()
    ..sort();

  final payload = <String, dynamic>{
    'app': kAppBackupName,
    'schemaVersion': kBackupSchemaVersion,
    'exportedAt': formatLocalIso8601(exportedAt),
    'settings': settings.toJson(),
    'records': <String, dynamic>{
      for (final key in nonEmptyKeys) key: records[key]!.toJson(),
    },
  };

  return const JsonEncoder.withIndent('  ').convert(payload);
}

/// Strictly parses and validates a JSON backup string before restore.
BackupPayload parseAndValidateBackupJson(String rawJson) {
  final trimmed = rawJson.trim();
  if (trimmed.isEmpty) {
    throw const BackupValidationException('剪贴板内容为空');
  }

  final Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException {
    throw const BackupValidationException('JSON 格式不合法');
  }

  if (decoded is! Map) {
    throw const BackupValidationException('备份根节点必须是 JSON 对象');
  }

  final app = decoded['app'];
  if (app != kAppBackupName) {
    throw const BackupValidationException('备份应用标识不匹配');
  }

  final schemaVersion = decoded['schemaVersion'];
  if (schemaVersion is! int || schemaVersion != kBackupSchemaVersion) {
    throw BackupValidationException(
      '不支持的备份版本: $schemaVersion',
    );
  }

  final exportedAt = decoded['exportedAt'];
  if (exportedAt is! String || DateTime.tryParse(exportedAt) == null) {
    throw const BackupValidationException('备份导出时间字段无效');
  }

  final rawSettings = decoded['settings'];
  if (rawSettings is! Map) {
    throw const BackupValidationException('备份缺少有效的 settings 对象');
  }
  final Settings settings;
  try {
    settings = Settings.fromJson(Map<String, dynamic>.from(rawSettings));
  } on FormatException catch (e) {
    throw BackupValidationException('设置字段校验失败: ${e.message}');
  }

  final rawRecords = decoded['records'];
  if (rawRecords is! Map) {
    throw const BackupValidationException('备份缺少有效的 records 对象');
  }

  final entries = <MapEntry<String, DayRecord>>[];
  for (final entry in rawRecords.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is! String || !isValidDateKey(key)) {
      throw BackupValidationException('记录日期键无效: $key');
    }
    if (value is! Map) {
      throw BackupValidationException('日期 $key 的记录不是对象');
    }
    final DayRecord record;
    try {
      record = DayRecord.fromJson(Map<String, dynamic>.from(value));
    } on FormatException catch (e) {
      throw BackupValidationException('日期 $key 字段校验失败: ${e.message}');
    }
    if (record.date != key) {
      throw BackupValidationException(
        '日期键 $key 与记录内 date (${record.date}) 不一致',
      );
    }
    if (!record.isEmptyRecord) {
      entries.add(MapEntry(key, record));
    }
  }

  entries.sort((a, b) => a.key.compareTo(b.key));

  return BackupPayload(
    app: app as String,
    schemaVersion: schemaVersion,
    exportedAt: exportedAt,
    settings: settings,
    records: Map<String, DayRecord>.fromEntries(entries),
  );
}

final RegExp _lineBreakPattern = RegExp(r'\r\n|\r|\n');

String _escapeMarkdownCell(String value) {
  final singleLine = value
      .replaceAll(_lineBreakPattern, ' ')
      .replaceAll('|', r'\|')
      .trim();
  return singleLine.isEmpty ? '-' : singleLine;
}

String _formatMarkdownTimeNode(TimeNode node, String? hm) {
  if (hm == null) {
    return '-';
  }
  return showsPlusOne(node, hm) ? '$hm+1' : hm;
}

String _formatLunchMarkdownCell(DayRecord record, DayMetrics metrics) {
  if (!metrics.lunchEstimated &&
      record.lunchStart != null &&
      record.lunchEnd != null) {
    return '${record.lunchStart}-${record.lunchEnd}';
  }
  final deduction = metrics.lunchDeductionMinutes ?? 0;
  if (deduction > 0) {
    return '估${deduction}m';
  }
  return '-';
}

String _formatStudyMarkdownCell(int? studyMinutes) {
  if (studyMinutes == null) {
    return '--';
  }
  return formatDuration(studyMinutes);
}

String _formatSaturdayLeave(SaturdayEntry entry) {
  if (entry.leaveWork == null) {
    return '--';
  }
  return entry.leaveWorkPlusOne ? '${entry.leaveWork}+1' : entry.leaveWork!;
}

List<String> _buildSummaryLines(
  StatsSummary summary,
  Settings settings, {
  required bool includeMonthlyAverages,
}) {
  final satSuffix = summary.saturdayEntries.isEmpty
      ? ''
      : '；${summary.saturdayEntries.map((e) => '周六 ${formatShortMonthDay(e.date)} 离岗 ${_formatSaturdayLeave(e)}（加班 ${formatDuration(e.overtimeMinutes)}）').join('；')}';

  final lines = <String>[
    '- 出勤：${summary.attendanceDays} 天（工作日 ${summary.workdayCount} · 半天 ${summary.halfDayCount} · 休息 ${summary.restCount} · 请假 ${summary.leaveCount}）',
    '- 净工时合计 ${formatDuration(summary.totalNetWorkMinutes)} · 在岗合计 ${formatDuration(summary.totalOnSiteMinutes)} · 离家合计 ${formatDuration(summary.totalAwayFromHomeMinutes)}',
    '- 加班合计 ${formatDuration(summary.totalOvertimeMinutes)}（工作日晚间 ${summary.workdayOvertimeDays} 天 · 周六/休息日 ${summary.weekendOrRestOvertimeDays} 天）',
    '- 日均通勤 ${formatDuration(summary.avgCommuteMinutes)}（早 ${formatDuration(summary.avgMorningCommuteMinutes)} · 晚 ${formatDuration(summary.avgEveningCommuteMinutes)}）',
    '- ${settings.lateThreshold} 后离岗 ${summary.workdayLateLeaveDays} 天$satSuffix',
    '- 分类：核心 ${summary.coreDays} · 混合 ${summary.mixedDays} · 常规 ${summary.routineDays} · 未定 ${summary.untaggedDays}',
    '- 自学合计 ${formatDuration(summary.totalStudyMinutes)}（${summary.studyRecordedDays} 天有记录）',
  ];

  if (includeMonthlyAverages) {
    lines.add(
      '- 周均净工时 ${formatDuration(summary.weeklyAvgNetWorkMinutes)} · 周均加班 ${formatDuration(summary.weeklyAvgOvertimeMinutes)} · 晚均自学 ${formatDuration(summary.avgStudyMinutes)} · 核心占比 ${formatCoreRatio(summary.coreRatio)}',
    );
  }
  return lines;
}

String _buildKeywordsSection(List<String> uniqueKeywords) {
  if (uniqueKeywords.isEmpty) {
    return '- 无';
  }
  final escaped = uniqueKeywords.map((k) => k.replaceAll('|', r'\|')).join('、');
  return '- $escaped';
}

/// Builds a Markdown daily detail table (PRD §6.1 & §6.3).
String buildDailyMarkdownTable(
  List<DailyStatRow> rows, {
  bool includeYearInDate = false,
}) {
  final lines = <String>[
    '| 日期 | 星期 | 类型 | 出门 | 到岗 | 午休 | 离岗 | 到家 | 通勤 | 净工时 | 加班 | 分类 | 自学 | 备注 | 关键词 |',
    '|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|',
  ];
  if (rows.isEmpty) {
    return '${lines.join('\n')}\n\n- 本期暂无记录';
  }

  final spansMultipleYears =
      rows.map((r) => r.record.date.substring(0, 4)).toSet().length > 1;
  final showYear = includeYearInDate || spansMultipleYears;

  for (final row in rows) {
    final r = row.record;
    final m = row.metrics;
    final dateText = showYear ? r.date : formatShortMonthDay(r.date);
    final weekday = kWeekdayShortNames[parseDateKey(r.date).weekday - 1];
    final cells = <String>[
      dateText,
      weekday,
      r.effectiveDayType.label,
      _formatMarkdownTimeNode(TimeNode.leaveHome, r.leaveHome),
      _formatMarkdownTimeNode(TimeNode.arriveWork, r.arriveWork),
      _formatLunchMarkdownCell(r, m),
      _formatMarkdownTimeNode(TimeNode.leaveWork, r.leaveWork),
      _formatMarkdownTimeNode(TimeNode.arriveHome, r.arriveHome),
      formatDuration(m.commuteMinutes),
      formatDuration(m.netWorkMinutes),
      formatDuration(m.overtimeMinutes),
      r.taskTag.label,
      _formatStudyMarkdownCell(r.studyMinutes),
      _escapeMarkdownCell(r.note),
      _escapeMarkdownCell(r.keywords),
    ];
    lines.add('| ${cells.join(' | ')} |');
  }
  return lines.join('\n');
}

/// Builds Weekly Report Markdown for [weekPeriod] (PRD §6.1 & T16).
String buildWeeklyReportMarkdown({
  required Map<String, DayRecord> records,
  required Settings settings,
  required StatsPeriod weekPeriod,
  required String todayKey,
  String? lastBackupAt,
}) {
  if (weekPeriod.kind != StatsRangeKind.thisWeek ||
      weekPeriod.startDateKey == null ||
      weekPeriod.endDateKey == null) {
    throw ArgumentError('weekPeriod must be a StatsRangeKind.thisWeek period');
  }

  final summary = calculateStatsSummary(
    records: records,
    settings: settings,
    period: weekPeriod,
    todayKey: todayKey,
    lastBackupAt: lastBackupAt,
  );

  final titlePrefix =
      weekPeriod.weekNumber != null ? '第${weekPeriod.weekNumber}周 ' : '';
  final buf = StringBuffer()
    ..writeln('# $titlePrefix${weekPeriod.startDateKey} ~ ${weekPeriod.endDateKey}')
    ..writeln('## 汇总');
  for (final line in _buildSummaryLines(
    summary,
    settings,
    includeMonthlyAverages: false,
  )) {
    buf.writeln(line);
  }
  buf
    ..writeln('## 每日明细')
    ..writeln(buildDailyMarkdownTable(summary.dailyRows))
    ..writeln('## 关键词汇总')
    ..write(_buildKeywordsSection(summary.uniqueKeywords));

  return buf.toString();
}

/// Builds Monthly Summary Markdown for [monthPeriod] (PRD §6.2).
String buildMonthlySummaryMarkdown({
  required Map<String, DayRecord> records,
  required Settings settings,
  required StatsPeriod monthPeriod,
  required String todayKey,
  String? lastBackupAt,
}) {
  if (monthPeriod.kind != StatsRangeKind.thisMonth ||
      monthPeriod.year == null ||
      monthPeriod.month == null) {
    throw ArgumentError('monthPeriod must be a StatsRangeKind.thisMonth period');
  }

  final summary = calculateStatsSummary(
    records: records,
    settings: settings,
    period: monthPeriod,
    todayKey: todayKey,
    lastBackupAt: lastBackupAt,
  );

  final mm = monthPeriod.month!.toString().padLeft(2, '0');
  final buf = StringBuffer()
    ..writeln('# ${monthPeriod.year}-$mm 月度汇总')
    ..writeln('## 汇总');
  for (final line in _buildSummaryLines(
    summary,
    settings,
    includeMonthlyAverages: true,
  )) {
    buf.writeln(line);
  }

  buf
    ..writeln('## 按周汇总')
    ..writeln('| 第N周 | 出勤天数 | 净工时 | 加班 | 晚走天数 | 核心占比 | 自学 |')
    ..writeln('|---|---|---|---|---|---|---|');

  if (summary.weeklyRollups.isEmpty) {
    buf
      ..writeln()
      ..writeln('- 本期暂无记录');
  } else {
    for (final row in summary.weeklyRollups) {
      final weekLabel = row.weekNumber != null
          ? '第${row.weekNumber}周'
          : '${formatShortMonthDay(row.weekStartKey)}~${formatShortMonthDay(row.weekEndKey)}';
      buf.writeln(
        '| $weekLabel | ${row.attendanceDays} 天 | ${formatDuration(row.totalNetWorkMinutes)} | ${formatDuration(row.totalOvertimeMinutes)} | ${row.workdayLateLeaveDays} 天 | ${formatCoreRatio(row.coreRatio)} | ${formatDuration(row.totalStudyMinutes)} |',
      );
    }
  }

  buf.writeln('## 周六明细');
  if (summary.saturdayEntries.isEmpty) {
    buf.writeln('- 无');
  } else {
    for (final entry in summary.saturdayEntries) {
      final lateNote = entry.isLateLeave
          ? '（晚于 ${settings.halfDayLateThreshold}）'
          : '';
      buf.writeln(
        '- ${formatShortMonthDay(entry.date)} 离岗 ${_formatSaturdayLeave(entry)}（加班 ${formatDuration(entry.overtimeMinutes)}）$lateNote',
      );
    }
  }

  buf
    ..writeln('## 关键词汇总')
    ..write(_buildKeywordsSection(summary.uniqueKeywords));

  return buf.toString();
}

String _guardCsvFormulaInjection(String value) {
  if (value.isEmpty) {
    return value;
  }
  final first = value[0];
  if (first == '=' || first == '+' || first == '-' || first == '@') {
    return "'$value";
  }
  return value;
}

String _escapeCsvField(String value) {
  final needsQuotes = value.contains(',') ||
      value.contains('"') ||
      value.contains('\r') ||
      value.contains('\n');
  if (!needsQuotes) {
    return value;
  }
  return '"${value.replaceAll('"', '""')}"';
}

/// Builds UTF-8 BOM + RFC 4180 CSV with formula-injection protection (PRD §6.4, C1, T9).
String buildCsvExport(List<DailyStatRow> rows) {
  const header =
      '日期,星期,类型,出门,到岗,午休始,午休终,离岗,到家,通勤分钟,在岗分钟,午休扣除分钟,午休为估算,净工时分钟,加班分钟,离家分钟,分类,自学分钟,备注,关键词';
  final lines = <String>[header];

  for (final row in rows) {
    final r = row.record;
    final m = row.metrics;
    final weekday = kWeekdayFullNames[parseDateKey(r.date).weekday - 1];
    final lunchIsEstimated =
        (m.lunchDeductionMinutes != null && m.lunchEstimated) ? '是' : '否';

    final fields = <String>[
      r.date,
      weekday,
      r.effectiveDayType.label,
      r.leaveHome ?? '',
      r.arriveWork ?? '',
      r.lunchStart ?? '',
      r.lunchEnd ?? '',
      r.leaveWork ?? '',
      r.arriveHome ?? '',
      m.commuteMinutes?.toString() ?? '',
      m.onSiteMinutes?.toString() ?? '',
      m.lunchDeductionMinutes?.toString() ?? '',
      lunchIsEstimated,
      m.netWorkMinutes?.toString() ?? '',
      m.overtimeMinutes?.toString() ?? '',
      m.awayFromHomeMinutes?.toString() ?? '',
      r.taskTag.label,
      r.studyMinutes?.toString() ?? '',
      _escapeCsvField(_guardCsvFormulaInjection(r.note)),
      _escapeCsvField(_guardCsvFormulaInjection(r.keywords)),
    ];
    lines.add(fields.join(','));
  }

  return '\uFEFF${lines.join('\r\n')}';
}

String _compactDateKey(String dateKey) => dateKey.replaceAll('-', '');

/// Builds the visually neutral CSV temporary file name for [period] and [rows].
String buildCsvFileName({
  required StatsPeriod period,
  required List<DailyStatRow> rows,
}) {
  switch (period.kind) {
    case StatsRangeKind.thisWeek:
    case StatsRangeKind.last7Days:
      return 'daypulse_${_compactDateKey(period.startDateKey!)}-${_compactDateKey(period.endDateKey!)}.csv';
    case StatsRangeKind.thisMonth:
      final mm = period.month!.toString().padLeft(2, '0');
      return 'daypulse_${period.year}$mm.csv';
    case StatsRangeKind.all:
      if (rows.isEmpty) {
        return 'daypulse_all.csv';
      }
      final first = _compactDateKey(rows.first.record.date);
      final last = _compactDateKey(rows.last.record.date);
      if (first == last) {
        return 'daypulse_$first.csv';
      }
      return 'daypulse_$first-$last.csv';
  }
}
