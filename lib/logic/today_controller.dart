import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/store.dart';
import '../models/day_record.dart';
import '../models/settings.dart';
import 'calc.dart';
import 'export.dart';

/// Outcome of a single tap on one of the 6 timestamp cards (PRD §4.2 F-H04).
enum CardTapOutcome {
  punchedNow,
  alreadyFilledHint,
  openTimePickerForBackfill,
}

/// Result returned to the UI after tapping a timestamp card.
class CardTapResult {
  const CardTapResult({
    required this.outcome,
    required this.node,
    this.recordedTime,
  });

  final CardTapOutcome outcome;
  final TimeNode node;
  final String? recordedTime;
}

/// Result returned when stopping or resolving the persisted self-study timer.
class StudyTimerStopResult {
  const StudyTimerStopResult({
    required this.stopped,
    this.dateKey,
    this.addedMinutes = 0,
    this.totalMinutes,
  });

  final bool stopped;
  final String? dateKey;
  final int addedMinutes;
  final int? totalMinutes;
}

class _UndoNodeAction {
  const _UndoNodeAction({
    required this.dateKey,
    required this.node,
    required this.previousValue,
  });

  final String dateKey;
  final TimeNode node;
  final String? previousValue;
}

/// Lightweight ChangeNotifier coordinating Today page state, date-bound debounce,
/// lifecycle flushing, 3-second undo, and persisted self-study timing.
class TodayController extends ChangeNotifier {
  TodayController({
    required this.repository,
    DateTime Function()? nowProvider,
    this.textDebounceDuration = const Duration(milliseconds: 500),
    this.undoWindowDuration = const Duration(seconds: 3),
  }) : _now = nowProvider ?? DateTime.now;

  final DayPulseRepository repository;
  final DateTime Function() _now;
  final Duration textDebounceDuration;
  final Duration undoWindowDuration;

  bool _isInitialized = false;
  bool _disposed = false;
  late String _selectedDateKey;
  int _textSyncRevision = 0;

  final Map<String, bool> _manualClosingExpanded = <String, bool>{};

  Timer? _textDebounceTimer;
  String? _pendingTextDateKey;
  String? _pendingNote;
  String? _pendingKeywords;

  Timer? _undoTimer;
  _UndoNodeAction? _pendingUndo;

  bool get isInitialized => _isInitialized;
  DateTime get now => _now();
  Map<String, DayRecord> get allRecords => repository.records;
  Settings get settings => repository.settings;
  AppMeta get meta => repository.meta;
  String get todayKey => formatDateKey(_now());
  String get selectedDateKey => _selectedDateKey;
  bool get isViewingToday => _selectedDateKey == todayKey;
  bool get canGoNextDay => _selectedDateKey.compareTo(todayKey) < 0;
  int get textSyncRevision => _textSyncRevision;

  List<String> get incompleteDateKeys => _isInitialized
      ? findIncompleteDateKeys(
          records: repository.records,
          todayKey: todayKey,
          settings: repository.settings,
        )
      : const <String>[];

  int get incompleteDaysCount => incompleteDateKeys.length;

  DayRecord get currentRecord {
    final stored = repository.recordFor(_selectedDateKey);
    if (_pendingTextDateKey == _selectedDateKey) {
      return stored.copyWith(
        note: _pendingNote ?? stored.note,
        keywords: _pendingKeywords ?? stored.keywords,
      );
    }
    return stored;
  }

  DayMetrics get currentMetrics =>
      calculateDayMetrics(currentRecord, repository.settings);

  MainButtonRecommendation get mainButtonRecommendation => recommendMainAction(
        record: currentRecord,
        settings: repository.settings,
        now: _now(),
        isToday: isViewingToday,
      );

  bool get isRestOrLeaveView {
    final effective = currentRecord.effectiveDayType;
    return (effective == DayType.rest || effective == DayType.leave) &&
        !currentRecord.hasAnyTimeNode;
  }

  bool get isClosingExpanded {
    final manual = _manualClosingExpanded[_selectedDateKey];
    if (manual != null) {
      return manual;
    }
    if (isRestOrLeaveView || currentRecord.arriveHome != null) {
      return true;
    }
    if (!isViewingToday && currentRecord.hasClosingContent) {
      return true;
    }
    return false;
  }

  int get recordedDaysCount =>
      repository.records.values.where((r) => r.hasRecordedActivity).length;

  StudyTimerState? get activeStudyTimer => repository.meta.studyTimer;
  bool get isStudyTimerRunning => activeStudyTimer != null;

  Duration? get activeStudyElapsed {
    final timer = activeStudyTimer;
    if (timer == null) {
      return null;
    }
    final diff = _now().difference(timer.startedAtDateTime.toLocal());
    return diff.isNegative ? Duration.zero : diff;
  }

  int get activeStudyElapsedMinutes => activeStudyElapsed?.inMinutes ?? 0;

  bool get isStudyTimerOverLimit {
    final elapsed = activeStudyElapsed;
    return elapsed != null && elapsed > const Duration(hours: 6);
  }

  bool get canRollbackRestore => repository.meta.preRestoreSnapshot != null;
  String? get lastBackupAt => repository.meta.lastBackupAt;
  bool get hasPendingUndo => _pendingUndo != null;

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<void> init() async {
    await repository.load();
    _selectedDateKey = todayKey;
    _isInitialized = true;
    _textSyncRevision++;
    _notifySafely();
  }

  Future<bool> selectDate(String dateKey) async {
    if (!isValidDateKey(dateKey) || dateKey.compareTo(todayKey) > 0) {
      return false;
    }
    if (dateKey == _selectedDateKey) {
      return true;
    }
    await flushPendingText();
    _clearUndoState();
    _selectedDateKey = dateKey;
    _textSyncRevision++;
    _notifySafely();
    return true;
  }

  Future<bool> goPreviousDay() {
    final current = parseDateKey(_selectedDateKey);
    final prev = DateTime(current.year, current.month, current.day - 1);
    return selectDate(formatDateKey(prev));
  }

  Future<bool> goNextDay() {
    if (!canGoNextDay) {
      return Future<bool>.value(false);
    }
    final current = parseDateKey(_selectedDateKey);
    final next = DateTime(current.year, current.month, current.day + 1);
    return selectDate(formatDateKey(next));
  }

  Future<void> goToday() async {
    await selectDate(todayKey);
  }

  /// Jumps to the most recent incomplete date, or cycles if already viewing one (PRD §4.2 F-H13).
  Future<String?> jumpToLatestIncompleteDay() async {
    final keys = incompleteDateKeys;
    if (keys.isEmpty) {
      return null;
    }
    final currentIndex = keys.indexOf(_selectedDateKey);
    final String target;
    if (currentIndex == -1 || keys.length == 1) {
      target = keys.first;
    } else {
      target = keys[(currentIndex + 1) % keys.length];
    }
    await selectDate(target);
    return target;
  }

  Future<void> updateSettings(Settings next) async {
    await flushPendingText();
    await repository.saveSettings(next);
    _notifySafely();
  }

  void toggleClosingExpanded() {
    _manualClosingExpanded[_selectedDateKey] = !isClosingExpanded;
    _notifySafely();
  }

  void onNoteChanged(String value) {
    _scheduleTextSave(note: value);
  }

  void onKeywordsChanged(String value) {
    _scheduleTextSave(keywords: value);
  }

  void _scheduleTextSave({String? note, String? keywords}) {
    if (!_isInitialized || _disposed) {
      return;
    }
    final targetDate = _selectedDateKey;
    if (_pendingTextDateKey != null && _pendingTextDateKey != targetDate) {
      unawaited(_flushPendingTextInternal());
    }
    _pendingTextDateKey = targetDate;
    if (note != null) {
      _pendingNote = note;
    }
    if (keywords != null) {
      _pendingKeywords = keywords;
    }
    _textDebounceTimer?.cancel();
    _textDebounceTimer = Timer(
      textDebounceDuration,
      () => unawaited(_flushPendingTextForDate(targetDate)),
    );
  }

  Future<void> _flushPendingTextForDate(String expectedDate) async {
    if (_pendingTextDateKey != expectedDate) {
      return;
    }
    await _flushPendingTextInternal();
  }

  Future<void> flushPendingText() => _flushPendingTextInternal();

  Future<void> _flushPendingTextInternal() async {
    _textDebounceTimer?.cancel();
    _textDebounceTimer = null;

    final dateKey = _pendingTextDateKey;
    final note = _pendingNote;
    final keywords = _pendingKeywords;
    _pendingTextDateKey = null;
    _pendingNote = null;
    _pendingKeywords = null;

    if (dateKey == null || (note == null && keywords == null)) {
      return;
    }

    final existing = repository.recordFor(dateKey);
    final updated = existing.copyWith(
      note: note ?? existing.note,
      keywords: keywords ?? existing.keywords,
    );
    if (updated != existing) {
      await repository.saveRecord(updated);
      _notifySafely();
    }
  }

  void _clearPendingTextWithoutSave() {
    _textDebounceTimer?.cancel();
    _textDebounceTimer = null;
    _pendingTextDateKey = null;
    _pendingNote = null;
    _pendingKeywords = null;
  }

  Future<void> onAppLifecyclePaused() => flushPendingText();

  void _clearUndoState() {
    _undoTimer?.cancel();
    _undoTimer = null;
    _pendingUndo = null;
  }

  void _registerUndo({
    required String dateKey,
    required TimeNode node,
    required String? previousValue,
  }) {
    _clearUndoState();
    _pendingUndo = _UndoNodeAction(
      dateKey: dateKey,
      node: node,
      previousValue: previousValue,
    );
    _undoTimer = Timer(undoWindowDuration, () {
      _pendingUndo = null;
      _undoTimer = null;
      _notifySafely();
    });
  }

  Future<CardTapResult> handleCardTap(TimeNode node) async {
    final existingValue = currentRecord.timeOf(node);
    if (existingValue != null) {
      return CardTapResult(
        outcome: CardTapOutcome.alreadyFilledHint,
        node: node,
        recordedTime: existingValue,
      );
    }

    if (!isViewingToday) {
      return CardTapResult(
        outcome: CardTapOutcome.openTimePickerForBackfill,
        node: node,
      );
    }

    await flushPendingText();
    final hm = formatTimeHm(_now());
    final targetDate = _selectedDateKey;
    final updated = repository.recordFor(targetDate).withTime(node, hm);
    await repository.saveRecord(updated);
    if (node == TimeNode.arriveHome) {
      _manualClosingExpanded.remove(targetDate);
    }
    _registerUndo(
      dateKey: targetDate,
      node: node,
      previousValue: null,
    );
    _notifySafely();
    return CardTapResult(
      outcome: CardTapOutcome.punchedNow,
      node: node,
      recordedTime: hm,
    );
  }

  Future<CardTapResult?> handleMainButtonPunch() async {
    final rec = mainButtonRecommendation;
    if (rec.kind != MainButtonKind.punchNode || rec.node == null) {
      return null;
    }
    return handleCardTap(rec.node!);
  }

  Future<void> setNodeTime(TimeNode node, String hm) async {
    await flushPendingText();
    _clearUndoState();
    final targetDate = _selectedDateKey;
    final existing = repository.recordFor(targetDate);
    final wasArriveHomeNull = existing.arriveHome == null;
    final updated = existing.withTime(node, hm);
    await repository.saveRecord(updated);
    if (node == TimeNode.arriveHome && wasArriveHomeNull) {
      _manualClosingExpanded.remove(targetDate);
    }
    _notifySafely();
  }

  Future<bool> clearNodeTime(TimeNode node) async {
    await flushPendingText();
    final targetDate = _selectedDateKey;
    final existing = repository.recordFor(targetDate);
    final previous = existing.timeOf(node);
    if (previous == null) {
      return false;
    }
    final updated = existing.withTime(node, null);
    await repository.saveRecord(updated);
    _registerUndo(
      dateKey: targetDate,
      node: node,
      previousValue: previous,
    );
    _notifySafely();
    return true;
  }

  Future<bool> undoLastNodeAction() async {
    final undo = _pendingUndo;
    if (undo == null) {
      return false;
    }
    _clearUndoState();
    await flushPendingText();
    final updated = repository
        .recordFor(undo.dateKey)
        .withTime(undo.node, undo.previousValue);
    await repository.saveRecord(updated);
    _notifySafely();
    return true;
  }

  Future<void> setDayType(DayType? dayType) async {
    await flushPendingText();
    final updated =
        repository.recordFor(_selectedDateKey).copyWith(dayType: dayType);
    await repository.saveRecord(updated);
    _notifySafely();
  }

  Future<void> toggleTaskTag(TaskTag tag) async {
    await flushPendingText();
    final existing = repository.recordFor(_selectedDateKey);
    final nextTag = existing.taskTag == tag ? TaskTag.none : tag;
    await repository.saveRecord(existing.copyWith(taskTag: nextTag));
    _notifySafely();
  }

  Future<void> setStudyMinutes(int? minutes) async {
    if (minutes != null && minutes < 0) {
      throw ArgumentError.value(minutes, 'minutes', 'Must be >= 0');
    }
    await flushPendingText();
    final existing = repository.recordFor(_selectedDateKey);
    await repository.saveRecord(existing.copyWith(studyMinutes: minutes));
    _notifySafely();
  }

  Future<void> startStudyTimer() async {
    await flushPendingText();
    final now = _now();
    final timer = StudyTimerState(
      date: formatDateKey(now),
      startedAt: formatLocalIso8601(now),
    );
    await repository.saveMeta(repository.meta.copyWith(studyTimer: timer));
    _notifySafely();
  }

  Future<StudyTimerStopResult> stopStudyTimer() async {
    final timer = activeStudyTimer;
    if (timer == null) {
      return const StudyTimerStopResult(stopped: false);
    }
    final addedMinutes = activeStudyElapsedMinutes;
    return _commitStudyTimerMinutes(timer, addedMinutes);
  }

  Future<StudyTimerStopResult> resolveStudyTimerWithManualMinutes(
    int minutes,
  ) async {
    if (minutes < 0) {
      throw ArgumentError.value(minutes, 'minutes', 'Must be >= 0');
    }
    final timer = activeStudyTimer;
    if (timer == null) {
      return const StudyTimerStopResult(stopped: false);
    }
    return _commitStudyTimerMinutes(timer, minutes);
  }

  Future<StudyTimerStopResult> _commitStudyTimerMinutes(
    StudyTimerState timer,
    int addedMinutes,
  ) async {
    await flushPendingText();
    final target = repository.recordFor(timer.date);
    final int? nextStudyMinutes =
        (addedMinutes == 0 && target.studyMinutes == null)
            ? null
            : (target.studyMinutes ?? 0) + addedMinutes;

    if (nextStudyMinutes != target.studyMinutes) {
      await repository.saveRecord(
        target.copyWith(studyMinutes: nextStudyMinutes),
      );
    }
    await repository.saveMeta(repository.meta.copyWith(studyTimer: null));
    _notifySafely();
    return StudyTimerStopResult(
      stopped: true,
      dateKey: timer.date,
      addedMinutes: addedMinutes,
      totalMinutes: nextStudyMinutes,
    );
  }

  Future<void> discardStudyTimer() async {
    if (activeStudyTimer == null) {
      return;
    }
    await repository.saveMeta(repository.meta.copyWith(studyTimer: null));
    _notifySafely();
  }

  Future<String> prepareBackupJson() async {
    await flushPendingText();
    return repository.buildBackupJson(_now());
  }

  Future<void> markBackupCompleted() async {
    await repository.markBackupCompleted(_now());
    _notifySafely();
  }

  RestorePreview previewRestore(String rawJson) =>
      repository.previewRestore(rawJson);

  Future<void> applyRestore(BackupPayload payload) async {
    _clearPendingTextWithoutSave();
    _clearUndoState();
    await repository.applyRestore(payload, now: _now());
    _manualClosingExpanded.clear();
    _textSyncRevision++;
    _notifySafely();
  }

  Future<bool> rollbackRestore() async {
    _clearPendingTextWithoutSave();
    _clearUndoState();
    final ok = await repository.rollbackRestore();
    if (!ok) {
      return false;
    }
    _manualClosingExpanded.clear();
    _textSyncRevision++;
    _notifySafely();
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _clearUndoState();
    if (_pendingTextDateKey != null) {
      unawaited(_flushPendingTextInternal());
    } else {
      _textDebounceTimer?.cancel();
      _textDebounceTimer = null;
    }
    super.dispose();
  }
}
