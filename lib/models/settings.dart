import 'day_record.dart';

const Object _unset = Object();

/// Schedule settings corresponding to `settings_v1` in PRD §4.5 & §5.
class Settings {
  const Settings({
    required this.startDate,
    required this.workStart,
    required this.lunchStart,
    required this.lunchEnd,
    required this.workEnd,
    required this.halfDayEnd,
    required this.lateThreshold,
    required this.halfDayLateThreshold,
    required this.lateAlertDays,
  });

  const Settings.defaults()
      : startDate = '2026-12-01',
        workStart = '09:00',
        lunchStart = '11:45',
        lunchEnd = '13:30',
        workEnd = '18:00',
        halfDayEnd = '11:45',
        lateThreshold = '20:30',
        halfDayLateThreshold = '12:30',
        lateAlertDays = 3;

  factory Settings.fromJson(Map<String, dynamic> json) {
    final startDate = json['startDate'];
    if (startDate is! String || !isValidDateKey(startDate)) {
      throw FormatException('Invalid Settings.startDate: $startDate');
    }
    final lateAlertDays = json['lateAlertDays'];
    if (lateAlertDays is! int || lateAlertDays < 1) {
      throw FormatException('Invalid Settings.lateAlertDays: $lateAlertDays');
    }
    return Settings(
      startDate: startDate,
      workStart: _requireTime(json['workStart'], 'workStart'),
      lunchStart: _requireTime(json['lunchStart'], 'lunchStart'),
      lunchEnd: _requireTime(json['lunchEnd'], 'lunchEnd'),
      workEnd: _requireTime(json['workEnd'], 'workEnd'),
      halfDayEnd: _requireTime(json['halfDayEnd'], 'halfDayEnd'),
      lateThreshold: _requireTime(json['lateThreshold'], 'lateThreshold'),
      halfDayLateThreshold:
          _requireTime(json['halfDayLateThreshold'], 'halfDayLateThreshold'),
      lateAlertDays: lateAlertDays,
    );
  }

  static String _requireTime(Object? raw, String field) {
    if (raw is! String || !isValidTimeString(raw)) {
      throw FormatException('Invalid Settings.$field: $raw');
    }
    return raw;
  }

  final String startDate;
  final String workStart;
  final String lunchStart;
  final String lunchEnd;
  final String workEnd;
  final String halfDayEnd;
  final String lateThreshold;
  final String halfDayLateThreshold;
  final int lateAlertDays;

  Settings copyWith({
    String? startDate,
    String? workStart,
    String? lunchStart,
    String? lunchEnd,
    String? workEnd,
    String? halfDayEnd,
    String? lateThreshold,
    String? halfDayLateThreshold,
    int? lateAlertDays,
  }) {
    return Settings(
      startDate: startDate ?? this.startDate,
      workStart: workStart ?? this.workStart,
      lunchStart: lunchStart ?? this.lunchStart,
      lunchEnd: lunchEnd ?? this.lunchEnd,
      workEnd: workEnd ?? this.workEnd,
      halfDayEnd: halfDayEnd ?? this.halfDayEnd,
      lateThreshold: lateThreshold ?? this.lateThreshold,
      halfDayLateThreshold: halfDayLateThreshold ?? this.halfDayLateThreshold,
      lateAlertDays: lateAlertDays ?? this.lateAlertDays,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'startDate': startDate,
      'workStart': workStart,
      'lunchStart': lunchStart,
      'lunchEnd': lunchEnd,
      'workEnd': workEnd,
      'halfDayEnd': halfDayEnd,
      'lateThreshold': lateThreshold,
      'halfDayLateThreshold': halfDayLateThreshold,
      'lateAlertDays': lateAlertDays,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is Settings &&
            runtimeType == other.runtimeType &&
            startDate == other.startDate &&
            workStart == other.workStart &&
            lunchStart == other.lunchStart &&
            lunchEnd == other.lunchEnd &&
            workEnd == other.workEnd &&
            halfDayEnd == other.halfDayEnd &&
            lateThreshold == other.lateThreshold &&
            halfDayLateThreshold == other.halfDayLateThreshold &&
            lateAlertDays == other.lateAlertDays;
  }

  @override
  int get hashCode => Object.hash(
        startDate,
        workStart,
        lunchStart,
        lunchEnd,
        workEnd,
        halfDayEnd,
        lateThreshold,
        halfDayLateThreshold,
        lateAlertDays,
      );
}

/// Active self-study timer state stored in `meta_v1.studyTimer`.
class StudyTimerState {
  const StudyTimerState({
    required this.date,
    required this.startedAt,
  });

  factory StudyTimerState.fromJson(Map<String, dynamic> json) {
    final date = json['date'];
    if (date is! String || !isValidDateKey(date)) {
      throw FormatException('Invalid StudyTimerState.date: $date');
    }
    final startedAt = json['startedAt'];
    if (startedAt is! String || DateTime.tryParse(startedAt) == null) {
      throw FormatException('Invalid StudyTimerState.startedAt: $startedAt');
    }
    return StudyTimerState(date: date, startedAt: startedAt);
  }

  final String date;
  final String startedAt;

  DateTime get startedAtDateTime => DateTime.parse(startedAt);

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'date': date,
      'startedAt': startedAt,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is StudyTimerState &&
            runtimeType == other.runtimeType &&
            date == other.date &&
            startedAt == other.startedAt;
  }

  @override
  int get hashCode => Object.hash(date, startedAt);
}

/// Snapshot captured right before applying a backup restore (`meta_v1.preRestoreSnapshot`).
class RestoreSnapshot {
  RestoreSnapshot({
    required this.takenAt,
    required Map<String, DayRecord> records,
    required this.settings,
  }) : records = Map<String, DayRecord>.unmodifiable(records);

  factory RestoreSnapshot.fromJson(Map<String, dynamic> json) {
    final takenAt = json['takenAt'];
    if (takenAt is! String || DateTime.tryParse(takenAt) == null) {
      throw FormatException('Invalid RestoreSnapshot.takenAt: $takenAt');
    }
    final rawSettings = json['settings'];
    if (rawSettings is! Map) {
      throw const FormatException('Invalid RestoreSnapshot.settings');
    }
    final settings = Settings.fromJson(Map<String, dynamic>.from(rawSettings));

    final rawRecords = json['records'];
    if (rawRecords is! Map) {
      throw const FormatException('Invalid RestoreSnapshot.records');
    }
    final parsedRecords = <String, DayRecord>{};
    for (final entry in rawRecords.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || !isValidDateKey(key) || value is! Map) {
        throw FormatException('Invalid snapshot record entry: $key');
      }
      final record = DayRecord.fromJson(Map<String, dynamic>.from(value));
      if (record.date != key) {
        throw FormatException(
          'Snapshot record key mismatch: $key != ${record.date}',
        );
      }
      if (!record.isEmptyRecord) {
        parsedRecords[key] = record;
      }
    }

    return RestoreSnapshot(
      takenAt: takenAt,
      records: parsedRecords,
      settings: settings,
    );
  }

  final String takenAt;
  final Map<String, DayRecord> records;
  final Settings settings;

  Map<String, dynamic> toJson() {
    final sortedKeys = records.keys.toList()..sort();
    return <String, dynamic>{
      'takenAt': takenAt,
      'records': <String, dynamic>{
        for (final key in sortedKeys) key: records[key]!.toJson(),
      },
      'settings': settings.toJson(),
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other is! RestoreSnapshot ||
        runtimeType != other.runtimeType ||
        takenAt != other.takenAt ||
        settings != other.settings ||
        records.length != other.records.length) {
      return false;
    }
    for (final entry in records.entries) {
      if (other.records[entry.key] != entry.value) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
        takenAt,
        settings,
        Object.hashAllUnordered(
          records.entries.map((e) => Object.hash(e.key, e.value)),
        ),
      );
}

/// Application metadata persisted under `meta_v1` in PRD §5.
class AppMeta {
  const AppMeta({
    this.lastBackupAt,
    this.studyTimer,
    this.preRestoreSnapshot,
  });

  const AppMeta.empty()
      : lastBackupAt = null,
        studyTimer = null,
        preRestoreSnapshot = null;

  factory AppMeta.fromJson(Map<String, dynamic> json) {
    final rawLastBackup = json['lastBackupAt'];
    if (rawLastBackup != null &&
        (rawLastBackup is! String || DateTime.tryParse(rawLastBackup) == null)) {
      throw FormatException('Invalid AppMeta.lastBackupAt: $rawLastBackup');
    }

    final rawStudyTimer = json['studyTimer'];
    StudyTimerState? studyTimer;
    if (rawStudyTimer != null) {
      if (rawStudyTimer is! Map) {
        throw const FormatException('Invalid AppMeta.studyTimer');
      }
      studyTimer =
          StudyTimerState.fromJson(Map<String, dynamic>.from(rawStudyTimer));
    }

    final rawSnapshot = json['preRestoreSnapshot'];
    RestoreSnapshot? snapshot;
    if (rawSnapshot != null) {
      if (rawSnapshot is! Map) {
        throw const FormatException('Invalid AppMeta.preRestoreSnapshot');
      }
      snapshot =
          RestoreSnapshot.fromJson(Map<String, dynamic>.from(rawSnapshot));
    }

    return AppMeta(
      lastBackupAt: rawLastBackup as String?,
      studyTimer: studyTimer,
      preRestoreSnapshot: snapshot,
    );
  }

  final String? lastBackupAt;
  final StudyTimerState? studyTimer;
  final RestoreSnapshot? preRestoreSnapshot;

  AppMeta copyWith({
    Object? lastBackupAt = _unset,
    Object? studyTimer = _unset,
    Object? preRestoreSnapshot = _unset,
  }) {
    return AppMeta(
      lastBackupAt: identical(lastBackupAt, _unset)
          ? this.lastBackupAt
          : lastBackupAt as String?,
      studyTimer: identical(studyTimer, _unset)
          ? this.studyTimer
          : studyTimer as StudyTimerState?,
      preRestoreSnapshot: identical(preRestoreSnapshot, _unset)
          ? this.preRestoreSnapshot
          : preRestoreSnapshot as RestoreSnapshot?,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'lastBackupAt': lastBackupAt,
      'studyTimer': studyTimer?.toJson(),
      'preRestoreSnapshot': preRestoreSnapshot?.toJson(),
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AppMeta &&
            runtimeType == other.runtimeType &&
            lastBackupAt == other.lastBackupAt &&
            studyTimer == other.studyTimer &&
            preRestoreSnapshot == other.preRestoreSnapshot;
  }

  @override
  int get hashCode =>
      Object.hash(lastBackupAt, studyTimer, preRestoreSnapshot);
}
