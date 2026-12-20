import 'package:day_pulse/data/store.dart';
import 'package:day_pulse/logic/calc.dart';
import 'package:day_pulse/logic/export.dart';
import 'package:day_pulse/logic/today_controller.dart';
import 'package:day_pulse/models/day_record.dart';
import 'package:day_pulse/models/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PRD T8: Date-bound debounce & lifecycle flush', () {
    test('switching date within 0.2s flushes to original date and never pollutes target', () async {
      final now = DateTime(2026, 12, 2, 20, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
        textDebounceDuration: const Duration(milliseconds: 500),
      );
      await controller.init();

      controller.onKeywordsChanged('a,b "c"');
      controller.onNoteChanged('完成用例排查');
      await Future<void>.delayed(const Duration(milliseconds: 200));

      await controller.goPreviousDay();
      expect(controller.selectedDateKey, equals('2026-12-01'));
      expect(controller.currentRecord.keywords, isEmpty);
      expect(controller.currentRecord.note, isEmpty);

      // Wait past the 500ms debounce window to verify no delayed cross-date write.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(repo.recordFor('2026-12-01').keywords, isEmpty);
      expect(repo.recordFor('2026-12-01').note, isEmpty);

      await controller.goToday();
      expect(controller.selectedDateKey, equals('2026-12-02'));
      expect(controller.currentRecord.keywords, equals('a,b "c"'));
      expect(controller.currentRecord.note, equals('完成用例排查'));

      controller.dispose();
    });

    test('onAppLifecyclePaused flushes pending text immediately', () async {
      final now = DateTime(2026, 12, 2, 21, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      controller.onNoteChanged('临时笔记');
      await controller.onAppLifecyclePaused();

      final reloadedRepo = DayPulseRepository(store);
      await reloadedRepo.load();
      expect(reloadedRepo.recordFor('2026-12-02').note, equals('临时笔记'));

      controller.dispose();
    });
  });

  group('PRD T12 & T13: Punch, backfill, clear, and 3s undo', () {
    test('T12: punching empty today card writes current time and undo restores null', () async {
      final now = DateTime(2026, 12, 1, 8, 55);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
        undoWindowDuration: const Duration(milliseconds: 200),
      );
      await controller.init();

      final tap = await controller.handleCardTap(TimeNode.arriveWork);
      expect(tap.outcome, equals(CardTapOutcome.punchedNow));
      expect(tap.recordedTime, equals('08:55'));
      expect(controller.currentRecord.arriveWork, equals('08:55'));
      expect(controller.hasPendingUndo, isTrue);

      // Tapping a filled card returns hint instead of overwriting.
      final secondTap = await controller.handleCardTap(TimeNode.arriveWork);
      expect(secondTap.outcome, equals(CardTapOutcome.alreadyFilledHint));

      final undone = await controller.undoLastNodeAction();
      expect(undone, isTrue);
      expect(controller.currentRecord.arriveWork, isNull);
      expect(repo.records.containsKey('2026-12-01'), isFalse);

      // Clearing a node can also be undone; after window expires, undo returns false.
      await controller.setNodeTime(TimeNode.leaveHome, '07:50');
      expect(await controller.clearNodeTime(TimeNode.leaveHome), isTrue);
      expect(controller.currentRecord.leaveHome, isNull);
      expect(await controller.undoLastNodeAction(), isTrue);
      expect(controller.currentRecord.leaveHome, equals('07:50'));

      await controller.clearNodeTime(TimeNode.leaveHome);
      await Future<void>.delayed(const Duration(milliseconds: 260));
      expect(controller.hasPendingUndo, isFalse);
      expect(await controller.undoLastNodeAction(), isFalse);

      controller.dispose();
    });

    test('T13: tapping empty node on past day requests time picker and blocks future dates', () async {
      final now = DateTime(2026, 12, 2, 10, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      expect(await controller.selectDate('2026-12-03'), isFalse);
      expect(await controller.goNextDay(), isFalse);

      expect(await controller.goPreviousDay(), isTrue);
      expect(controller.selectedDateKey, equals('2026-12-01'));
      expect(controller.canGoNextDay, isTrue);

      final tap = await controller.handleCardTap(TimeNode.arriveHome);
      expect(tap.outcome, equals(CardTapOutcome.openTimePickerForBackfill));
      expect(controller.currentRecord.arriveHome, isNull);

      await controller.setNodeTime(TimeNode.arriveHome, '19:40');
      expect(controller.currentRecord.arriveHome, equals('19:40'));

      controller.dispose();
    });
  });

  group('PRD T14 & F-H12: Persisted self-study timer & >6h resolution', () {
    test('T14: survives simulated process kill and adds floored minutes to start date', () async {
      var now = DateTime(2026, 12, 1, 23, 40, 0);
      final store = InMemoryAppStore();

      final controller1 = TodayController(
        repository: DayPulseRepository(store),
        nowProvider: () => now,
      );
      await controller1.init();
      await controller1.setStudyMinutes(15);
      await controller1.startStudyTimer();
      expect(controller1.isStudyTimerRunning, isTrue);
      controller1.dispose();

      // Simulate cold restart 40m45s later (crossed midnight into 2026-12-02).
      now = DateTime(2026, 12, 2, 0, 20, 45);
      final controller2 = TodayController(
        repository: DayPulseRepository(store),
        nowProvider: () => now,
      );
      await controller2.init();
      expect(controller2.selectedDateKey, equals('2026-12-02'));
      expect(controller2.isStudyTimerRunning, isTrue);
      expect(controller2.activeStudyElapsedMinutes, equals(40));
      expect(controller2.isStudyTimerOverLimit, isFalse);

      // Switching date does not disrupt active timer.
      await controller2.goPreviousDay();
      expect(controller2.isStudyTimerRunning, isTrue);

      final stopResult = await controller2.stopStudyTimer();
      expect(stopResult.stopped, isTrue);
      expect(stopResult.dateKey, equals('2026-12-01'));
      expect(stopResult.addedMinutes, equals(40));
      expect(stopResult.totalMinutes, equals(55));
      expect(controller2.isStudyTimerRunning, isFalse);
      expect(controller2.currentRecord.studyMinutes, equals(55));

      controller2.dispose();
    });

    test('triggers >6h check and handles actual / manual / discard paths', () async {
      var now = DateTime(2026, 12, 1, 20, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await controller.startStudyTimer();
      now = DateTime(2026, 12, 2, 2, 5); // 6h05m
      expect(controller.isStudyTimerOverLimit, isTrue);
      expect(controller.activeStudyElapsedMinutes, equals(365));

      // Manual resolution
      final manualRes = await controller.resolveStudyTimerWithManualMinutes(90);
      expect(manualRes.stopped, isTrue);
      expect(manualRes.addedMinutes, equals(90));
      expect(repo.recordFor('2026-12-01').studyMinutes, equals(90));
      expect(controller.isStudyTimerRunning, isFalse);

      // Discard resolution
      await controller.startStudyTimer();
      now = DateTime(2026, 12, 2, 9, 0);
      expect(controller.isStudyTimerOverLimit, isTrue);
      await controller.discardStudyTimer();
      expect(controller.isStudyTimerRunning, isFalse);
      expect(repo.recordFor('2026-12-02').studyMinutes, isNull);

      controller.dispose();
    });
  });

  group('Contextual closing section, rest/leave view, and restore safety', () {
    test('F-H08, F-H10, S02 Q5 closing expansion & rest/leave rules', () async {
      final now = DateTime(2026, 12, 6, 10, 0); // Sunday (rest)
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-04',
          note: '历史补录',
        ),
      );

      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      // Sunday empty -> rest view, closing expanded, main button studyTimer
      expect(controller.isRestOrLeaveView, isTrue);
      expect(controller.isClosingExpanded, isTrue);
      expect(
        controller.mainButtonRecommendation,
        equals(const MainButtonRecommendation.studyTimer()),
      );

      // Switch dayType to work -> cards show, closing collapses, main button punchNode
      await controller.setDayType(DayType.work);
      expect(controller.isRestOrLeaveView, isFalse);
      expect(controller.isClosingExpanded, isFalse);
      expect(
        controller.mainButtonRecommendation,
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveHome)),
      );

      // Punch arriveHome -> auto-expands closing; manual collapse persists for that day
      await controller.setNodeTime(TimeNode.arriveHome, '19:30');
      expect(controller.isClosingExpanded, isTrue);
      controller.toggleClosingExpanded();
      expect(controller.isClosingExpanded, isFalse);

      // Past day with closing content expands automatically; blank past day stays collapsed
      await controller.selectDate('2026-12-04');
      expect(controller.isClosingExpanded, isTrue);
      await controller.selectDate('2026-12-03');
      expect(controller.isClosingExpanded, isFalse);

      controller.dispose();
    });

    test('applyRestore & rollbackRestore cancel pending debounce without polluting restored data', () async {
      final now = DateTime(2026, 12, 2, 18, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
        textDebounceDuration: const Duration(milliseconds: 120),
      );
      await controller.init();

      await controller.setNodeTime(TimeNode.arriveWork, '09:00');
      controller.onNoteChanged('恢复前未落盘草稿');

      final backup = parseAndValidateBackupJson(
        encodeBackupJson(
          settings: const Settings.defaults(),
          records: {
            '2026-12-02': const DayRecord(
              date: '2026-12-02',
              arriveWork: '08:50',
              note: '备份内容',
            ),
          },
          exportedAt: now,
        ),
      );

      await controller.applyRestore(backup);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      expect(controller.currentRecord.note, equals('备份内容'));
      expect(controller.canRollbackRestore, isTrue);

      expect(await controller.rollbackRestore(), isTrue);
      expect(controller.currentRecord.arriveWork, equals('09:00'));
      expect(controller.currentRecord.note, isEmpty);
      expect(controller.canRollbackRestore, isFalse);

      controller.dispose();
    });
  });

  group('F-H13 incomplete days jump & V2 settings update (T17, §4.5)', () {
    test('T17: jumps cleanly to incomplete days, flushes pending text, and updates on backfill', () async {
      final now = DateTime(2026, 12, 4, 10, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-01',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '18:00',
          arriveHome: '19:00',
        ),
      );
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-02',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '18:00',
        ),
      );

      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      // Past incomplete workdays since startDate 2026-12-01: 12-03 (empty) and 12-02 (missing arriveHome)
      expect(controller.incompleteDateKeys, equals(['2026-12-03', '2026-12-02']));
      expect(controller.incompleteDaysCount, equals(2));

      // Unsaved note on 2026-12-04 must flush cleanly before jumping.
      controller.onNoteChanged('今天先记一行');
      final jumped1 = await controller.jumpToLatestIncompleteDay();
      expect(jumped1, equals('2026-12-03'));
      expect(controller.selectedDateKey, equals('2026-12-03'));
      expect(repo.recordFor('2026-12-04').note, equals('今天先记一行'));
      expect(controller.currentRecord.note, isEmpty);

      // Tapping again while viewing an incomplete day cycles to the next one.
      final jumped2 = await controller.jumpToLatestIncompleteDay();
      expect(jumped2, equals('2026-12-02'));
      expect(controller.selectedDateKey, equals('2026-12-02'));

      // Completing 12-02 removes it from incompleteDateKeys.
      await controller.setNodeTime(TimeNode.arriveHome, '19:10');
      expect(controller.incompleteDateKeys, equals(['2026-12-03']));

      controller.dispose();
    });

    test('updateSettings flushes pending text, persists settings, and recalculates metrics', () async {
      final now = DateTime(2026, 12, 1, 18, 30);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await controller.setNodeTime(TimeNode.arriveWork, '09:00');
      await controller.setNodeTime(TimeNode.leaveWork, '18:00');
      expect(controller.currentMetrics.overtimeMinutes, equals(0));

      controller.onKeywordsChanged('配置');
      await controller.updateSettings(
        controller.settings.copyWith(
          workEnd: '17:30',
          lateAlertDays: 2,
        ),
      );

      expect(controller.currentMetrics.overtimeMinutes, equals(30));
      expect(controller.settings.lateAlertDays, equals(2));
      expect(repo.recordFor('2026-12-01').keywords, equals('配置'));

      final reloaded = DayPulseRepository(store);
      await reloaded.load();
      expect(reloaded.settings.workEnd, equals('17:30'));
      expect(reloaded.settings.lateAlertDays, equals(2));

      controller.dispose();
    });
  });
}
