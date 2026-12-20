import 'dart:math' as math;

import '../models/day_record.dart';
import '../models/settings.dart';

const int _minutesPerDay = 1440;
const int _afterMidnightCutoffMinutes = 300; // 05:00
const int _lunchRecommendWindowOffsetMinutes = 30;
const int _lunchEndAntiStuckMinutes = 180;

/// Converts `HH:mm` into minutes since `00:00`.
int toMin(String hm) {
  if (!isValidTimeString(hm)) {
    throw FormatException('Invalid HH:mm string: $hm');
  }
  final h = int.parse(hm.substring(0, 2));
  final m = int.parse(hm.substring(3, 5));
  return h * 60 + m;
}

/// Returns true if [hm] is before `05:00`, treated as after midnight when supported.
bool isAfterMidnightTime(String hm) => toMin(hm) < _afterMidnightCutoffMinutes;

/// Returns true when [node] should display a `+1` badge for [hm].
bool showsPlusOne(TimeNode node, String? hm) =>
    hm != null && node.supportsAfterMidnight && isAfterMidnightTime(hm);

/// Returns effective minutes since `00:00`, adding 1440 for after-midnight `leaveWork`/`arriveHome`.
int adjMin(TimeNode node, String hm) {
  final base = toMin(hm);
  if (node.supportsAfterMidnight && base < _afterMidnightCutoffMinutes) {
    return base + _minutesPerDay;
  }
  return base;
}

/// Overlap duration in minutes between `[a, b]` and `[c, d]`.
int overlap(int a, int b, int c, int d) =>
    math.max(0, math.min(b, d) - math.max(a, c));

/// Formats minutes into `--`, `50m`, or `8h04m`.
String formatDuration(int? minutes) {
  if (minutes == null) {
    return '--';
  }
  if (minutes < 60) {
    return '${minutes}m';
  }
  final hours = minutes ~/ 60;
  final mins = (minutes % 60).toString().padLeft(2, '0');
  return '${hours}h${mins}m';
}

/// Standalone overtime calculation (PRD §3.4 R2) isolated for easy single-point tuning.
int? calcOvertimeMinutes({
  required DayType dayType,
  required int? arriveWorkMin,
  required int? leaveWorkAdjMin,
  required int lunchStartMin,
  required int lunchEndMin,
  required int? netWorkMinutes,
  required Settings settings,
}) {
  if (arriveWorkMin == null ||
      leaveWorkAdjMin == null ||
      leaveWorkAdjMin <= arriveWorkMin) {
    return null;
  }
  if (dayType == DayType.rest || dayType == DayType.leave) {
    return netWorkMinutes;
  }
  final stdEnd = dayType == DayType.work
      ? toMin(settings.workEnd)
      : toMin(settings.halfDayEnd);
  final oStart = math.max(stdEnd, arriveWorkMin);
  final oEnd = leaveWorkAdjMin;
  if (oEnd <= oStart) {
    return 0;
  }
  final lunchOverlap = overlap(oStart, oEnd, lunchStartMin, lunchEndMin);
  return math.max(0, (oEnd - oStart) - lunchOverlap);
}

/// Computed metrics and warnings for a single day's [DayRecord].
class DayMetrics {
  DayMetrics({
    required this.morningCommuteMinutes,
    required this.eveningCommuteMinutes,
    required this.commuteMinutes,
    required this.onSiteMinutes,
    required this.lunchDeductionMinutes,
    required this.lunchEstimated,
    required this.showLunchEstimateBadge,
    required this.netWorkMinutes,
    required this.overtimeMinutes,
    required this.awayFromHomeMinutes,
    required Set<TimeNode> orderWarningNodes,
    required this.lunchIncomplete,
    required this.isWorkdayLateLeave,
    required this.isHalfDayLateLeave,
    required this.isSaturdayLateLeave,
  }) : orderWarningNodes = Set<TimeNode>.unmodifiable(orderWarningNodes);

  final int? morningCommuteMinutes;
  final int? eveningCommuteMinutes;
  final int? commuteMinutes;
  final int? onSiteMinutes;
  final int? lunchDeductionMinutes;
  final bool lunchEstimated;
  final bool showLunchEstimateBadge;
  final int? netWorkMinutes;
  final int? overtimeMinutes;
  final int? awayFromHomeMinutes;
  final Set<TimeNode> orderWarningNodes;
  final bool lunchIncomplete;
  final bool isWorkdayLateLeave;
  final bool isHalfDayLateLeave;
  final bool isSaturdayLateLeave;
}

/// Pure calculation of all daily durations, warnings, and threshold flags (PRD §3.4 & §3.5).
DayMetrics calculateDayMetrics(DayRecord record, Settings settings) {
  final effectiveDayType = record.effectiveDayType;

  final leaveHomeMin =
      record.leaveHome != null ? toMin(record.leaveHome!) : null;
  final arriveWorkMin =
      record.arriveWork != null ? toMin(record.arriveWork!) : null;
  final leaveWorkAdjMin = record.leaveWork != null
      ? adjMin(TimeNode.leaveWork, record.leaveWork!)
      : null;
  final arriveHomeAdjMin = record.arriveHome != null
      ? adjMin(TimeNode.arriveHome, record.arriveHome!)
      : null;

  final int? morningCommute = (leaveHomeMin != null &&
          arriveWorkMin != null &&
          arriveWorkMin >= leaveHomeMin)
      ? arriveWorkMin - leaveHomeMin
      : null;

  final int? eveningCommute = (leaveWorkAdjMin != null &&
          arriveHomeAdjMin != null &&
          arriveHomeAdjMin >= leaveWorkAdjMin)
      ? arriveHomeAdjMin - leaveWorkAdjMin
      : null;

  final int? commute;
  if (morningCommute != null || eveningCommute != null) {
    commute = (morningCommute ?? 0) + (eveningCommute ?? 0);
  } else {
    commute = null;
  }

  final int? onSite = (arriveWorkMin != null &&
          leaveWorkAdjMin != null &&
          leaveWorkAdjMin > arriveWorkMin)
      ? leaveWorkAdjMin - arriveWorkMin
      : null;

  final bool hasFullActualLunch = record.lunchStart != null &&
      record.lunchEnd != null &&
      toMin(record.lunchStart!) < toMin(record.lunchEnd!);

  final int lunchStartMin = hasFullActualLunch
      ? toMin(record.lunchStart!)
      : toMin(settings.lunchStart);
  final int lunchEndMin = hasFullActualLunch
      ? toMin(record.lunchEnd!)
      : toMin(settings.lunchEnd);
  final bool lunchEstimated = !hasFullActualLunch;

  final int? lunchDeduction = onSite == null
      ? null
      : overlap(arriveWorkMin!, leaveWorkAdjMin!, lunchStartMin, lunchEndMin);

  final bool showLunchEstimateBadge =
      lunchEstimated && (lunchDeduction ?? 0) > 0;

  final int? netWork;
  if (onSite != null && lunchDeduction != null) {
    final diff = onSite - lunchDeduction;
    netWork = diff > 0 ? diff : null;
  } else {
    netWork = null;
  }

  final int? overtime = calcOvertimeMinutes(
    dayType: effectiveDayType,
    arriveWorkMin: arriveWorkMin,
    leaveWorkAdjMin: leaveWorkAdjMin,
    lunchStartMin: lunchStartMin,
    lunchEndMin: lunchEndMin,
    netWorkMinutes: netWork,
    settings: settings,
  );

  final int? awayFromHome = (leaveHomeMin != null &&
          arriveHomeAdjMin != null &&
          arriveHomeAdjMin > leaveHomeMin)
      ? arriveHomeAdjMin - leaveHomeMin
      : null;

  final orderWarnings = <TimeNode>{};
  int? maxPrevMin;
  for (final node in TimeNode.values) {
    final hm = record.timeOf(node);
    if (hm == null) {
      continue;
    }
    final currentMin = adjMin(node, hm);
    if (maxPrevMin != null && currentMin < maxPrevMin) {
      orderWarnings.add(node);
    } else {
      maxPrevMin = currentMin;
    }
  }

  final bool lunchIncomplete =
      (record.lunchStart != null) != (record.lunchEnd != null);

  final bool isWorkdayLateLeave = effectiveDayType == DayType.work &&
      leaveWorkAdjMin != null &&
      leaveWorkAdjMin > toMin(settings.lateThreshold);

  final bool isHalfDayLateLeave = effectiveDayType == DayType.half &&
      leaveWorkAdjMin != null &&
      leaveWorkAdjMin > toMin(settings.halfDayLateThreshold);

  final bool isSaturdayLateLeave =
      parseDateKey(record.date).weekday == DateTime.saturday &&
          leaveWorkAdjMin != null &&
          leaveWorkAdjMin > toMin(settings.halfDayLateThreshold);

  return DayMetrics(
    morningCommuteMinutes: morningCommute,
    eveningCommuteMinutes: eveningCommute,
    commuteMinutes: commute,
    onSiteMinutes: onSite,
    lunchDeductionMinutes: lunchDeduction,
    lunchEstimated: lunchEstimated,
    showLunchEstimateBadge: showLunchEstimateBadge,
    netWorkMinutes: netWork,
    overtimeMinutes: overtime,
    awayFromHomeMinutes: awayFromHome,
    orderWarningNodes: orderWarnings,
    lunchIncomplete: lunchIncomplete,
    isWorkdayLateLeave: isWorkdayLateLeave,
    isHalfDayLateLeave: isHalfDayLateLeave,
    isSaturdayLateLeave: isSaturdayLateLeave,
  );
}

/// Primary action mode for the bottom thumb-zone button.
enum MainButtonKind {
  hidden,
  punchNode,
  studyTimer,
}

/// Recommendation produced by [recommendMainAction].
class MainButtonRecommendation {
  const MainButtonRecommendation._(this.kind, [this.node]);

  const MainButtonRecommendation.hidden() : this._(MainButtonKind.hidden);
  const MainButtonRecommendation.studyTimer()
      : this._(MainButtonKind.studyTimer);
  const MainButtonRecommendation.punchNode(TimeNode node)
      : this._(MainButtonKind.punchNode, node);

  final MainButtonKind kind;
  final TimeNode? node;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is MainButtonRecommendation &&
            runtimeType == other.runtimeType &&
            kind == other.kind &&
            node == other.node;
  }

  @override
  int get hashCode => Object.hash(kind, node);

  @override
  String toString() => 'MainButtonRecommendation($kind, $node)';
}

/// Anti-stuck recommendation logic for the bottom primary button (PRD §4.2 F-H05 & §7).
MainButtonRecommendation recommendMainAction({
  required DayRecord record,
  required Settings settings,
  required DateTime now,
  required bool isToday,
}) {
  if (!isToday) {
    return const MainButtonRecommendation.hidden();
  }

  final effectiveDayType = record.effectiveDayType;
  if (effectiveDayType == DayType.rest || effectiveDayType == DayType.leave) {
    return const MainButtonRecommendation.studyTimer();
  }

  if (record.arriveHome != null) {
    return const MainButtonRecommendation.studyTimer();
  }

  var lastFilledIndex = -1;
  for (var i = 0; i < TimeNode.values.length; i++) {
    if (record.timeOf(TimeNode.values[i]) != null) {
      lastFilledIndex = i;
    }
  }

  final candidate = TimeNode.values[lastFilledIndex + 1];
  final nowMin = now.hour * 60 + now.minute;

  if (candidate == TimeNode.lunchStart) {
    if (effectiveDayType == DayType.half) {
      return const MainButtonRecommendation.punchNode(TimeNode.leaveWork);
    }
    final winStart =
        toMin(settings.lunchStart) - _lunchRecommendWindowOffsetMinutes;
    final winEnd =
        toMin(settings.lunchEnd) + _lunchRecommendWindowOffsetMinutes;
    if (nowMin >= winStart && nowMin <= winEnd) {
      return const MainButtonRecommendation.punchNode(TimeNode.lunchStart);
    }
    return const MainButtonRecommendation.punchNode(TimeNode.leaveWork);
  }

  if (candidate == TimeNode.lunchEnd) {
    if (effectiveDayType == DayType.half) {
      return const MainButtonRecommendation.punchNode(TimeNode.leaveWork);
    }
    final lunchStartMin = toMin(record.lunchStart!);
    if (nowMin < lunchStartMin + _lunchEndAntiStuckMinutes) {
      return const MainButtonRecommendation.punchNode(TimeNode.lunchEnd);
    }
    return const MainButtonRecommendation.punchNode(TimeNode.leaveWork);
  }

  return MainButtonRecommendation.punchNode(candidate);
}

DateTime _toUtcDate(String dateKey) {
  final dt = parseDateKey(dateKey);
  return DateTime.utc(dt.year, dt.month, dt.day);
}

/// Checks whether [dateKey] is an incomplete workday/half-day within the past 7 days (PRD §3.5 Q20).
bool isDayIncomplete({
  required String dateKey,
  required DayRecord? record,
  required String todayKey,
  required Settings settings,
}) {
  final targetUtc = _toUtcDate(dateKey);
  final todayUtc = _toUtcDate(todayKey);
  final startUtc = _toUtcDate(settings.startDate);

  final diffDays = todayUtc.difference(targetUtc).inDays;
  if (diffDays < 1 || diffDays > 7) {
    return false;
  }
  if (targetUtc.isBefore(startUtc)) {
    return false;
  }

  final targetRecord = record ?? DayRecord.empty(dateKey);
  final effectiveDayType = targetRecord.effectiveDayType;
  if (effectiveDayType != DayType.work && effectiveDayType != DayType.half) {
    return false;
  }

  return targetRecord.leaveHome == null ||
      targetRecord.arriveWork == null ||
      targetRecord.leaveWork == null ||
      targetRecord.arriveHome == null;
}

/// Finds incomplete date keys from yesterday back to 7 days ago (most recent first).
List<String> findIncompleteDateKeys({
  required Map<String, DayRecord> records,
  required String todayKey,
  required Settings settings,
}) {
  final today = parseDateKey(todayKey);
  final result = <String>[];
  for (var offset = 1; offset <= 7; offset++) {
    final candidate = DateTime(today.year, today.month, today.day - offset);
    final dateKey = formatDateKey(candidate);
    if (isDayIncomplete(
      dateKey: dateKey,
      record: records[dateKey],
      todayKey: todayKey,
      settings: settings,
    )) {
      result.add(dateKey);
    }
  }
  return result;
}

/// Short single-character Chinese weekday labels (Monday = index 0).
const List<String> kWeekdayShortNames = <String>[
  '一',
  '二',
  '三',
  '四',
  '五',
  '六',
  '日',
];

/// Full Chinese weekday labels (Monday = index 0).
const List<String> kWeekdayFullNames = <String>[
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

/// Returns local midnight of the Monday in the natural week containing [date].
DateTime weekStartMonday(DateTime date) {
  final local = DateTime(date.year, date.month, date.day);
  return DateTime(
    local.year,
    local.month,
    local.day - (local.weekday - DateTime.monday),
  );
}

/// Returns local midnight of the Sunday in the natural week containing [date].
DateTime weekEndSunday(DateTime date) {
  final mon = weekStartMonday(date);
  return DateTime(mon.year, mon.month, mon.day + 6);
}

/// Returns the 1-based natural week number relative to [startDateKey], or `null` if earlier than Week 1.
int? weekNumberForDate(String dateKey, String startDateKey) {
  final targetMon = weekStartMonday(parseDateKey(dateKey));
  final startMon = weekStartMonday(parseDateKey(startDateKey));
  final targetUtc = DateTime.utc(targetMon.year, targetMon.month, targetMon.day);
  final startUtc = DateTime.utc(startMon.year, startMon.month, startMon.day);
  final diffWeeks = targetUtc.difference(startUtc).inDays ~/ 7;
  final weekNum = diffWeeks + 1;
  return weekNum >= 1 ? weekNum : null;
}

/// Formats `YYYY-MM-DD` as `MM-DD`.
String formatShortMonthDay(String dateKey) {
  final dt = parseDateKey(dateKey);
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$m-$d';
}

/// Formats a core-ratio fraction as `65%`, or `--` when [ratio] is `null`.
String formatCoreRatio(double? ratio) {
  if (ratio == null) {
    return '--';
  }
  return '${(ratio * 100).round()}%';
}

final RegExp _keywordSplitPattern = RegExp(r'[,，、;；\s\u3000]+');

/// Splits raw keyword fields on common delimiters and deduplicates while preserving first-seen order.
List<String> extractUniqueKeywords(Iterable<String> rawKeywordFields) {
  final seen = <String>{};
  for (final raw in rawKeywordFields) {
    for (final token in raw.split(_keywordSplitPattern)) {
      final trimmed = token.trim();
      if (trimmed.isNotEmpty) {
        seen.add(trimmed);
      }
    }
  }
  return List<String>.unmodifiable(seen);
}

/// Statistics scope options in PRD §4.3 F-S01.
enum StatsRangeKind {
  thisWeek('本周'),
  last7Days('近7天'),
  thisMonth('本月'),
  all('全部');

  const StatsRangeKind(this.label);

  final String label;
}

/// Immutable statistics period descriptor supporting week/month paging without entering the future.
class StatsPeriod {
  const StatsPeriod._({
    required this.kind,
    this.startDateKey,
    this.endDateKey,
    this.weekNumber,
    this.year,
    this.month,
    required this.canGoPrevious,
    required this.canGoNext,
  });

  factory StatsPeriod.initial({
    required StatsRangeKind kind,
    required String todayKey,
    required Settings settings,
  }) {
    final today = parseDateKey(todayKey);
    switch (kind) {
      case StatsRangeKind.thisWeek:
        final mon = weekStartMonday(today);
        final sun = weekEndSunday(today);
        final startKey = formatDateKey(mon);
        final endKey = formatDateKey(sun);
        return StatsPeriod._(
          kind: StatsRangeKind.thisWeek,
          startDateKey: startKey,
          endDateKey: endKey,
          weekNumber: weekNumberForDate(startKey, settings.startDate),
          canGoPrevious: true,
          canGoNext: false,
        );
      case StatsRangeKind.last7Days:
        final start = DateTime(today.year, today.month, today.day - 6);
        return StatsPeriod._(
          kind: StatsRangeKind.last7Days,
          startDateKey: formatDateKey(start),
          endDateKey: todayKey,
          canGoPrevious: false,
          canGoNext: false,
        );
      case StatsRangeKind.thisMonth:
        final first = DateTime(today.year, today.month, 1);
        final last = DateTime(today.year, today.month + 1, 0);
        return StatsPeriod._(
          kind: StatsRangeKind.thisMonth,
          startDateKey: formatDateKey(first),
          endDateKey: formatDateKey(last),
          year: today.year,
          month: today.month,
          canGoPrevious: true,
          canGoNext: false,
        );
      case StatsRangeKind.all:
        return const StatsPeriod._(
          kind: StatsRangeKind.all,
          canGoPrevious: false,
          canGoNext: false,
        );
    }
  }

  final StatsRangeKind kind;
  final String? startDateKey;
  final String? endDateKey;
  final int? weekNumber;
  final int? year;
  final int? month;
  final bool canGoPrevious;
  final bool canGoNext;

  bool containsDateKey(String dateKey) {
    if (kind == StatsRangeKind.all) {
      return true;
    }
    return dateKey.compareTo(startDateKey!) >= 0 &&
        dateKey.compareTo(endDateKey!) <= 0;
  }

  String get displayLabel {
    switch (kind) {
      case StatsRangeKind.thisWeek:
        final range =
            '${formatShortMonthDay(startDateKey!)}~${formatShortMonthDay(endDateKey!)}';
        return weekNumber != null ? '第$weekNumber周 ($range)' : range;
      case StatsRangeKind.last7Days:
        return '近7天 (${formatShortMonthDay(startDateKey!)}~${formatShortMonthDay(endDateKey!)})';
      case StatsRangeKind.thisMonth:
        return '$year-${month!.toString().padLeft(2, '0')}';
      case StatsRangeKind.all:
        return '全部';
    }
  }

  StatsPeriod previous({
    required String todayKey,
    required Settings settings,
  }) {
    if (!canGoPrevious) {
      return this;
    }
    switch (kind) {
      case StatsRangeKind.thisWeek:
        final currentMon = parseDateKey(startDateKey!);
        final prevMon = DateTime(
          currentMon.year,
          currentMon.month,
          currentMon.day - 7,
        );
        return _buildWeek(prevMon, todayKey: todayKey, settings: settings);
      case StatsRangeKind.thisMonth:
        final prevMonthIndex = (year! * 12 + month!) - 1;
        final prevYear = (prevMonthIndex - 1) ~/ 12;
        final prevMonth = ((prevMonthIndex - 1) % 12) + 1;
        return _buildMonth(prevYear, prevMonth, todayKey: todayKey);
      case StatsRangeKind.last7Days:
      case StatsRangeKind.all:
        return this;
    }
  }

  StatsPeriod next({
    required String todayKey,
    required Settings settings,
  }) {
    if (!canGoNext) {
      return this;
    }
    switch (kind) {
      case StatsRangeKind.thisWeek:
        final currentMon = parseDateKey(startDateKey!);
        final candidateMon = DateTime(
          currentMon.year,
          currentMon.month,
          currentMon.day + 7,
        );
        final todayMon = weekStartMonday(parseDateKey(todayKey));
        final clampedMon = candidateMon.isAfter(todayMon) ? todayMon : candidateMon;
        return _buildWeek(clampedMon, todayKey: todayKey, settings: settings);
      case StatsRangeKind.thisMonth:
        final today = parseDateKey(todayKey);
        final todayMonthIndex = today.year * 12 + today.month;
        final nextMonthIndex = math.min((year! * 12 + month!) + 1, todayMonthIndex);
        final nextYear = (nextMonthIndex - 1) ~/ 12;
        final nextMonth = ((nextMonthIndex - 1) % 12) + 1;
        return _buildMonth(nextYear, nextMonth, todayKey: todayKey);
      case StatsRangeKind.last7Days:
      case StatsRangeKind.all:
        return this;
    }
  }

  /// Recomputes relative week numbering after [settings.startDate] changes.
  StatsPeriod withUpdatedSettings(Settings settings) {
    if (kind != StatsRangeKind.thisWeek || startDateKey == null) {
      return this;
    }
    return StatsPeriod._(
      kind: kind,
      startDateKey: startDateKey,
      endDateKey: endDateKey,
      weekNumber: weekNumberForDate(startDateKey!, settings.startDate),
      year: year,
      month: month,
      canGoPrevious: canGoPrevious,
      canGoNext: canGoNext,
    );
  }

  static StatsPeriod _buildWeek(
    DateTime monday, {
    required String todayKey,
    required Settings settings,
  }) {
    final startKey = formatDateKey(monday);
    final endKey = formatDateKey(DateTime(monday.year, monday.month, monday.day + 6));
    final todayMonKey = formatDateKey(weekStartMonday(parseDateKey(todayKey)));
    return StatsPeriod._(
      kind: StatsRangeKind.thisWeek,
      startDateKey: startKey,
      endDateKey: endKey,
      weekNumber: weekNumberForDate(startKey, settings.startDate),
      canGoPrevious: true,
      canGoNext: startKey.compareTo(todayMonKey) < 0,
    );
  }

  static StatsPeriod _buildMonth(
    int targetYear,
    int targetMonth, {
    required String todayKey,
  }) {
    final first = DateTime(targetYear, targetMonth, 1);
    final last = DateTime(targetYear, targetMonth + 1, 0);
    final today = parseDateKey(todayKey);
    final targetIndex = targetYear * 12 + targetMonth;
    final todayIndex = today.year * 12 + today.month;
    return StatsPeriod._(
      kind: StatsRangeKind.thisMonth,
      startDateKey: formatDateKey(first),
      endDateKey: formatDateKey(last),
      year: targetYear,
      month: targetMonth,
      canGoPrevious: true,
      canGoNext: targetIndex < todayIndex,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is StatsPeriod &&
            runtimeType == other.runtimeType &&
            kind == other.kind &&
            startDateKey == other.startDateKey &&
            endDateKey == other.endDateKey &&
            weekNumber == other.weekNumber &&
            year == other.year &&
            month == other.month &&
            canGoPrevious == other.canGoPrevious &&
            canGoNext == other.canGoNext;
  }

  @override
  int get hashCode => Object.hash(
        kind,
        startDateKey,
        endDateKey,
        weekNumber,
        year,
        month,
        canGoPrevious,
        canGoNext,
      );
}

/// Visual severity for factual alert bullets on the Statistics page.
enum StatsAlertSeverity {
  warning,
  danger,
}

/// Single factual alert item (PRD §4.3 F-S03 & §8).
class StatsAlert {
  const StatsAlert({
    required this.severity,
    required this.message,
  });

  final StatsAlertSeverity severity;
  final String message;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is StatsAlert &&
            runtimeType == other.runtimeType &&
            severity == other.severity &&
            message == other.message;
  }

  @override
  int get hashCode => Object.hash(severity, message);
}

/// Saturday overtime/leave-time entry listed in details and reports (PRD §3.5).
class SaturdayEntry {
  const SaturdayEntry({
    required this.date,
    required this.leaveWork,
    required this.leaveWorkPlusOne,
    required this.overtimeMinutes,
    required this.isLateLeave,
  });

  final String date;
  final String? leaveWork;
  final bool leaveWorkPlusOne;
  final int? overtimeMinutes;
  final bool isLateLeave;
}

/// Pair of a persisted record and its calculated daily metrics for a single date.
class DailyStatRow {
  const DailyStatRow({
    required this.record,
    required this.metrics,
  });

  final DayRecord record;
  final DayMetrics metrics;
}

/// Per-week aggregation row used in monthly summary exports (PRD §6.2).
class WeeklyRollupRow {
  const WeeklyRollupRow({
    required this.weekStartKey,
    required this.weekEndKey,
    required this.weekNumber,
    required this.attendanceDays,
    required this.totalNetWorkMinutes,
    required this.totalOvertimeMinutes,
    required this.workdayLateLeaveDays,
    required this.coreRatio,
    required this.totalStudyMinutes,
  });

  final String weekStartKey;
  final String weekEndKey;
  final int? weekNumber;
  final int attendanceDays;
  final int? totalNetWorkMinutes;
  final int? totalOvertimeMinutes;
  final int workdayLateLeaveDays;
  final double? coreRatio;
  final int? totalStudyMinutes;
}

/// Complete statistical summary for a selected [StatsPeriod] (PRD §4.3 & §6).
class StatsSummary {
  StatsSummary({
    required this.period,
    required this.recordedDaysCount,
    required this.attendanceDays,
    required this.workdayCount,
    required this.halfDayCount,
    required this.restCount,
    required this.leaveCount,
    required this.routineDays,
    required this.coreDays,
    required this.mixedDays,
    required this.untaggedDays,
    required this.workdayOvertimeDays,
    required this.weekendOrRestOvertimeDays,
    required this.workdayLateLeaveDays,
    required this.studyRecordedDays,
    required this.activeNetWorkWeekCount,
    required this.totalNetWorkMinutes,
    required this.totalOnSiteMinutes,
    required this.totalAwayFromHomeMinutes,
    required this.totalOvertimeMinutes,
    required this.totalStudyMinutes,
    required this.weeklyAvgNetWorkMinutes,
    required this.weeklyAvgOvertimeMinutes,
    required this.avgCommuteMinutes,
    required this.avgMorningCommuteMinutes,
    required this.avgEveningCommuteMinutes,
    required this.avgOnSiteMinutes,
    required this.avgAwayFromHomeMinutes,
    required this.avgStudyMinutes,
    required this.coreRatio,
    required this.daysSinceLastBackup,
    required List<StatsAlert> alerts,
    required List<DailyStatRow> dailyRows,
    required List<SaturdayEntry> saturdayEntries,
    required List<WeeklyRollupRow> weeklyRollups,
    required List<String> uniqueKeywords,
  })  : alerts = List<StatsAlert>.unmodifiable(alerts),
        dailyRows = List<DailyStatRow>.unmodifiable(dailyRows),
        saturdayEntries = List<SaturdayEntry>.unmodifiable(saturdayEntries),
        weeklyRollups = List<WeeklyRollupRow>.unmodifiable(weeklyRollups),
        uniqueKeywords = List<String>.unmodifiable(uniqueKeywords);

  final StatsPeriod period;
  final int recordedDaysCount;
  final int attendanceDays;
  final int workdayCount;
  final int halfDayCount;
  final int restCount;
  final int leaveCount;
  final int routineDays;
  final int coreDays;
  final int mixedDays;
  final int untaggedDays;
  final int workdayOvertimeDays;
  final int weekendOrRestOvertimeDays;
  final int workdayLateLeaveDays;
  final int studyRecordedDays;
  final int activeNetWorkWeekCount;

  final int? totalNetWorkMinutes;
  final int? totalOnSiteMinutes;
  final int? totalAwayFromHomeMinutes;
  final int? totalOvertimeMinutes;
  final int? totalStudyMinutes;

  final int? weeklyAvgNetWorkMinutes;
  final int? weeklyAvgOvertimeMinutes;
  final int? avgCommuteMinutes;
  final int? avgMorningCommuteMinutes;
  final int? avgEveningCommuteMinutes;
  final int? avgOnSiteMinutes;
  final int? avgAwayFromHomeMinutes;
  final int? avgStudyMinutes;
  final double? coreRatio;

  final int? daysSinceLastBackup;
  final List<StatsAlert> alerts;
  final List<DailyStatRow> dailyRows;
  final List<SaturdayEntry> saturdayEntries;
  final List<WeeklyRollupRow> weeklyRollups;
  final List<String> uniqueKeywords;
}

class _MutableWeekBucket {
  _MutableWeekBucket({
    required this.weekStartKey,
    required this.weekEndKey,
    required this.weekNumber,
  });

  final String weekStartKey;
  final String weekEndKey;
  final int? weekNumber;
  int attendanceDays = 0;
  int recordedDaysCount = 0;
  int netWorkSum = 0;
  int netWorkCount = 0;
  int overtimeSum = 0;
  int overtimeCount = 0;
  int workdayLateLeaveDays = 0;
  int coreDays = 0;
  int taggedDenominatorDays = 0;
  int studySum = 0;
  int studyRecordedDays = 0;
}

/// Pure aggregation for Statistics UI and Weekly/Monthly/MD/CSV exports (PRD §3.5, §4.3, §6).
StatsSummary calculateStatsSummary({
  required Map<String, DayRecord> records,
  required Settings settings,
  required StatsPeriod period,
  required String todayKey,
  String? lastBackupAt,
}) {
  final inRangeKeys = records.entries
      .where((e) {
        final r = e.value;
        return period.containsDateKey(e.key) &&
            (r.hasRecordedActivity || r.dayType == DayType.leave);
      })
      .map((e) => e.key)
      .toList()
    ..sort();

  var recordedDaysCount = 0;
  var attendanceDays = 0;
  var workdayCount = 0;
  var halfDayCount = 0;
  var restCount = 0;
  var leaveCount = 0;
  var routineDays = 0;
  var coreDays = 0;
  var mixedDays = 0;
  var untaggedDays = 0;
  var workdayOvertimeDays = 0;
  var weekendOrRestOvertimeDays = 0;
  var workdayLateLeaveDays = 0;
  var studyRecordedDays = 0;

  var netWorkSum = 0;
  var netWorkCount = 0;
  var onSiteSum = 0;
  var onSiteCount = 0;
  var awaySum = 0;
  var awayCount = 0;
  var overtimeSum = 0;
  var overtimeCount = 0;
  var studySum = 0;
  var commuteSum = 0;
  var commuteCount = 0;
  var morningCommuteSum = 0;
  var morningCommuteCount = 0;
  var eveningCommuteSum = 0;
  var eveningCommuteCount = 0;

  final activeNetWorkWeeks = <String>{};
  final dailyRows = <DailyStatRow>[];
  final saturdayEntries = <SaturdayEntry>[];
  final weekBuckets = <String, _MutableWeekBucket>{};

  for (final dateKey in inRangeKeys) {
    final record = records[dateKey]!;
    final metrics = calculateDayMetrics(record, settings);
    dailyRows.add(DailyStatRow(record: record, metrics: metrics));

    final dt = parseDateKey(dateKey);
    final weekMon = weekStartMonday(dt);
    final weekMonKey = formatDateKey(weekMon);
    final bucket = weekBuckets.putIfAbsent(
      weekMonKey,
      () => _MutableWeekBucket(
        weekStartKey: weekMonKey,
        weekEndKey: formatDateKey(weekEndSunday(dt)),
        weekNumber: weekNumberForDate(weekMonKey, settings.startDate),
      ),
    );

    final effectiveType = record.effectiveDayType;
    final hasAttendance = record.arriveWork != null || record.leaveWork != null;
    if (hasAttendance) {
      attendanceDays++;
      bucket.attendanceDays++;
    }

    if (record.hasRecordedActivity) {
      recordedDaysCount++;
      bucket.recordedDaysCount++;
      switch (effectiveType) {
        case DayType.work:
          workdayCount++;
        case DayType.half:
          halfDayCount++;
        case DayType.rest:
          restCount++;
        case DayType.leave:
          leaveCount++;
      }
      switch (record.taskTag) {
        case TaskTag.routine:
          routineDays++;
          bucket.taggedDenominatorDays++;
        case TaskTag.core:
          coreDays++;
          bucket.coreDays++;
          bucket.taggedDenominatorDays++;
        case TaskTag.mixed:
          mixedDays++;
          bucket.taggedDenominatorDays++;
        case TaskTag.none:
          untaggedDays++;
      }
    } else if (effectiveType == DayType.leave) {
      leaveCount++;
    }

    if (metrics.commuteMinutes != null) {
      commuteSum += metrics.commuteMinutes!;
      commuteCount++;
    }
    if (metrics.morningCommuteMinutes != null) {
      morningCommuteSum += metrics.morningCommuteMinutes!;
      morningCommuteCount++;
    }
    if (metrics.eveningCommuteMinutes != null) {
      eveningCommuteSum += metrics.eveningCommuteMinutes!;
      eveningCommuteCount++;
    }
    if (metrics.onSiteMinutes != null) {
      onSiteSum += metrics.onSiteMinutes!;
      onSiteCount++;
    }
    if (metrics.awayFromHomeMinutes != null) {
      awaySum += metrics.awayFromHomeMinutes!;
      awayCount++;
    }
    if (metrics.netWorkMinutes != null) {
      netWorkSum += metrics.netWorkMinutes!;
      netWorkCount++;
      activeNetWorkWeeks.add(weekMonKey);
      bucket.netWorkSum += metrics.netWorkMinutes!;
      bucket.netWorkCount++;
    }
    if (metrics.overtimeMinutes != null) {
      final ot = metrics.overtimeMinutes!;
      overtimeSum += ot;
      overtimeCount++;
      bucket.overtimeSum += ot;
      bucket.overtimeCount++;
      if (ot > 0) {
        if (effectiveType == DayType.work) {
          workdayOvertimeDays++;
        } else {
          weekendOrRestOvertimeDays++;
        }
      }
    }
    if (record.studyMinutes != null) {
      studySum += record.studyMinutes!;
      studyRecordedDays++;
      bucket.studySum += record.studyMinutes!;
      bucket.studyRecordedDays++;
    }
    if (metrics.isWorkdayLateLeave) {
      workdayLateLeaveDays++;
      bucket.workdayLateLeaveDays++;
    }
    if (dt.weekday == DateTime.saturday &&
        (record.arriveWork != null || record.leaveWork != null)) {
      saturdayEntries.add(
        SaturdayEntry(
          date: dateKey,
          leaveWork: record.leaveWork,
          leaveWorkPlusOne: showsPlusOne(TimeNode.leaveWork, record.leaveWork),
          overtimeMinutes: metrics.overtimeMinutes,
          isLateLeave: metrics.isSaturdayLateLeave,
        ),
      );
    }
  }

  final activeWeekCount = activeNetWorkWeeks.length;
  final int? totalNetWorkMinutes = netWorkCount > 0 ? netWorkSum : null;
  final int? totalOnSiteMinutes = onSiteCount > 0 ? onSiteSum : null;
  final int? totalAwayFromHomeMinutes = awayCount > 0 ? awaySum : null;
  final int? totalOvertimeMinutes = overtimeCount > 0 ? overtimeSum : null;
  final int? totalStudyMinutes = recordedDaysCount > 0 ? studySum : null;

  final int? weeklyAvgNetWorkMinutes =
      activeWeekCount > 0 ? (netWorkSum / activeWeekCount).round() : null;
  final int? weeklyAvgOvertimeMinutes =
      activeWeekCount > 0 ? (overtimeSum / activeWeekCount).round() : null;
  final int? avgCommuteMinutes =
      commuteCount > 0 ? (commuteSum / commuteCount).round() : null;
  final int? avgMorningCommuteMinutes = morningCommuteCount > 0
      ? (morningCommuteSum / morningCommuteCount).round()
      : null;
  final int? avgEveningCommuteMinutes = eveningCommuteCount > 0
      ? (eveningCommuteSum / eveningCommuteCount).round()
      : null;
  final int? avgOnSiteMinutes =
      onSiteCount > 0 ? (onSiteSum / onSiteCount).round() : null;
  final int? avgAwayFromHomeMinutes =
      awayCount > 0 ? (awaySum / awayCount).round() : null;
  final int? avgStudyMinutes =
      recordedDaysCount > 0 ? (studySum / recordedDaysCount).round() : null;

  final taggedDenominator = routineDays + coreDays + mixedDays;
  final double? coreRatio =
      taggedDenominator > 0 ? coreDays / taggedDenominator : null;

  final todayUtc = _toUtcDate(todayKey);
  int? daysSinceLastBackup;
  if (lastBackupAt != null) {
    final parsed = DateTime.tryParse(lastBackupAt)?.toLocal();
    if (parsed != null) {
      final backupUtc = DateTime.utc(parsed.year, parsed.month, parsed.day);
      daysSinceLastBackup = math.max(0, todayUtc.difference(backupUtc).inDays);
    }
  }

  final alerts = <StatsAlert>[];
  if (workdayLateLeaveDays > 0) {
    alerts.add(
      StatsAlert(
        severity: workdayLateLeaveDays >= settings.lateAlertDays
            ? StatsAlertSeverity.danger
            : StatsAlertSeverity.warning,
        message: '${settings.lateThreshold} 后离岗 $workdayLateLeaveDays 天',
      ),
    );
  }
  if (daysSinceLastBackup != null && daysSinceLastBackup >= 7) {
    alerts.add(
      StatsAlert(
        severity: StatsAlertSeverity.warning,
        message: '距上次备份 $daysSinceLastBackup 天',
      ),
    );
  } else if (lastBackupAt == null) {
    final allRecordedKeys = records.entries
        .where((e) => e.value.hasRecordedActivity)
        .map((e) => e.key)
        .toList()
      ..sort();
    if (allRecordedKeys.isNotEmpty) {
      final spanDays = todayUtc.difference(_toUtcDate(allRecordedKeys.first)).inDays;
      if (allRecordedKeys.length >= 7 || spanDays >= 7) {
        alerts.add(
          const StatsAlert(
            severity: StatsAlertSeverity.warning,
            message: '尚未备份',
          ),
        );
      }
    }
  }

  final sortedWeekKeys = weekBuckets.keys.toList()..sort();
  final weeklyRollups = <WeeklyRollupRow>[
    for (final weekKey in sortedWeekKeys)
      () {
        final b = weekBuckets[weekKey]!;
        return WeeklyRollupRow(
          weekStartKey: b.weekStartKey,
          weekEndKey: b.weekEndKey,
          weekNumber: b.weekNumber,
          attendanceDays: b.attendanceDays,
          totalNetWorkMinutes: b.netWorkCount > 0 ? b.netWorkSum : null,
          totalOvertimeMinutes: b.overtimeCount > 0 ? b.overtimeSum : null,
          workdayLateLeaveDays: b.workdayLateLeaveDays,
          coreRatio: b.taggedDenominatorDays > 0
              ? b.coreDays / b.taggedDenominatorDays
              : null,
          totalStudyMinutes: b.recordedDaysCount > 0 ? b.studySum : null,
        );
      }(),
  ];

  final uniqueKeywords =
      extractUniqueKeywords(dailyRows.map((row) => row.record.keywords));

  return StatsSummary(
    period: period,
    recordedDaysCount: recordedDaysCount,
    attendanceDays: attendanceDays,
    workdayCount: workdayCount,
    halfDayCount: halfDayCount,
    restCount: restCount,
    leaveCount: leaveCount,
    routineDays: routineDays,
    coreDays: coreDays,
    mixedDays: mixedDays,
    untaggedDays: untaggedDays,
    workdayOvertimeDays: workdayOvertimeDays,
    weekendOrRestOvertimeDays: weekendOrRestOvertimeDays,
    workdayLateLeaveDays: workdayLateLeaveDays,
    studyRecordedDays: studyRecordedDays,
    activeNetWorkWeekCount: activeWeekCount,
    totalNetWorkMinutes: totalNetWorkMinutes,
    totalOnSiteMinutes: totalOnSiteMinutes,
    totalAwayFromHomeMinutes: totalAwayFromHomeMinutes,
    totalOvertimeMinutes: totalOvertimeMinutes,
    totalStudyMinutes: totalStudyMinutes,
    weeklyAvgNetWorkMinutes: weeklyAvgNetWorkMinutes,
    weeklyAvgOvertimeMinutes: weeklyAvgOvertimeMinutes,
    avgCommuteMinutes: avgCommuteMinutes,
    avgMorningCommuteMinutes: avgMorningCommuteMinutes,
    avgEveningCommuteMinutes: avgEveningCommuteMinutes,
    avgOnSiteMinutes: avgOnSiteMinutes,
    avgAwayFromHomeMinutes: avgAwayFromHomeMinutes,
    avgStudyMinutes: avgStudyMinutes,
    coreRatio: coreRatio,
    daysSinceLastBackup: daysSinceLastBackup,
    alerts: alerts,
    dailyRows: dailyRows,
    saturdayEntries: saturdayEntries,
    weeklyRollups: weeklyRollups,
    uniqueKeywords: uniqueKeywords,
  );
}
