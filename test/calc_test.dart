import 'package:day_pulse/logic/calc.dart';
import 'package:day_pulse/models/day_record.dart';
import 'package:day_pulse/models/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const settings = Settings.defaults();

  group('Time helpers & formatting', () {
    test('adjMin handles after-midnight only for leaveWork & arriveHome', () {
      expect(adjMin(TimeNode.leaveWork, '00:40'), equals(1480));
      expect(adjMin(TimeNode.arriveHome, '04:59'), equals(1739));
      expect(adjMin(TimeNode.arriveHome, '05:00'), equals(300));
      expect(adjMin(TimeNode.leaveHome, '00:40'), equals(40));

      expect(showsPlusOne(TimeNode.arriveHome, '00:40'), isTrue);
      expect(showsPlusOne(TimeNode.leaveWork, '00:15'), isTrue);
      expect(showsPlusOne(TimeNode.leaveHome, '00:40'), isFalse);
      expect(showsPlusOne(TimeNode.arriveHome, null), isFalse);

      expect(formatDuration(null), equals('--'));
      expect(formatDuration(0), equals('0m'));
      expect(formatDuration(50), equals('50m'));
      expect(formatDuration(112), equals('1h52m'));
      expect(formatDuration(484), equals('8h04m'));
      expect(formatDuration(435), equals('7h15m'));
    });
  });

  group('PRD §3.4 & §13 calculations (T1–T7, T18)', () {
    test('T1: Saturday half-day 09:00–12:40 with empty lunch', () {
      const record = DayRecord(
        date: '2026-12-05', // Saturday
        arriveWork: '09:00',
        leaveWork: '12:40',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(metrics.onSiteMinutes, equals(220));
      expect(metrics.lunchDeductionMinutes, equals(55));
      expect(metrics.showLunchEstimateBadge, isTrue);
      expect(metrics.netWorkMinutes, equals(165));
      expect(formatDuration(metrics.netWorkMinutes), equals('2h45m'));
      expect(metrics.overtimeMinutes, equals(0));
      expect(metrics.isHalfDayLateLeave, isTrue);
      expect(metrics.isSaturdayLateLeave, isTrue);
      expect(metrics.isWorkdayLateLeave, isFalse);
    });

    test('T2: Workday 09:00–18:00 with empty lunch', () {
      const record = DayRecord(
        date: '2026-12-01', // Tuesday
        arriveWork: '09:00',
        leaveWork: '18:00',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(metrics.onSiteMinutes, equals(540));
      expect(formatDuration(metrics.onSiteMinutes), equals('9h00m'));
      expect(metrics.lunchDeductionMinutes, equals(105));
      expect(metrics.showLunchEstimateBadge, isTrue);
      expect(metrics.netWorkMinutes, equals(435));
      expect(formatDuration(metrics.netWorkMinutes), equals('7h15m'));
      expect(metrics.overtimeMinutes, equals(0));
    });

    test('T3: Workday with only lunchStart or only lunchEnd marks incomplete', () {
      const onlyStart = DayRecord(
        date: '2026-12-01',
        arriveWork: '09:00',
        lunchStart: '11:50',
        leaveWork: '18:00',
      );
      final m1 = calculateDayMetrics(onlyStart, settings);
      expect(m1.lunchIncomplete, isTrue);
      expect(m1.lunchEstimated, isTrue);
      expect(m1.lunchDeductionMinutes, equals(105));
      expect(m1.showLunchEstimateBadge, isTrue);

      const onlyEnd = DayRecord(
        date: '2026-12-01',
        arriveWork: '09:00',
        lunchEnd: '13:20',
        leaveWork: '18:00',
      );
      final m2 = calculateDayMetrics(onlyEnd, settings);
      expect(m2.lunchIncomplete, isTrue);
      expect(m2.lunchEstimated, isTrue);
      expect(m2.lunchDeductionMinutes, equals(105));
    });

    test('T4: Workday 08:55–20:40 with empty lunch counts overtime & late threshold', () {
      const record = DayRecord(
        date: '2026-12-01',
        arriveWork: '08:55',
        leaveWork: '20:40',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(metrics.onSiteMinutes, equals(705));
      expect(metrics.netWorkMinutes, equals(600));
      expect(formatDuration(metrics.netWorkMinutes), equals('10h00m'));
      expect(metrics.overtimeMinutes, equals(160));
      expect(formatDuration(metrics.overtimeMinutes), equals('2h40m'));
      expect(metrics.isWorkdayLateLeave, isTrue);
    });

    test('T5: Saturday half-day 09:00–17:00 calculates 3h30m overtime without changing dayType', () {
      const record = DayRecord(
        date: '2026-12-05', // Saturday
        arriveWork: '09:00',
        leaveWork: '17:00',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(metrics.onSiteMinutes, equals(480));
      expect(metrics.lunchDeductionMinutes, equals(105));
      expect(metrics.netWorkMinutes, equals(375));
      expect(formatDuration(metrics.netWorkMinutes), equals('6h15m'));
      expect(metrics.overtimeMinutes, equals(210));
      expect(formatDuration(metrics.overtimeMinutes), equals('3h30m'));
    });

    test('T6: After-midnight leaveWork & arriveHome handle +1 and commutes', () {
      const record = DayRecord(
        date: '2026-12-01',
        leaveWork: '23:50',
        arriveHome: '00:40',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(showsPlusOne(TimeNode.leaveWork, record.leaveWork), isFalse);
      expect(showsPlusOne(TimeNode.arriveHome, record.arriveHome), isTrue);
      expect(metrics.morningCommuteMinutes, isNull);
      expect(metrics.eveningCommuteMinutes, equals(50));
      expect(metrics.commuteMinutes, equals(50));

      const bothAfterMidnight = DayRecord(
        date: '2026-12-01',
        leaveHome: '08:00',
        arriveWork: '09:00',
        leaveWork: '00:30',
        arriveHome: '01:10',
      );
      final m2 = calculateDayMetrics(bothAfterMidnight, settings);
      expect(showsPlusOne(TimeNode.leaveWork, '00:30'), isTrue);
      expect(showsPlusOne(TimeNode.arriveHome, '01:10'), isTrue);
      expect(m2.morningCommuteMinutes, equals(60));
      expect(m2.eveningCommuteMinutes, equals(40));
      expect(m2.commuteMinutes, equals(100));
      expect(m2.onSiteMinutes, equals(930)); // 09:00 -> 24:30
      expect(m2.awayFromHomeMinutes, equals(1030)); // 08:00 -> 25:10
    });

    test('T7: Out-of-order nodes flag the later card orange and return null durations', () {
      const record = DayRecord(
        date: '2026-12-01',
        leaveHome: '09:10',
        arriveWork: '08:50',
      );
      final metrics = calculateDayMetrics(record, settings);
      expect(metrics.orderWarningNodes, equals({TimeNode.arriveWork}));
      expect(metrics.morningCommuteMinutes, isNull);
      expect(metrics.commuteMinutes, isNull);
      expect(formatDuration(metrics.commuteMinutes), equals('--'));

      const badLunchAndLeave = DayRecord(
        date: '2026-12-01',
        arriveWork: '09:00',
        lunchStart: '13:00',
        lunchEnd: '12:00',
        leaveWork: '08:30',
      );
      final m2 = calculateDayMetrics(badLunchAndLeave, settings);
      expect(
        m2.orderWarningNodes,
        equals({TimeNode.lunchEnd, TimeNode.leaveWork}),
      );
      expect(m2.onSiteMinutes, isNull);
      expect(m2.netWorkMinutes, isNull);
    });

    test('PRD §3.4 remaining examples & explicit lunch', () {
      // Saturday 09:00–11:50 -> lunch 5m (est), net 2h45m, overtime 0
      const satShort = DayRecord(
        date: '2026-12-05',
        arriveWork: '09:00',
        leaveWork: '11:50',
      );
      final mSat = calculateDayMetrics(satShort, settings);
      expect(mSat.lunchDeductionMinutes, equals(5));
      expect(mSat.showLunchEstimateBadge, isTrue);
      expect(mSat.netWorkMinutes, equals(165));
      expect(mSat.overtimeMinutes, equals(0));

      // Afternoon arrival 14:00–18:30 -> lunch 0, no estimate badge, net 4h30m, ot 30m
      const afternoon = DayRecord(
        date: '2026-12-01',
        arriveWork: '14:00',
        leaveWork: '18:30',
      );
      final mAf = calculateDayMetrics(afternoon, settings);
      expect(mAf.lunchDeductionMinutes, equals(0));
      expect(mAf.showLunchEstimateBadge, isFalse);
      expect(mAf.netWorkMinutes, equals(270));
      expect(mAf.overtimeMinutes, equals(30));

      // Explicit lunch 12:00–13:00
      const explicitLunch = DayRecord(
        date: '2026-12-01',
        arriveWork: '09:00',
        lunchStart: '12:00',
        lunchEnd: '13:00',
        leaveWork: '18:00',
      );
      final mExp = calculateDayMetrics(explicitLunch, settings);
      expect(mExp.lunchEstimated, isFalse);
      expect(mExp.showLunchEstimateBadge, isFalse);
      expect(mExp.lunchDeductionMinutes, equals(60));
      expect(mExp.netWorkMinutes, equals(480));
    });

    test('T18: Sunday rest or leave day counts full netWorkMinutes as overtime', () {
      const sunday = DayRecord(
        date: '2026-12-06', // Sunday
        arriveWork: '10:00',
        leaveWork: '15:00',
      );
      final mSun = calculateDayMetrics(sunday, settings);
      expect(mSun.onSiteMinutes, equals(300));
      expect(mSun.lunchDeductionMinutes, equals(105));
      expect(mSun.netWorkMinutes, equals(195));
      expect(formatDuration(mSun.netWorkMinutes), equals('3h15m'));
      expect(mSun.overtimeMinutes, equals(195));
      expect(formatDuration(mSun.overtimeMinutes), equals('3h15m'));

      const leaveDay = DayRecord(
        date: '2026-12-01',
        dayType: DayType.leave,
        arriveWork: '14:00',
        leaveWork: '16:00',
      );
      final mLeave = calculateDayMetrics(leaveDay, settings);
      expect(mLeave.netWorkMinutes, equals(120));
      expect(mLeave.overtimeMinutes, equals(120));
    });
  });

  group('Main button anti-stuck recommendation (T10, T11, F-H05)', () {
    test('T10: skips lunch window outside 11:15–14:00 and on half-days', () {
      const arrived = DayRecord(
        date: '2026-12-01',
        leaveHome: '08:00',
        arriveWork: '09:00',
      );

      expect(
        recommendMainAction(
          record: arrived,
          settings: settings,
          now: DateTime(2026, 12, 1, 15, 0),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );

      expect(
        recommendMainAction(
          record: arrived,
          settings: settings,
          now: DateTime(2026, 12, 1, 11, 14),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );
      expect(
        recommendMainAction(
          record: arrived,
          settings: settings,
          now: DateTime(2026, 12, 1, 11, 15),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.lunchStart)),
      );
      expect(
        recommendMainAction(
          record: arrived,
          settings: settings,
          now: DateTime(2026, 12, 1, 14, 0),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.lunchStart)),
      );
      expect(
        recommendMainAction(
          record: arrived,
          settings: settings,
          now: DateTime(2026, 12, 1, 14, 1),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );

      // Saturday half-day never recommends lunch
      const satArrived = DayRecord(
        date: '2026-12-05',
        arriveWork: '09:00',
      );
      expect(
        recommendMainAction(
          record: satArrived,
          settings: settings,
          now: DateTime(2026, 12, 5, 12, 0),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );
    });

    test('T11: skips lunchEnd after lunchStart + 3h to prevent getting stuck', () {
      const withLunchStart = DayRecord(
        date: '2026-12-01',
        arriveWork: '09:00',
        lunchStart: '11:45',
      );

      expect(
        recommendMainAction(
          record: withLunchStart,
          settings: settings,
          now: DateTime(2026, 12, 1, 14, 44),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.lunchEnd)),
      );
      expect(
        recommendMainAction(
          record: withLunchStart,
          settings: settings,
          now: DateTime(2026, 12, 1, 14, 45),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );
      expect(
        recommendMainAction(
          record: withLunchStart,
          settings: settings,
          now: DateTime(2026, 12, 1, 15, 0),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.punchNode(TimeNode.leaveWork)),
      );
    });

    test('handles non-today, rest/leave, and arrivedHome transitions', () {
      expect(
        recommendMainAction(
          record: DayRecord.empty('2026-12-01'),
          settings: settings,
          now: DateTime(2026, 12, 2, 9, 0),
          isToday: false,
        ),
        equals(const MainButtonRecommendation.hidden()),
      );

      expect(
        recommendMainAction(
          record: DayRecord.empty('2026-12-06'), // Sunday
          settings: settings,
          now: DateTime(2026, 12, 6, 10, 0),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.studyTimer()),
      );

      expect(
        recommendMainAction(
          record: const DayRecord(
            date: '2026-12-01',
            arriveHome: '19:40',
          ),
          settings: settings,
          now: DateTime(2026, 12, 1, 19, 45),
          isToday: true,
        ),
        equals(const MainButtonRecommendation.studyTimer()),
      );
    });
  });

  group('Incomplete days rule (PRD §3.5 Q20)', () {
    test('checks past 7 days >= startDate excluding today, rest, leave, and lunch', () {
      final records = <String, DayRecord>{
        '2026-12-01': const DayRecord(
          date: '2026-12-01',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '18:00',
          arriveHome: '19:00',
        ),
        '2026-12-02': const DayRecord(
          date: '2026-12-02',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '18:00',
          // Missing arriveHome -> incomplete
        ),
        '2026-12-03': const DayRecord(
          date: '2026-12-03',
          dayType: DayType.leave,
        ),
      };

      final incomplete = findIncompleteDateKeys(
        records: records,
        todayKey: '2026-12-07', // Monday; past 7 days = 12-06..11-30
        settings: settings, // startDate 2026-12-01
      );

      // 12-06 Sun (rest) -> skipped
      // 12-05 Sat (half, empty) -> incomplete
      // 12-04 Fri (work, empty) -> incomplete
      // 12-03 Thu (leave) -> skipped
      // 12-02 Wed (missing arriveHome) -> incomplete
      // 12-01 Tue (complete without lunch) -> complete
      // 11-30 Mon (< startDate) -> skipped
      expect(incomplete, equals(['2026-12-05', '2026-12-04', '2026-12-02']));
    });
  });

  group('Natural week slicing & StatsPeriod navigation (PRD §3.5, §4.3)', () {
    test('weekStartMonday, weekEndSunday, and weekNumberForDate follow PRD Q29', () {
      // startDate = 2026-12-01 (Tuesday) -> Week 1 is 2026-11-30 .. 2026-12-06
      expect(
        formatDateKey(weekStartMonday(DateTime(2026, 12, 1))),
        equals('2026-11-30'),
      );
      expect(
        formatDateKey(weekEndSunday(DateTime(2026, 12, 1))),
        equals('2026-12-06'),
      );
      expect(weekNumberForDate('2026-11-30', '2026-12-01'), equals(1));
      expect(weekNumberForDate('2026-12-06', '2026-12-01'), equals(1));
      expect(weekNumberForDate('2026-12-07', '2026-12-01'), equals(2));
      expect(weekNumberForDate('2026-11-29', '2026-12-01'), isNull);
    });

    test('StatsPeriod supports paging past weeks/months and blocks entering future', () {
      const todayKey = '2026-12-10'; // Thursday of Week 2

      final week = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: todayKey,
        settings: settings,
      );
      expect(week.startDateKey, equals('2026-12-07'));
      expect(week.endDateKey, equals('2026-12-13'));
      expect(week.weekNumber, equals(2));
      expect(week.displayLabel, equals('第2周 (12-07~12-13)'));
      expect(week.canGoPrevious, isTrue);
      expect(week.canGoNext, isFalse);
      // Calling next at current week stays on current week.
      expect(week.next(todayKey: todayKey, settings: settings), equals(week));

      final prevWeek = week.previous(todayKey: todayKey, settings: settings);
      expect(prevWeek.startDateKey, equals('2026-11-30'));
      expect(prevWeek.endDateKey, equals('2026-12-06'));
      expect(prevWeek.weekNumber, equals(1));
      expect(prevWeek.displayLabel, equals('第1周 (11-30~12-06)'));
      expect(prevWeek.canGoNext, isTrue);

      final preStartWeek = prevWeek.previous(todayKey: todayKey, settings: settings);
      expect(preStartWeek.startDateKey, equals('2026-11-23'));
      expect(preStartWeek.endDateKey, equals('2026-11-29'));
      expect(preStartWeek.weekNumber, isNull);
      expect(preStartWeek.displayLabel, equals('11-23~11-29'));
      expect(
        preStartWeek.next(todayKey: todayKey, settings: settings),
        equals(prevWeek),
      );

      final month = StatsPeriod.initial(
        kind: StatsRangeKind.thisMonth,
        todayKey: todayKey,
        settings: settings,
      );
      expect(month.displayLabel, equals('2026-12'));
      expect(month.startDateKey, equals('2026-12-01'));
      expect(month.endDateKey, equals('2026-12-31'));
      expect(month.canGoNext, isFalse);
      expect(month.next(todayKey: todayKey, settings: settings), equals(month));

      final prevMonth = month.previous(todayKey: todayKey, settings: settings);
      expect(prevMonth.displayLabel, equals('2026-11'));
      expect(prevMonth.startDateKey, equals('2026-11-01'));
      expect(prevMonth.endDateKey, equals('2026-11-30'));
      expect(prevMonth.canGoNext, isTrue);

      final last7 = StatsPeriod.initial(
        kind: StatsRangeKind.last7Days,
        todayKey: todayKey,
        settings: settings,
      );
      expect(last7.startDateKey, equals('2026-12-04'));
      expect(last7.endDateKey, equals('2026-12-10'));
      expect(last7.canGoPrevious, isFalse);
      expect(last7.canGoNext, isFalse);

      final all = StatsPeriod.initial(
        kind: StatsRangeKind.all,
        todayKey: todayKey,
        settings: settings,
      );
      expect(all.containsDateKey('2020-01-01'), isTrue);
      expect(all.canGoPrevious, isFalse);
      expect(all.canGoNext, isFalse);
    });
  });

  group('Statistics aggregation & alerts (PRD §3.5 & §4.3)', () {
    test('extractUniqueKeywords splits delimiters and keeps first-seen order', () {
      expect(
        extractUniqueKeywords([
          '脚本, 自动化、串口;测试；脚本　回归',
          '自动化 定位 分析',
        ]),
        equals(['脚本', '自动化', '串口', '测试', '回归', '定位', '分析']),
      );
    });

    test('computes headlines, attendance vs leave, Saturday list, and monthly weeklyRollups', () {
      final records = <String, DayRecord>{
        // Week 1: Tue 12-01 (core, late, study 40)
        '2026-12-01': const DayRecord(
          date: '2026-12-01',
          leaveHome: '08:00',
          arriveWork: '09:00', // morning 60m
          leaveWork: '20:40', // net 10h00m (600m), ot 2h40m (160m), late
          arriveHome: '21:30', // evening 50m -> commute 110m
          taskTag: TaskTag.core,
          studyMinutes: 40,
          keywords: '脚本, 串口',
        ),
        // Week 1: Wed 12-02 (pure leave day, no punch/note/study -> leaveCount only)
        '2026-12-02': const DayRecord(
          date: '2026-12-02',
          dayType: DayType.leave,
        ),
        // Week 1: Sat 12-05 (mixed, half-day late 12:40 -> ot 0, flagged late)
        '2026-12-05': const DayRecord(
          date: '2026-12-05',
          leaveHome: '08:10',
          arriveWork: '09:00', // morning 50m (no evening commute)
          leaveWork: '12:40', // net 165m, ot 0, halfDayLate
          taskTag: TaskTag.mixed,
          keywords: '串口、用例',
        ),
        // Week 1: Sun 12-06 (rest day with study only -> restCount, NOT attendance)
        '2026-12-06': const DayRecord(
          date: '2026-12-06',
          studyMinutes: 50,
        ),
        // Week 2: Mon 12-07 (routine, no study -> denominator for study & coreRatio)
        '2026-12-07': const DayRecord(
          date: '2026-12-07',
          arriveWork: '09:00',
          leaveWork: '18:00', // net 435m, ot 0
          taskTag: TaskTag.routine,
        ),
        // Week 2: Tue 12-08 (none tag, only note -> untaggedDays, no netWork)
        '2026-12-08': const DayRecord(
          date: '2026-12-08',
          note: '整理笔记',
        ),
      };

      final monthPeriod = StatsPeriod.initial(
        kind: StatsRangeKind.thisMonth,
        todayKey: '2026-12-10',
        settings: settings,
      );
      final summary = calculateStatsSummary(
        records: records,
        settings: settings,
        period: monthPeriod,
        todayKey: '2026-12-10',
        lastBackupAt: '2026-12-08T10:00:00+08:00',
      );

      // Attendance: 12-01, 12-05, 12-07 = 3 (12-06 study-only excluded; 12-02 leave excluded)
      expect(summary.attendanceDays, equals(3));
      // Recorded activity: 12-01, 12-05, 12-06, 12-07, 12-08 = 5 (12-02 pure leave excluded)
      expect(summary.recordedDaysCount, equals(5));
      expect(summary.workdayCount, equals(3));
      expect(summary.halfDayCount, equals(1));
      expect(summary.restCount, equals(1));
      expect(summary.leaveCount, equals(1));
      expect(summary.dailyRows.length, equals(6));

      // Totals & weekly averages across 2 natural weeks with netWork
      expect(summary.activeNetWorkWeekCount, equals(2));
      expect(summary.totalNetWorkMinutes, equals(595 + 165 + 435)); // 1195
      expect(summary.weeklyAvgNetWorkMinutes, equals(598));
      expect(summary.totalOvertimeMinutes, equals(160));
      expect(summary.weeklyAvgOvertimeMinutes, equals(80));
      expect(summary.workdayOvertimeDays, equals(1));
      expect(summary.weekendOrRestOvertimeDays, equals(0));

      // Commute: 12-01 (110m, m60, e50) and 12-05 (50m, m50, e=null)
      expect(summary.avgCommuteMinutes, equals(80));
      expect(summary.avgMorningCommuteMinutes, equals(55));
      expect(summary.avgEveningCommuteMinutes, equals(50));

      // Study: 40 + 50 = 90 across 5 recordedDaysCount -> 18m
      expect(summary.totalStudyMinutes, equals(90));
      expect(summary.studyRecordedDays, equals(2));
      expect(summary.avgStudyMinutes, equals(18));

      // Core ratio: core=1, routine=1, mixed=1, none=2 -> 1/3
      expect(summary.coreRatio, closeTo(1 / 3, 1e-9));
      expect(formatCoreRatio(summary.coreRatio), equals('33%'));
      expect(summary.untaggedDays, equals(2));

      // Saturday entry
      expect(summary.saturdayEntries.length, equals(1));
      expect(summary.saturdayEntries.first.date, equals('2026-12-05'));
      expect(summary.saturdayEntries.first.isLateLeave, isTrue);

      // Alerts: 1 late day (<3 -> warning), backup 2 days ago (<7 -> no backup alert)
      expect(summary.daysSinceLastBackup, equals(2));
      expect(
        summary.alerts,
        equals([
          const StatsAlert(
            severity: StatsAlertSeverity.warning,
            message: '20:30 后离岗 1 天',
          ),
        ]),
      );

      // Monthly weekly rollups clipped to December
      expect(summary.weeklyRollups.length, equals(2));
      expect(summary.weeklyRollups[0].weekNumber, equals(1));
      expect(summary.weeklyRollups[0].attendanceDays, equals(2));
      expect(summary.weeklyRollups[0].totalNetWorkMinutes, equals(760));
      expect(summary.weeklyRollups[1].weekNumber, equals(2));
      expect(summary.weeklyRollups[1].attendanceDays, equals(1));
      expect(summary.weeklyRollups[1].totalNetWorkMinutes, equals(435));
    });

    test('triggers danger late alert at threshold and backup alert accurately', () {
      final records = <String, DayRecord>{
        '2026-12-01': const DayRecord(
          date: '2026-12-01',
          arriveWork: '09:00',
          leaveWork: '20:35',
        ),
        '2026-12-02': const DayRecord(
          date: '2026-12-02',
          arriveWork: '09:00',
          leaveWork: '21:00',
        ),
        '2026-12-03': const DayRecord(
          date: '2026-12-03',
          arriveWork: '09:00',
          leaveWork: '00:10', // +1 after midnight -> definitely late
        ),
      };

      final week = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: '2026-12-04',
        settings: settings,
      );

      // Unbacked up, only 3 recorded days and 3-day span (<7) -> NO backup alert yet
      final freshNoBackup = calculateStatsSummary(
        records: records,
        settings: settings,
        period: week,
        todayKey: '2026-12-04',
        lastBackupAt: null,
      );
      expect(freshNoBackup.daysSinceLastBackup, isNull);
      expect(
        freshNoBackup.alerts,
        equals([
          const StatsAlert(
            severity: StatsAlertSeverity.danger,
            message: '20:30 后离岗 3 天',
          ),
        ]),
      );

      // Unbacked up with earliest record >= 7 days ago -> triggers 尚未备份 alert
      final overdueNoBackup = calculateStatsSummary(
        records: records,
        settings: settings,
        period: StatsPeriod.initial(
          kind: StatsRangeKind.thisWeek,
          todayKey: '2026-12-08',
          settings: settings,
        ),
        todayKey: '2026-12-08',
        lastBackupAt: null,
      );
      expect(
        overdueNoBackup.alerts,
        equals([
          const StatsAlert(
            severity: StatsAlertSeverity.warning,
            message: '尚未备份',
          ),
        ]),
      );

      // Backed up 7 days ago -> triggers 距上次备份 7 天 (also coexists with late alert in Week 1)
      final staleBackup = calculateStatsSummary(
        records: records,
        settings: settings,
        period: StatsPeriod.initial(
          kind: StatsRangeKind.thisWeek,
          todayKey: '2026-12-08',
          settings: settings,
        ),
        todayKey: '2026-12-08',
        lastBackupAt: '2026-12-01T21:00:00+08:00',
      );
      expect(staleBackup.daysSinceLastBackup, equals(7));
      expect(
        staleBackup.alerts,
        equals([
          const StatsAlert(
            severity: StatsAlertSeverity.warning,
            message: '距上次备份 7 天',
          ),
        ]),
      );
    });
  });
}
