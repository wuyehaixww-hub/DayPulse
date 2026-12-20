import 'dart:convert';

import 'package:day_pulse/data/store.dart';
import 'package:day_pulse/logic/export.dart';
import 'package:day_pulse/models/day_record.dart';
import 'package:day_pulse/models/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Date & time helpers', () {
    test('validates calendar dates and time strings strictly', () {
      expect(isValidDateKey('2026-12-01'), isTrue);
      expect(isValidDateKey('2024-02-29'), isTrue);
      expect(isValidDateKey('2026-02-29'), isFalse);
      expect(isValidDateKey('2026-02-30'), isFalse);
      expect(isValidDateKey('2026-13-01'), isFalse);
      expect(isValidDateKey('2026-12-1'), isFalse);

      expect(isValidTimeString('00:00'), isTrue);
      expect(isValidTimeString('23:59'), isTrue);
      expect(isValidTimeString('24:00'), isFalse);
      expect(isValidTimeString('12:60'), isFalse);
      expect(isValidTimeString('9:00'), isFalse);
    });

    test('formatLocalIso8601 round-trips through DateTime.parse', () {
      final dt = DateTime(2026, 12, 6, 21, 10, 5);
      final iso = formatLocalIso8601(dt);
      expect(
        iso,
        matches(RegExp(r'^2026-12-06T21:10:05[+-]\d{2}:\d{2}$')),
      );
      expect(DateTime.parse(iso).isAtSameMomentAs(dt), isTrue);
      expect(DateTime.parse(iso).toLocal(), equals(dt));
    });
  });

  group('DayRecord model', () {
    test('round-trips all 12 JSON fields and computes derived helpers', () {
      const record = DayRecord(
        date: '2026-12-01',
        dayType: DayType.work,
        leaveHome: '07:52',
        arriveWork: '08:51',
        lunchStart: '11:50',
        lunchEnd: '13:25',
        leaveWork: '18:40',
        arriveHome: '19:47',
        taskTag: TaskTag.core,
        note: '整理自动化脚本',
        keywords: 'pytest, 串口',
        studyMinutes: 45,
      );

      final jsonMap = record.toJson();
      expect(
        jsonMap.keys,
        equals([
          'date',
          'dayType',
          'leaveHome',
          'arriveWork',
          'lunchStart',
          'lunchEnd',
          'leaveWork',
          'arriveHome',
          'taskTag',
          'note',
          'keywords',
          'studyMinutes',
        ]),
      );

      final decoded = DayRecord.fromJson(jsonMap);
      expect(decoded, equals(record));
      expect(decoded.isEmptyRecord, isFalse);
      expect(decoded.hasAnyTimeNode, isTrue);
      expect(decoded.hasClosingContent, isTrue);
      expect(decoded.hasRecordedActivity, isTrue);
    });

    test('copyWith and withTime support explicitly clearing nullable fields', () {
      const base = DayRecord(
        date: '2026-12-01',
        dayType: DayType.leave,
        leaveHome: '08:00',
        leaveWork: '18:30',
        studyMinutes: 30,
      );

      final cleared = base
          .copyWith(dayType: null, studyMinutes: null)
          .withTime(TimeNode.leaveHome, null)
          .withTime(TimeNode.leaveWork, null);

      expect(cleared.dayType, isNull);
      expect(cleared.leaveHome, isNull);
      expect(cleared.leaveWork, isNull);
      expect(cleared.studyMinutes, isNull);
      expect(cleared.isEmptyRecord, isTrue);
      expect(cleared.effectiveDayType, equals(DayType.work));
    });

    test('effectiveDayType follows weekday defaults when dayType is null', () {
      expect(DayRecord.empty('2026-11-30').effectiveDayType, DayType.work);
      expect(DayRecord.empty('2026-12-05').effectiveDayType, DayType.half);
      expect(DayRecord.empty('2026-12-06').effectiveDayType, DayType.rest);

      final overridden = DayRecord.empty('2026-12-06').copyWith(
        dayType: DayType.work,
      );
      expect(overridden.effectiveDayType, DayType.work);
      expect(overridden.isEmptyRecord, isFalse);
    });

    test('distinguishes hasAnyTimeNode, hasClosingContent, hasRecordedActivity', () {
      final onlyDayType = DayRecord.empty('2026-12-01').copyWith(
        dayType: DayType.rest,
      );
      expect(onlyDayType.isEmptyRecord, isFalse);
      expect(onlyDayType.hasAnyTimeNode, isFalse);
      expect(onlyDayType.hasClosingContent, isFalse);
      expect(onlyDayType.hasRecordedActivity, isFalse);

      final onlyNote = DayRecord.empty('2026-12-01').copyWith(note: '记录');
      expect(onlyNote.hasAnyTimeNode, isFalse);
      expect(onlyNote.hasClosingContent, isTrue);
      expect(onlyNote.hasRecordedActivity, isTrue);
    });
  });

  group('Settings & AppMeta models', () {
    test('Settings defaults and JSON round-trip match PRD §4.5 & §5', () {
      const defaults = Settings.defaults();
      final jsonMap = defaults.toJson();
      expect(
        jsonMap,
        equals({
          'startDate': '2026-12-01',
          'workStart': '09:00',
          'lunchStart': '11:45',
          'lunchEnd': '13:30',
          'workEnd': '18:00',
          'halfDayEnd': '11:45',
          'lateThreshold': '20:30',
          'halfDayLateThreshold': '12:30',
          'lateAlertDays': 3,
        }),
      );
      expect(Settings.fromJson(jsonMap), equals(defaults));
    });

    test('AppMeta round-trips studyTimer and preRestoreSnapshot', () {
      final meta = AppMeta(
        lastBackupAt: '2026-12-06T21:10:00+08:00',
        studyTimer: const StudyTimerState(
          date: '2026-12-01',
          startedAt: '2026-12-01T21:00:00+08:00',
        ),
        preRestoreSnapshot: RestoreSnapshot(
          takenAt: '2026-12-06T22:00:00+08:00',
          records: {
            '2026-12-01': const DayRecord(
              date: '2026-12-01',
              arriveWork: '08:55',
            ),
          },
          settings: const Settings.defaults(),
        ),
      );

      final jsonMap = meta.toJson();
      expect(
        jsonMap.keys,
        equals(['lastBackupAt', 'studyTimer', 'preRestoreSnapshot']),
      );
      expect(AppMeta.fromJson(jsonMap), equals(meta));
    });
  });

  group('SharedPrefsStore & empty-record skipping', () {
    test('uses exact storage keys and skips empty records on persistence', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = SharedPrefsStore(Future.value(prefs));
      final repo = DayPulseRepository(store);
      await repo.load();

      await repo.saveRecord(DayRecord.empty('2026-12-01'));
      expect(prefs.getString(kRecordsStorageKey), isNull);

      final saved = DayRecord.empty('2026-12-01').copyWith(
        arriveWork: '08:58',
      );
      await repo.saveRecord(saved);
      expect(prefs.getString(kRecordsStorageKey), isNotNull);

      final decoded = jsonDecode(prefs.getString(kRecordsStorageKey)!) as Map;
      expect(decoded.keys, equals(['2026-12-01']));

      await repo.saveRecord(saved.withTime(TimeNode.arriveWork, null));
      final afterClear =
          jsonDecode(prefs.getString(kRecordsStorageKey)!) as Map;
      expect(afterClear, isEmpty);

      final onlyDayType =
          DayRecord.empty('2026-12-06').copyWith(dayType: DayType.work);
      await repo.saveRecord(onlyDayType);
      final reloaded = await store.loadRecords();
      expect(reloaded['2026-12-06'], equals(onlyDayType));
    });
  });

  group('Backup JSON export & validation', () {
    test('builds neutral filename and encodes sorted non-empty backup', () {
      final fileName = buildJsonBackupFileName(DateTime(2026, 12, 6, 9, 5));
      expect(fileName, equals('daypulse_backup_20261206_0905.json'));

      final encoded = encodeBackupJson(
        settings: const Settings.defaults(),
        records: {
          '2026-12-02': const DayRecord(date: '2026-12-02', leaveHome: '08:00'),
          '2026-12-01': DayRecord.empty('2026-12-01'),
        },
        exportedAt: DateTime(2026, 12, 6, 21, 10),
      );

      final payload = parseAndValidateBackupJson(encoded);
      expect(payload.app, equals('DayPulse'));
      expect(payload.schemaVersion, equals(1));
      expect(payload.records.keys, equals(['2026-12-02']));
    });

    test('rejects invalid backup payloads with BackupValidationException', () {
      final validJson = jsonDecode(
        encodeBackupJson(
          settings: const Settings.defaults(),
          records: {
            '2026-12-01': const DayRecord(
              date: '2026-12-01',
              arriveWork: '09:00',
            ),
          },
          exportedAt: DateTime(2026, 12, 1, 20, 0),
        ),
      ) as Map<String, dynamic>;

      Map<String, dynamic> cloneValid() =>
          jsonDecode(jsonEncode(validJson)) as Map<String, dynamic>;

      expect(
        () => parseAndValidateBackupJson('   '),
        throwsA(isA<BackupValidationException>()),
      );
      expect(
        () => parseAndValidateBackupJson('{not json'),
        throwsA(isA<BackupValidationException>()),
      );

      final wrongApp = cloneValid()..['app'] = 'OtherApp';
      expect(
        () => parseAndValidateBackupJson(jsonEncode(wrongApp)),
        throwsA(isA<BackupValidationException>()),
      );

      final wrongVer = cloneValid()..['schemaVersion'] = 2;
      expect(
        () => parseAndValidateBackupJson(jsonEncode(wrongVer)),
        throwsA(isA<BackupValidationException>()),
      );

      final badExportedAt = cloneValid()..['exportedAt'] = 'not-a-date';
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badExportedAt)),
        throwsA(isA<BackupValidationException>()),
      );

      final badSettings = cloneValid();
      (badSettings['settings'] as Map<String, dynamic>)['workEnd'] = '99:00';
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badSettings)),
        throwsA(isA<BackupValidationException>()),
      );

      final badDateKey = cloneValid();
      badDateKey['records'] = {
        '2026-02-30': const DayRecord(date: '2026-12-01').toJson(),
      };
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badDateKey)),
        throwsA(isA<BackupValidationException>()),
      );

      final mismatchedDate = cloneValid();
      mismatchedDate['records'] = {
        '2026-12-01': const DayRecord(date: '2026-12-02').toJson(),
      };
      expect(
        () => parseAndValidateBackupJson(jsonEncode(mismatchedDate)),
        throwsA(isA<BackupValidationException>()),
      );

      final badTime = cloneValid();
      badTime['records'] = {
        '2026-12-01': {
          ...const DayRecord(date: '2026-12-01').toJson(),
          'arriveWork': '25:00',
        },
      };
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badTime)),
        throwsA(isA<BackupValidationException>()),
      );

      final badStudy = cloneValid();
      badStudy['records'] = {
        '2026-12-01': {
          ...const DayRecord(date: '2026-12-01').toJson(),
          'studyMinutes': -5,
        },
      };
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badStudy)),
        throwsA(isA<BackupValidationException>()),
      );

      final badTag = cloneValid();
      badTag['records'] = {
        '2026-12-01': {
          ...const DayRecord(date: '2026-12-01').toJson(),
          'taskTag': 'unknown',
        },
      };
      expect(
        () => parseAndValidateBackupJson(jsonEncode(badTag)),
        throwsA(isA<BackupValidationException>()),
      );
    });
  });

  group('PRD T15: Restore & rollback snapshot', () {
    test('replaces 10 days with 3 days, clears running timer, and rolls back cleanly', () async {
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      await repo.load();

      for (var day = 1; day <= 10; day++) {
        final dateKey = '2026-12-${day.toString().padLeft(2, '0')}';
        await repo.saveRecord(
          DayRecord(
            date: dateKey,
            leaveHome: '08:00',
            arriveWork: '09:00',
            note: '第$day天记录',
          ),
        );
      }
      final originalSettings = const Settings.defaults().copyWith(
        workEnd: '18:30',
      );
      await repo.saveSettings(originalSettings);
      await repo.markBackupCompleted(DateTime(2026, 12, 10, 20, 0));
      await repo.saveMeta(
        repo.meta.copyWith(
          studyTimer: const StudyTimerState(
            date: '2026-12-10',
            startedAt: '2026-12-10T21:00:00+08:00',
          ),
        ),
      );
      final savedLastBackupAt = repo.meta.lastBackupAt;
      final originalRecords = Map<String, DayRecord>.from(repo.records);
      expect(originalRecords.length, equals(10));

      final backupJson = encodeBackupJson(
        settings: const Settings.defaults(),
        records: {
          for (var day = 1; day <= 3; day++)
            '2026-11-${(20 + day).toString().padLeft(2, '0')}': DayRecord(
              date: '2026-11-${(20 + day).toString().padLeft(2, '0')}',
              arriveWork: '08:55',
            ),
        },
        exportedAt: DateTime(2026, 11, 25, 19, 0),
      );

      final preview = repo.previewRestore(backupJson);
      expect(preview.incomingCount, equals(3));
      expect(preview.currentCount, equals(10));
      expect(preview.hasRunningStudyTimer, isTrue);

      await repo.applyRestore(
        preview.payload,
        now: DateTime(2026, 12, 10, 21, 30),
      );
      expect(repo.records.length, equals(3));
      expect(repo.settings, equals(const Settings.defaults()));
      expect(repo.meta.lastBackupAt, equals(savedLastBackupAt));
      expect(repo.meta.studyTimer, isNull);
      expect(repo.meta.preRestoreSnapshot, isNotNull);
      expect(repo.meta.preRestoreSnapshot!.records.length, equals(10));

      final repoAfterRestart = DayPulseRepository(store);
      await repoAfterRestart.load();
      expect(repoAfterRestart.records.length, equals(3));
      expect(repoAfterRestart.meta.preRestoreSnapshot, isNotNull);

      final rolledBack = await repoAfterRestart.rollbackRestore();
      expect(rolledBack, isTrue);
      expect(repoAfterRestart.records, equals(originalRecords));
      expect(repoAfterRestart.settings, equals(originalSettings));
      expect(repoAfterRestart.meta.preRestoreSnapshot, isNull);
      expect(repoAfterRestart.meta.studyTimer, isNull);
      expect(repoAfterRestart.meta.lastBackupAt, equals(savedLastBackupAt));

      final secondRollback = await repoAfterRestart.rollbackRestore();
      expect(secondRollback, isFalse);
    });
  });
}
