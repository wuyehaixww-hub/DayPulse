// Core day record model and date/time formatting helpers for DayPulse.

const Object _unset = Object();

final RegExp _dateKeyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final RegExp _timeHmPattern = RegExp(r'^\d{2}:\d{2}$');

/// Returns true if [value] matches `YYYY-MM-DD` and represents a real calendar date.
bool isValidDateKey(String value) {
  if (!_dateKeyPattern.hasMatch(value)) {
    return false;
  }
  final year = int.parse(value.substring(0, 4));
  final month = int.parse(value.substring(5, 7));
  final day = int.parse(value.substring(8, 10));
  if (month < 1 || month > 12 || day < 1 || day > 31) {
    return false;
  }
  final dt = DateTime(year, month, day);
  return dt.year == year && dt.month == month && dt.day == day;
}

/// Parses a validated `YYYY-MM-DD` string into a local midnight [DateTime].
DateTime parseDateKey(String dateKey) {
  if (!isValidDateKey(dateKey)) {
    throw FormatException('Invalid date key: $dateKey');
  }
  final year = int.parse(dateKey.substring(0, 4));
  final month = int.parse(dateKey.substring(5, 7));
  final day = int.parse(dateKey.substring(8, 10));
  return DateTime(year, month, day);
}

/// Formats [dt] as `YYYY-MM-DD`.
String formatDateKey(DateTime dt) {
  final y = dt.year.toString().padLeft(4, '0');
  final m = dt.month.toString().padLeft(2, '0');
  final d = dt.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Returns true if [value] matches 24-hour `HH:mm` (`00:00`..`23:59`).
bool isValidTimeString(String value) {
  if (!_timeHmPattern.hasMatch(value)) {
    return false;
  }
  final hour = int.parse(value.substring(0, 2));
  final minute = int.parse(value.substring(3, 5));
  return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;
}

/// Formats [dt] as `HH:mm`.
String formatTimeHm(DateTime dt) {
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  return '$h:$m';
}

/// Formats [dt] as local ISO-8601 with timezone offset, e.g. `2026-12-06T21:10:00+08:00`.
String formatLocalIso8601(DateTime dt) {
  final local = dt.isUtc ? dt.toLocal() : dt;
  final datePart = formatDateKey(local);
  final h = local.hour.toString().padLeft(2, '0');
  final m = local.minute.toString().padLeft(2, '0');
  final s = local.second.toString().padLeft(2, '0');
  final offset = local.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final absMinutes = offset.inMinutes.abs();
  final offH = (absMinutes ~/ 60).toString().padLeft(2, '0');
  final offM = (absMinutes % 60).toString().padLeft(2, '0');
  return '${datePart}T$h:$m:$s$sign$offH:$offM';
}

/// Ordered daily timestamp nodes defined by PRD §3.1.
enum TimeNode {
  leaveHome('leaveHome', '出门'),
  arriveWork('arriveWork', '到岗'),
  lunchStart('lunchStart', '午休始'),
  lunchEnd('lunchEnd', '午休终'),
  leaveWork('leaveWork', '离岗'),
  arriveHome('arriveHome', '到家');

  const TimeNode(this.code, this.label);

  final String code;
  final String label;

  /// Only leaving work and arriving home support `+1` after-midnight display.
  bool get supportsAfterMidnight =>
      this == TimeNode.leaveWork || this == TimeNode.arriveHome;
}

/// Day classification governing overtime threshold and default view.
enum DayType {
  work('work', '工作日'),
  half('half', '半天'),
  rest('rest', '休息'),
  leave('leave', '请假');

  const DayType(this.code, this.label);

  final String code;
  final String label;

  static DayType? tryFromCode(String? code) {
    if (code == null) {
      return null;
    }
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    return null;
  }

  static DayType defaultForWeekday(int weekday) {
    if (weekday >= DateTime.monday && weekday <= DateTime.friday) {
      return DayType.work;
    }
    if (weekday == DateTime.saturday) {
      return DayType.half;
    }
    return DayType.rest;
  }

  static DayType defaultForDateKey(String dateKey) {
    return defaultForWeekday(parseDateKey(dateKey).weekday);
  }
}

/// Daily work category tag (PRD §4.2 F-H11 & §5).
enum TaskTag {
  none('none', '未定', ''),
  routine('routine', '常规', '执行用例 / 重复操作'),
  core('core', '核心', '写脚本 / 自动化 / 定位分析问题'),
  mixed('mixed', '混合', '常规与核心任务都有');

  const TaskTag(this.code, this.label, this.tooltip);

  final String code;
  final String label;
  final String tooltip;

  static TaskTag? tryFromCode(String? code) {
    if (code == null) {
      return null;
    }
    for (final value in values) {
      if (value.code == code) {
        return value;
      }
    }
    return null;
  }
}

/// Single day record matching the fixed 12-field schema in PRD §5.
class DayRecord {
  const DayRecord({
    required this.date,
    this.dayType,
    this.leaveHome,
    this.arriveWork,
    this.lunchStart,
    this.lunchEnd,
    this.leaveWork,
    this.arriveHome,
    this.taskTag = TaskTag.none,
    this.note = '',
    this.keywords = '',
    this.studyMinutes,
  });

  factory DayRecord.empty(String date) {
    if (!isValidDateKey(date)) {
      throw FormatException('Invalid date key: $date');
    }
    return DayRecord(date: date);
  }

  factory DayRecord.fromJson(Map<String, dynamic> json) {
    final rawDate = json['date'];
    if (rawDate is! String || !isValidDateKey(rawDate)) {
      throw FormatException('Invalid DayRecord.date: $rawDate');
    }

    final rawDayType = json['dayType'];
    DayType? dayType;
    if (rawDayType != null) {
      if (rawDayType is! String) {
        throw FormatException('Invalid DayRecord.dayType: $rawDayType');
      }
      dayType = DayType.tryFromCode(rawDayType);
      if (dayType == null) {
        throw FormatException('Unknown DayRecord.dayType: $rawDayType');
      }
    }

    final rawTaskTag = json['taskTag'];
    if (rawTaskTag is! String) {
      throw FormatException('Invalid DayRecord.taskTag: $rawTaskTag');
    }
    final taskTag = TaskTag.tryFromCode(rawTaskTag);
    if (taskTag == null) {
      throw FormatException('Unknown DayRecord.taskTag: $rawTaskTag');
    }

    final rawNote = json['note'];
    if (rawNote is! String) {
      throw FormatException('Invalid DayRecord.note: $rawNote');
    }

    final rawKeywords = json['keywords'];
    if (rawKeywords is! String) {
      throw FormatException('Invalid DayRecord.keywords: $rawKeywords');
    }

    final rawStudy = json['studyMinutes'];
    if (rawStudy != null && (rawStudy is! int || rawStudy < 0)) {
      throw FormatException('Invalid DayRecord.studyMinutes: $rawStudy');
    }

    return DayRecord(
      date: rawDate,
      dayType: dayType,
      leaveHome: _parseOptionalTime(json['leaveHome'], 'leaveHome'),
      arriveWork: _parseOptionalTime(json['arriveWork'], 'arriveWork'),
      lunchStart: _parseOptionalTime(json['lunchStart'], 'lunchStart'),
      lunchEnd: _parseOptionalTime(json['lunchEnd'], 'lunchEnd'),
      leaveWork: _parseOptionalTime(json['leaveWork'], 'leaveWork'),
      arriveHome: _parseOptionalTime(json['arriveHome'], 'arriveHome'),
      taskTag: taskTag,
      note: rawNote,
      keywords: rawKeywords,
      studyMinutes: rawStudy as int?,
    );
  }

  static String? _parseOptionalTime(Object? raw, String field) {
    if (raw == null) {
      return null;
    }
    if (raw is! String || !isValidTimeString(raw)) {
      throw FormatException('Invalid DayRecord.$field: $raw');
    }
    return raw;
  }

  final String date;
  final DayType? dayType;
  final String? leaveHome;
  final String? arriveWork;
  final String? lunchStart;
  final String? lunchEnd;
  final String? leaveWork;
  final String? arriveHome;
  final TaskTag taskTag;
  final String note;
  final String keywords;
  final int? studyMinutes;

  DayType get effectiveDayType => dayType ?? DayType.defaultForDateKey(date);

  String? timeOf(TimeNode node) {
    return switch (node) {
      TimeNode.leaveHome => leaveHome,
      TimeNode.arriveWork => arriveWork,
      TimeNode.lunchStart => lunchStart,
      TimeNode.lunchEnd => lunchEnd,
      TimeNode.leaveWork => leaveWork,
      TimeNode.arriveHome => arriveHome,
    };
  }

  DayRecord withTime(TimeNode node, String? value) {
    if (value != null && !isValidTimeString(value)) {
      throw FormatException('Invalid time for ${node.code}: $value');
    }
    return switch (node) {
      TimeNode.leaveHome => copyWith(leaveHome: value),
      TimeNode.arriveWork => copyWith(arriveWork: value),
      TimeNode.lunchStart => copyWith(lunchStart: value),
      TimeNode.lunchEnd => copyWith(lunchEnd: value),
      TimeNode.leaveWork => copyWith(leaveWork: value),
      TimeNode.arriveHome => copyWith(arriveHome: value),
    };
  }

  /// True when every mutable field equals its default value (not persisted).
  bool get isEmptyRecord =>
      dayType == null &&
      leaveHome == null &&
      arriveWork == null &&
      lunchStart == null &&
      lunchEnd == null &&
      leaveWork == null &&
      arriveHome == null &&
      taskTag == TaskTag.none &&
      note.isEmpty &&
      keywords.isEmpty &&
      studyMinutes == null;

  bool get hasAnyTimeNode =>
      leaveHome != null ||
      arriveWork != null ||
      lunchStart != null ||
      lunchEnd != null ||
      leaveWork != null ||
      arriveHome != null;

  bool get hasClosingContent =>
      taskTag != TaskTag.none ||
      note.trim().isNotEmpty ||
      keywords.trim().isNotEmpty ||
      studyMinutes != null;

  /// Matches PRD §3.5 "已记录天数".
  bool get hasRecordedActivity => hasAnyTimeNode || hasClosingContent;

  DayRecord copyWith({
    String? date,
    Object? dayType = _unset,
    Object? leaveHome = _unset,
    Object? arriveWork = _unset,
    Object? lunchStart = _unset,
    Object? lunchEnd = _unset,
    Object? leaveWork = _unset,
    Object? arriveHome = _unset,
    TaskTag? taskTag,
    String? note,
    String? keywords,
    Object? studyMinutes = _unset,
  }) {
    return DayRecord(
      date: date ?? this.date,
      dayType: identical(dayType, _unset) ? this.dayType : dayType as DayType?,
      leaveHome: identical(leaveHome, _unset)
          ? this.leaveHome
          : leaveHome as String?,
      arriveWork: identical(arriveWork, _unset)
          ? this.arriveWork
          : arriveWork as String?,
      lunchStart: identical(lunchStart, _unset)
          ? this.lunchStart
          : lunchStart as String?,
      lunchEnd: identical(lunchEnd, _unset)
          ? this.lunchEnd
          : lunchEnd as String?,
      leaveWork: identical(leaveWork, _unset)
          ? this.leaveWork
          : leaveWork as String?,
      arriveHome: identical(arriveHome, _unset)
          ? this.arriveHome
          : arriveHome as String?,
      taskTag: taskTag ?? this.taskTag,
      note: note ?? this.note,
      keywords: keywords ?? this.keywords,
      studyMinutes: identical(studyMinutes, _unset)
          ? this.studyMinutes
          : studyMinutes as int?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'date': date,
      'dayType': dayType?.code,
      'leaveHome': leaveHome,
      'arriveWork': arriveWork,
      'lunchStart': lunchStart,
      'lunchEnd': lunchEnd,
      'leaveWork': leaveWork,
      'arriveHome': arriveHome,
      'taskTag': taskTag.code,
      'note': note,
      'keywords': keywords,
      'studyMinutes': studyMinutes,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is DayRecord &&
            runtimeType == other.runtimeType &&
            date == other.date &&
            dayType == other.dayType &&
            leaveHome == other.leaveHome &&
            arriveWork == other.arriveWork &&
            lunchStart == other.lunchStart &&
            lunchEnd == other.lunchEnd &&
            leaveWork == other.leaveWork &&
            arriveHome == other.arriveHome &&
            taskTag == other.taskTag &&
            note == other.note &&
            keywords == other.keywords &&
            studyMinutes == other.studyMinutes;
  }

  @override
  int get hashCode => Object.hash(
        date,
        dayType,
        leaveHome,
        arriveWork,
        lunchStart,
        lunchEnd,
        leaveWork,
        arriveHome,
        taskTag,
        note,
        keywords,
        studyMinutes,
      );

  @override
  String toString() => 'DayRecord(${toJson()})';
}
