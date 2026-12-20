import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../logic/export.dart';
import '../models/day_record.dart';
import '../models/settings.dart';

const String kRecordsStorageKey = 'records_v1';
const String kSettingsStorageKey = 'settings_v1';
const String kMetaStorageKey = 'meta_v1';

/// Loaded snapshot of all persisted keys.
class AppStateData {
  AppStateData({
    required Map<String, DayRecord> records,
    required this.settings,
    required this.meta,
  }) : records = Map<String, DayRecord>.unmodifiable(records);

  final Map<String, DayRecord> records;
  final Settings settings;
  final AppMeta meta;
}

/// Persistence contract for records, settings, and metadata.
abstract interface class AppStore {
  Future<AppStateData> loadAll();
  Future<Map<String, DayRecord>> loadRecords();
  Future<void> saveRecords(Map<String, DayRecord> records);
  Future<Settings> loadSettings();
  Future<void> saveSettings(Settings settings);
  Future<AppMeta> loadMeta();
  Future<void> saveMeta(AppMeta meta);
}

abstract class _JsonStringStore implements AppStore {
  Future<String?> readRawString(String key);
  Future<void> writeRawString(String key, String value);

  @override
  Future<AppStateData> loadAll() async {
    final records = await loadRecords();
    final settings = await loadSettings();
    final meta = await loadMeta();
    return AppStateData(records: records, settings: settings, meta: meta);
  }

  @override
  Future<Map<String, DayRecord>> loadRecords() async {
    final raw = await readRawString(kRecordsStorageKey);
    if (raw == null || raw.trim().isEmpty) {
      return <String, DayRecord>{};
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid records_v1 JSON root');
    }
    final result = <String, DayRecord>{};
    for (final entry in decoded.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is! String || !isValidDateKey(key) || value is! Map) {
        throw FormatException('Invalid record entry in records_v1: $key');
      }
      final record = DayRecord.fromJson(Map<String, dynamic>.from(value));
      if (record.date != key) {
        throw FormatException(
          'Record key mismatch in records_v1: $key != ${record.date}',
        );
      }
      if (!record.isEmptyRecord) {
        result[key] = record;
      }
    }
    return result;
  }

  @override
  Future<void> saveRecords(Map<String, DayRecord> records) async {
    final sortedKeys = records.entries
        .where((e) => !e.value.isEmptyRecord)
        .map((e) => e.key)
        .toList()
      ..sort();
    final encoded = jsonEncode(<String, dynamic>{
      for (final key in sortedKeys) key: records[key]!.toJson(),
    });
    await writeRawString(kRecordsStorageKey, encoded);
  }

  @override
  Future<Settings> loadSettings() async {
    final raw = await readRawString(kSettingsStorageKey);
    if (raw == null || raw.trim().isEmpty) {
      return const Settings.defaults();
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid settings_v1 JSON root');
    }
    return Settings.fromJson(Map<String, dynamic>.from(decoded));
  }

  @override
  Future<void> saveSettings(Settings settings) async {
    await writeRawString(kSettingsStorageKey, jsonEncode(settings.toJson()));
  }

  @override
  Future<AppMeta> loadMeta() async {
    final raw = await readRawString(kMetaStorageKey);
    if (raw == null || raw.trim().isEmpty) {
      return const AppMeta.empty();
    }
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('Invalid meta_v1 JSON root');
    }
    return AppMeta.fromJson(Map<String, dynamic>.from(decoded));
  }

  @override
  Future<void> saveMeta(AppMeta meta) async {
    await writeRawString(kMetaStorageKey, jsonEncode(meta.toJson()));
  }
}

/// Production store backed by `SharedPreferences`.
class SharedPrefsStore extends _JsonStringStore {
  SharedPrefsStore([Future<SharedPreferences>? prefsFuture])
      : _prefsFuture = prefsFuture ?? SharedPreferences.getInstance();

  final Future<SharedPreferences> _prefsFuture;

  @override
  Future<String?> readRawString(String key) async {
    final prefs = await _prefsFuture;
    return prefs.getString(key);
  }

  @override
  Future<void> writeRawString(String key, String value) async {
    final prefs = await _prefsFuture;
    await prefs.setString(key, value);
  }
}

/// Deterministic in-memory store using the exact same JSON serialization path.
class InMemoryAppStore extends _JsonStringStore {
  InMemoryAppStore([Map<String, String>? initialRaw])
      : _storage = Map<String, String>.from(initialRaw ?? const {});

  final Map<String, String> _storage;

  Map<String, String> get rawStorage => Map<String, String>.unmodifiable(_storage);

  @override
  Future<String?> readRawString(String key) async => _storage[key];

  @override
  Future<void> writeRawString(String key, String value) async {
    _storage[key] = value;
  }
}

/// Summary shown in the restore confirmation dialog (PRD §4.4 F-E02 & T15).
class RestorePreview {
  const RestorePreview({
    required this.payload,
    required this.incomingCount,
    required this.currentCount,
    required this.hasRunningStudyTimer,
  });

  final BackupPayload payload;
  final int incomingCount;
  final int currentCount;
  final bool hasRunningStudyTimer;
}

/// Repository coordinating in-memory state with persisted store consistency.
class DayPulseRepository {
  DayPulseRepository(this._store);

  final AppStore _store;

  Map<String, DayRecord> _records = <String, DayRecord>{};
  Settings _settings = const Settings.defaults();
  AppMeta _meta = const AppMeta.empty();
  bool _loaded = false;

  bool get isLoaded => _loaded;
  Map<String, DayRecord> get records =>
      Map<String, DayRecord>.unmodifiable(_records);
  Settings get settings => _settings;
  AppMeta get meta => _meta;

  Future<void> load() async {
    final data = await _store.loadAll();
    _records = Map<String, DayRecord>.from(data.records);
    _settings = data.settings;
    _meta = data.meta;
    _loaded = true;
  }

  DayRecord recordFor(String dateKey) {
    return _records[dateKey] ?? DayRecord.empty(dateKey);
  }

  Future<void> saveRecord(DayRecord record) async {
    if (record.isEmptyRecord) {
      final existed = _records.remove(record.date) != null;
      if (existed || !_loaded) {
        await _store.saveRecords(_records);
      }
      return;
    }
    _records[record.date] = record;
    await _store.saveRecords(_records);
  }

  Future<void> saveSettings(Settings next) async {
    _settings = next;
    await _store.saveSettings(next);
  }

  Future<void> saveMeta(AppMeta next) async {
    _meta = next;
    await _store.saveMeta(next);
  }

  String buildBackupJson(DateTime now) {
    return encodeBackupJson(
      settings: _settings,
      records: _records,
      exportedAt: now,
    );
  }

  Future<void> markBackupCompleted(DateTime now) async {
    final nextMeta = _meta.copyWith(lastBackupAt: formatLocalIso8601(now));
    await saveMeta(nextMeta);
  }

  RestorePreview previewRestore(String rawJson) {
    final payload = parseAndValidateBackupJson(rawJson);
    return RestorePreview(
      payload: payload,
      incomingCount: payload.records.length,
      currentCount: _records.length,
      hasRunningStudyTimer: _meta.studyTimer != null,
    );
  }

  /// Captures pre-restore snapshot, clears active study timer, and overwrites data.
  Future<void> applyRestore(
    BackupPayload payload, {
    required DateTime now,
  }) async {
    final snapshot = RestoreSnapshot(
      takenAt: formatLocalIso8601(now),
      records: Map<String, DayRecord>.from(_records),
      settings: _settings,
    );

    final nextMeta = _meta.copyWith(
      studyTimer: null,
      preRestoreSnapshot: snapshot,
    );
    await _store.saveMeta(nextMeta);
    _meta = nextMeta;

    final nextRecords = Map<String, DayRecord>.fromEntries(
      payload.records.entries.where((e) => !e.value.isEmptyRecord),
    );
    await _store.saveRecords(nextRecords);
    await _store.saveSettings(payload.settings);
    _records = nextRecords;
    _settings = payload.settings;
  }

  /// Restores the saved pre-restore snapshot and clears it afterward.
  Future<bool> rollbackRestore() async {
    final snapshot = _meta.preRestoreSnapshot;
    if (snapshot == null) {
      return false;
    }

    final restoredRecords = Map<String, DayRecord>.fromEntries(
      snapshot.records.entries.where((e) => !e.value.isEmptyRecord),
    );
    await _store.saveRecords(restoredRecords);
    await _store.saveSettings(snapshot.settings);
    _records = restoredRecords;
    _settings = snapshot.settings;

    final nextMeta = _meta.copyWith(
      studyTimer: null,
      preRestoreSnapshot: null,
    );
    await _store.saveMeta(nextMeta);
    _meta = nextMeta;
    return true;
  }
}
