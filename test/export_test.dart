import 'package:day_pulse/logic/calc.dart';
import 'package:day_pulse/logic/export.dart';
import 'package:day_pulse/models/day_record.dart';
import 'package:day_pulse/models/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const settings = Settings.defaults();

  group('Weekly & Monthly Markdown exports (PRD §6.1–§6.3, T16)', () {
    test('T16: Week 1 weekly report starts at 2026-11-30 and counts actual records only', () {
      final records = <String, DayRecord>{
        // Outside Week 1 (belongs to Week 2) -> must NOT be included
        '2026-12-07': const DayRecord(
          date: '2026-12-07',
          arriveWork: '09:00',
          leaveWork: '18:00',
          keywords: '下周词',
        ),
        // Week 1 records
        '2026-12-01': const DayRecord(
          date: '2026-12-01',
          leaveHome: '07:52',
          arriveWork: '08:51',
          leaveWork: '18:40',
          arriveHome: '19:47',
          taskTag: TaskTag.core,
          studyMinutes: 40,
          note: '编写脚本|\n回归',
          keywords: '脚本, 自动化',
        ),
        '2026-12-05': const DayRecord(
          date: '2026-12-05',
          leaveHome: '08:20',
          arriveWork: '09:00',
          leaveWork: '13:10',
          arriveHome: '13:50',
          taskTag: TaskTag.mixed,
          keywords: '自动化、串口',
        ),
        '2026-12-06': const DayRecord(
          date: '2026-12-06',
          studyMinutes: 60,
          note: '复习',
        ),
      };

      final week1 = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: '2026-12-06',
        settings: settings,
      );

      final md = buildWeeklyReportMarkdown(
        records: records,
        settings: settings,
        weekPeriod: week1,
        todayKey: '2026-12-06',
      );

      expect(md, startsWith('# 第1周 2026-11-30 ~ 2026-12-06\n'));
      expect(md, contains('- 出勤：2 天（工作日 1 · 半天 1 · 休息 1 · 请假 0）'));
      expect(md, contains('周六 12-05 离岗 13:10（加班 0m）'));
      expect(md, contains('- 分类：核心 1 · 混合 1 · 常规 0 · 未定 1'));
      expect(md, contains('- 自学合计 1h40m（2 天有记录）'));
      expect(
        md,
        contains(
          '| 12-01 | 二 | 工作日 | 07:52 | 08:51 | 估105m | 18:40 | 19:47 | 2h06m | 8h04m | 40m | 核心 | 40m | 编写脚本\\| 回归 | 脚本, 自动化 |',
        ),
      );
      expect(md, contains('## 关键词汇总\n- 脚本、自动化、串口'));
      expect(md, isNot(contains('下周词')));
    });

    test('pre-Week-1 weekly report uses date range without 第0周 or negative week', () {
      final week0 = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: '2026-12-01',
        settings: settings,
      ).previous(todayKey: '2026-12-01', settings: settings);

      final md = buildWeeklyReportMarkdown(
        records: const <String, DayRecord>{},
        settings: settings,
        weekPeriod: week0,
        todayKey: '2026-12-01',
      );

      expect(md, startsWith('# 2026-11-23 ~ 2026-11-29\n'));
      expect(md, isNot(contains('第0周')));
      expect(md, isNot(contains('第-1周')));
      expect(md, contains('- 出勤：0 天（工作日 0 · 半天 0 · 休息 0 · 请假 0）'));
      expect(md, contains('- 净工时合计 -- · 在岗合计 -- · 离家合计 --'));
      expect(md, contains('- 本期暂无记录'));
      expect(md, contains('## 关键词汇总\n- 无'));
    });

    test('monthly summary includes weekly rollup and Saturday details without daily table', () {
      final records = <String, DayRecord>{
        '2026-12-01': const DayRecord(
          date: '2026-12-01',
          arriveWork: '09:00',
          leaveWork: '20:40',
          taskTag: TaskTag.core,
          studyMinutes: 30,
          keywords: '脚本',
        ),
        '2026-12-05': const DayRecord(
          date: '2026-12-05',
          arriveWork: '09:00',
          leaveWork: '12:40',
          taskTag: TaskTag.routine,
          keywords: '脚本, 用例',
        ),
        '2026-12-07': const DayRecord(
          date: '2026-12-07',
          arriveWork: '09:00',
          lunchStart: '12:00',
          lunchEnd: '13:00',
          leaveWork: '18:00',
          taskTag: TaskTag.core,
        ),
      };

      final dec = StatsPeriod.initial(
        kind: StatsRangeKind.thisMonth,
        todayKey: '2026-12-10',
        settings: settings,
      );

      final md = buildMonthlySummaryMarkdown(
        records: records,
        settings: settings,
        monthPeriod: dec,
        todayKey: '2026-12-10',
      );

      expect(md, startsWith('# 2026-12 月度汇总\n'));
      expect(md, contains('周均净工时'));
      expect(md, contains('核心占比 67%'));
      expect(md, contains('## 按周汇总\n| 第N周 | 出勤天数 | 净工时 | 加班 | 晚走天数 | 核心占比 | 自学 |'));
      expect(md, contains('| 第1周 | 2 天 | 12h40m | 2h40m | 1 天 | 50% | 30m |'));
      expect(md, contains('| 第2周 | 1 天 | 8h00m | 0m | 0 天 | 100% | 0m |'));
      expect(md, contains('## 周六明细\n- 12-05 离岗 12:40（加班 0m）（晚于 12:30）'));
      expect(md, contains('## 关键词汇总\n- 脚本、用例'));
      expect(md, isNot(contains('## 每日明细')));
    });

    test('daily Markdown table handles lunch states, +1 after midnight, and multi-year dates', () {
      const r1 = DayRecord(
        date: '2026-12-31',
        arriveWork: '09:00',
        lunchStart: '12:00',
        lunchEnd: '13:00',
        leaveWork: '00:20',
        arriveHome: '01:05',
        note: '跨年|收尾\r\n总结',
      );
      const r2 = DayRecord(
        date: '2027-01-02',
        arriveWork: '14:00',
        leaveWork: '18:00',
      );

      final table = buildDailyMarkdownTable([
        DailyStatRow(record: r1, metrics: calculateDayMetrics(r1, settings)),
        DailyStatRow(record: r2, metrics: calculateDayMetrics(r2, settings)),
      ]);

      expect(table, contains('| 2026-12-31 | 四 | 工作日 | - | 09:00 | 12:00-13:00 | 00:20+1 | 01:05+1 |'));
      expect(table, contains('跨年\\|收尾 总结'));
      expect(table, contains('| 2027-01-02 | 六 | 半天 | - | 14:00 | - | 18:00 | - |'));
    });
  });

  group('CSV export, RFC 4180 escaping, & C1 formula protection (PRD §6.4, T9)', () {
    test('T9 & C1: CSV includes UTF-8 BOM, CRLF, RFC 4180 quotes, and leading quote only in CSV', () {
      const records = <String, DayRecord>{
        '2026-12-01': DayRecord(
          date: '2026-12-01',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '18:40',
          arriveHome: '19:20',
          taskTag: TaskTag.core,
          studyMinutes: 45,
          note: '含逗号, "双引号"\n与换行',
          keywords: '-O2',
        ),
        '2026-12-02': DayRecord(
          date: '2026-12-02',
          arriveWork: '14:00',
          leaveWork: '18:00',
          note: '=SUM(A1:A2),+1',
          keywords: '@admin',
        ),
        '2026-12-03': DayRecord(
          date: '2026-12-03',
          arriveWork: '09:00',
          lunchStart: '12:00',
          lunchEnd: '13:00',
          leaveWork: '18:00',
          keywords: '+fix',
        ),
      };

      final week = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: '2026-12-03',
        settings: settings,
      );
      final summary = calculateStatsSummary(
        records: records,
        settings: settings,
        period: week,
        todayKey: '2026-12-03',
      );

      final csv = buildCsvExport(summary.dailyRows);
      expect(csv.startsWith('\uFEFF'), isTrue);
      expect(csv, contains('\r\n'));

      final body = csv.substring(1);
      final lines = body.split('\r\n');
      expect(
        lines[0],
        equals(
          '日期,星期,类型,出门,到岗,午休始,午休终,离岗,到家,通勤分钟,在岗分钟,午休扣除分钟,午休为估算,净工时分钟,加班分钟,离家分钟,分类,自学分钟,备注,关键词',
        ),
      );

      // Row 1 contains an embedded LF inside quoted note -> split carefully on record boundary
      expect(
        body,
        contains(
          '2026-12-01,周二,工作日,08:00,09:00,,,18:40,19:20,100,580,105,是,475,40,680,核心,45,"含逗号, ""双引号""\n与换行",\'-O2',
        ),
      );
      // Row 2 has leading = and @ guarded before RFC 4180 quoting; lunch omitted -> 是
      expect(
        body,
        contains(
          '2026-12-02,周三,工作日,,14:00,,,18:00,,,240,0,是,240,0,,未定,,"\'=SUM(A1:A2),+1",\'@admin',
        ),
      );
      // Row 3 has explicit lunch -> 否, and leading + guarded -> '+fix
      expect(
        body,
        contains(
          '2026-12-03,周四,工作日,,09:00,12:00,13:00,18:00,,,540,60,否,480,0,,未定,,,\'+fix',
        ),
      );

      // Verify Markdown & JSON do NOT apply CSV formula prefixing.
      final md = buildDailyMarkdownTable(summary.dailyRows);
      expect(md, contains('|-O2|'.replaceAll('|', ' | ').trim()));
      expect(md, contains('-O2'));
      expect(md, isNot(contains("'-O2")));
      expect(md, contains('=SUM(A1:A2),+1'));
      expect(md, isNot(contains("'=SUM")));

      final jsonStr = encodeBackupJson(
        settings: settings,
        records: records,
        exportedAt: DateTime(2026, 12, 2, 20, 0),
      );
      expect(jsonStr, contains('"-O2"'));
      expect(jsonStr, isNot(contains("'-O2")));
    });

    test('buildCsvFileName covers all 4 scope templates', () {
      final dummyRow = DailyStatRow(
        record: const DayRecord(date: '2026-12-01', arriveWork: '09:00'),
        metrics: DayMetrics(
          morningCommuteMinutes: null,
          eveningCommuteMinutes: null,
          commuteMinutes: null,
          onSiteMinutes: null,
          lunchDeductionMinutes: null,
          lunchEstimated: true,
          showLunchEstimateBadge: false,
          netWorkMinutes: null,
          overtimeMinutes: null,
          awayFromHomeMinutes: null,
          orderWarningNodes: const <TimeNode>{},
          lunchIncomplete: false,
          isWorkdayLateLeave: false,
          isHalfDayLateLeave: false,
          isSaturdayLateLeave: false,
        ),
      );
      final dummyRow2 = DailyStatRow(
        record: const DayRecord(date: '2026-12-08', arriveWork: '09:00'),
        metrics: dummyRow.metrics,
      );

      final week = StatsPeriod.initial(
        kind: StatsRangeKind.thisWeek,
        todayKey: '2026-12-02',
        settings: settings,
      );
      expect(
        buildCsvFileName(period: week, rows: [dummyRow]),
        equals('daypulse_20261130-20261206.csv'),
      );

      final last7 = StatsPeriod.initial(
        kind: StatsRangeKind.last7Days,
        todayKey: '2026-12-08',
        settings: settings,
      );
      expect(
        buildCsvFileName(period: last7, rows: [dummyRow]),
        equals('daypulse_20261202-20261208.csv'),
      );

      final month = StatsPeriod.initial(
        kind: StatsRangeKind.thisMonth,
        todayKey: '2026-12-08',
        settings: settings,
      );
      expect(
        buildCsvFileName(period: month, rows: [dummyRow]),
        equals('daypulse_202612.csv'),
      );

      final all = StatsPeriod.initial(
        kind: StatsRangeKind.all,
        todayKey: '2026-12-08',
        settings: settings,
      );
      expect(
        buildCsvFileName(period: all, rows: const []),
        equals('daypulse_all.csv'),
      );
      expect(
        buildCsvFileName(period: all, rows: [dummyRow]),
        equals('daypulse_20261201.csv'),
      );
      expect(
        buildCsvFileName(period: all, rows: [dummyRow, dummyRow2]),
        equals('daypulse_20261201-20261208.csv'),
      );
    });
  });
}
