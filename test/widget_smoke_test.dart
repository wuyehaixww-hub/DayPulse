import 'package:day_pulse/data/store.dart';
import 'package:day_pulse/logic/today_controller.dart';
import 'package:day_pulse/main.dart';
import 'package:day_pulse/models/day_record.dart';
import 'package:day_pulse/models/settings.dart';
import 'package:day_pulse/pages/settings_sheet.dart';
import 'package:day_pulse/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Today page punches consecutively without obstruction and supports 3s undo',
    (tester) async {
      final now = DateTime(2026, 12, 1, 8, 51);
      final repo = DayPulseRepository(InMemoryAppStore());
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(DayPulseApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('12-01 周二'), findsOneWidget);
      expect(find.text('通勤 --  ·  净工时 --'), findsOneWidget);
      expect(find.text('出门'), findsOneWidget);
      expect(find.text('到家'), findsOneWidget);
      expect(find.text('分类 未定 · 备注 0 字 · 自学 --'), findsOneWidget);
      expect(find.text('打卡：出门'), findsOneWidget);

      final summaryRect = tester.getRect(find.text('通勤 --  ·  净工时 --'));
      final cardTopBefore = tester
          .getRect(find.byKey(const ValueKey<String>('node_card_leaveHome')))
          .top;

      await tester.tap(
        find.byKey(const ValueKey<String>('primary_action_button')),
      );
      await tester.pumpAndSettle();

      expect(controller.currentRecord.leaveHome, equals('08:51'));
      final bannerFinder = find.byKey(
        const ValueKey<String>('floating_notice_banner'),
      );
      expect(bannerFinder, findsOneWidget);
      expect(find.text('已记录 出门 08:51'), findsOneWidget);
      expect(find.text('打卡：到岗'), findsOneWidget);

      final bannerRect = tester.getRect(bannerFinder);
      final cardRectAfter = tester.getRect(
        find.byKey(const ValueKey<String>('node_card_leaveHome')),
      );
      expect(bannerRect.top, greaterThanOrEqualTo(summaryRect.bottom));
      expect(bannerRect.bottom, lessThanOrEqualTo(cardRectAfter.top));
      expect((cardRectAfter.top - cardTopBefore).abs(), lessThan(0.5));

      // While the floating notice is still displayed at the top, tapping the
      // bottom primary button directly must succeed with zero obstruction.
      await tester.tap(
        find.byKey(const ValueKey<String>('primary_action_button')),
      );
      await tester.pumpAndSettle();

      expect(controller.currentRecord.arriveWork, equals('08:51'));
      expect(find.text('已记录 到岗 08:51'), findsOneWidget);

      await tester.tap(find.text('撤销'));
      await tester.pumpAndSettle();

      expect(controller.currentRecord.arriveWork, isNull);
      expect(
        find.byKey(const ValueKey<String>('floating_notice_banner')),
        findsNothing,
      );
      expect(find.text('打卡：到岗'), findsOneWidget);

      controller.dispose();
    },
  );

  testWidgets(
    'Floating notice auto-dismisses after 3s even under accessibleNavigation',
    (tester) async {
      final now = DateTime(2026, 12, 1, 8, 51);
      final repo = DayPulseRepository(InMemoryAppStore());
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(accessibleNavigation: true),
          child: DayPulseApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('primary_action_button')),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey<String>('floating_notice_banner')),
        findsOneWidget,
      );

      // Still visible at 2 seconds.
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.byKey(const ValueKey<String>('floating_notice_banner')),
        findsOneWidget,
      );

      // Auto-dismissed once 3 seconds elapse, even with accessibleNavigation=true.
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey<String>('floating_notice_banner')),
        findsNothing,
      );

      controller.dispose();
    },
  );

  testWidgets(
    'Past day hides primary button and opens time picker for empty node',
    (tester) async {
      final now = DateTime(2026, 12, 2, 10, 0);
      final repo = DayPulseRepository(InMemoryAppStore());
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(DayPulseApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.chevron_left_rounded));
      await tester.pumpAndSettle();

      expect(find.text('12-01 周二'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('primary_action_button')),
        findsNothing,
      );

      await tester.tap(find.byKey(const ValueKey<String>('node_card_arriveHome')));
      await tester.pumpAndSettle();

      expect(find.text('补录 到家'), findsOneWidget);
      expect(controller.currentRecord.arriveHome, isNull);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      controller.dispose();
    },
  );

  testWidgets('V2 Stats tab & migrated more export/backup menu behave cleanly', (tester) async {
    final now = DateTime(2026, 12, 1, 18, 0);
    final repo = DayPulseRepository(InMemoryAppStore());
    await repo.saveRecord(
      const DayRecord(date: '2026-12-01', arriveWork: '09:00'),
    );
    final controller = TodayController(
      repository: repo,
      nowProvider: () => now,
    );
    await controller.init();

    await tester.pumpWidget(DayPulseApp(controller: controller));
    await tester.pumpAndSettle();

    // V2 removes the top-bar more menu from TodayPage.
    expect(find.byKey(const ValueKey<String>('more_menu_button')), findsNothing);

    await tester.tap(find.text('统计'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey<String>('stats_settings_button')),
      findsOneWidget,
    );
    expect(find.text('本周净工时合计'), findsOneWidget);
    expect(find.text('已记录 1 天 · 未定 1 天 · 尚未备份'), findsOneWidget);
    expect(find.text('复制第1周周报素材'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey<String>('stats_more_export_button')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('export_md_table')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('export_csv')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('export_monthly')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('backup_copy_json')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('backup_share_json')), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('backup_restore_clipboard')),
      findsOneWidget,
    );
    expect(find.text('回退到恢复前'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    controller.dispose();
  });

  testWidgets(
    'Closing section expands with reveal motion, auto-scrolls into view, and returns on collapse',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 1, 18, 0);
      final repo = DayPulseRepository(InMemoryAppStore());
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(DayPulseApp(controller: controller));
      await tester.pumpAndSettle();

      final listViewFinder = find.byType(ListView);
      ScrollController listScrollController() =>
          tester.widget<ListView>(listViewFinder).controller!;

      expect(find.text('分类 未定 · 备注 0 字 · 自学 --'), findsOneWidget);
      expect(listScrollController().offset, equals(0.0));

      await tester.tap(
        find.byKey(const ValueKey<String>('closing_header_toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('记录收尾'), findsOneWidget);
      expect(find.text('开始计时'), findsOneWidget);
      expect(listScrollController().offset, greaterThan(0.0));

      final viewportRect = tester.getRect(listViewFinder);
      final studyButtonRect = tester.getRect(find.text('开始计时'));
      expect(studyButtonRect.bottom, lessThanOrEqualTo(viewportRect.bottom + 1.0));

      await tester.tap(
        find.byKey(const ValueKey<String>('closing_header_toggle')),
      );
      await tester.pumpAndSettle();

      expect(find.text('分类 未定 · 备注 0 字 · 自学 --'), findsOneWidget);
      expect(listScrollController().offset, lessThanOrEqualTo(1.0));

      // Also verify disableAnimations=true completes cleanly without errors.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: DayPulseApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('closing_header_toggle')),
      );
      await tester.pumpAndSettle();
      expect(find.text('记录收尾'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('closing_header_toggle')),
      );
      await tester.pumpAndSettle();
      expect(listScrollController().offset, lessThanOrEqualTo(1.0));

      controller.dispose();
    },
  );

  testWidgets(
    'PRD T17: F-H13 incomplete badge renders cleanly on 360dp, jumps to day, and hides when complete',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 1920); // 360dp x 640dp
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 2, 10, 0);
      final repo = DayPulseRepository(InMemoryAppStore());
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-01',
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

      await tester.pumpWidget(DayPulseApp(controller: controller));
      await tester.pumpAndSettle();

      final badgeFinder = find.byKey(
        const ValueKey<String>('incomplete_days_badge'),
      );
      expect(badgeFinder, findsOneWidget);
      expect(find.text('1 天未完成'), findsOneWidget);

      await tester.tap(badgeFinder);
      await tester.pumpAndSettle();

      expect(controller.selectedDateKey, equals('2026-12-01'));
      expect(find.text('12-01 周二'), findsOneWidget);
      expect(find.text('已跳至 12-01 周二'), findsOneWidget);

      // Completing arriveHome clears the incomplete badge completely.
      await controller.setNodeTime(TimeNode.arriveHome, '19:15');
      await tester.pumpAndSettle();
      expect(badgeFinder, findsNothing);

      controller.dispose();
    },
  );

  testWidgets(
    'SettingsSheet validates inputs, persists changes, and resets to defaults',
    (tester) async {
      const defaults = Settings.defaults();
      expect(validateSettings(defaults), isNull);
      expect(
        validateSettings(defaults.copyWith(lunchStart: '14:00', lunchEnd: '13:30')),
        isNotNull,
      );
      expect(
        validateSettings(defaults.copyWith(workStart: '18:00', workEnd: '18:00')),
        isNotNull,
      );
      expect(
        validateSettings(defaults.copyWith(lateAlertDays: 0)),
        isNotNull,
      );

      final now = DateTime(2026, 12, 1, 10, 0);
      final store = InMemoryAppStore();
      final repo = DayPulseRepository(store);
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () =>
                      showSettingsSheet(context, controller: controller),
                  child: const Text('打开设置'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开设置'));
      await tester.pumpAndSettle();

      expect(find.text('起始日期'), findsOneWidget);
      expect(find.text('标准上班'), findsOneWidget);
      expect(find.text('午休开始'), findsOneWidget);
      expect(find.text('午休结束'), findsOneWidget);
      expect(find.text('工作日下班'), findsOneWidget);
      expect(find.text('半天下班'), findsOneWidget);
      expect(find.text('工作日晚走阈值'), findsOneWidget);
      expect(find.text('半天晚走阈值'), findsOneWidget);
      expect(find.text('晚走警戒天数'), findsOneWidget);
      expect(find.text('3 天'), findsOneWidget);

      final incFinder = find.byKey(
        const ValueKey<String>('setting_lateAlertDays_inc'),
      );
      await tester.ensureVisible(incFinder);
      await tester.pumpAndSettle();
      await tester.tap(incFinder);
      await tester.pumpAndSettle();
      expect(find.text('4 天'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('settings_save_button')),
      );
      await tester.pumpAndSettle();

      expect(controller.settings.lateAlertDays, equals(4));

      // Reopen and reset to defaults.
      await tester.tap(find.text('打开设置'));
      await tester.pumpAndSettle();
      final resetFinder = find.byKey(
        const ValueKey<String>('setting_reset_defaults'),
      );
      await tester.scrollUntilVisible(
        resetFinder,
        200,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      await tester.tap(resetFinder);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_save_button')),
      );
      await tester.pumpAndSettle();

      expect(controller.settings, equals(const Settings.defaults()));

      controller.dispose();
    },
  );

  testWidgets(
    'StatsPage progressive disclosure, scope paging, Dark mode, and date jump on 360dp',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 1920); // 360dp x 640dp
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final now = DateTime(2026, 12, 8, 10, 0); // Week 2
      final repo = DayPulseRepository(InMemoryAppStore());
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-01',
          leaveHome: '08:00',
          arriveWork: '09:00',
          leaveWork: '20:40',
          arriveHome: '21:30',
          taskTag: TaskTag.core,
          studyMinutes: 40,
        ),
      );
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-05',
          arriveWork: '09:00',
          leaveWork: '12:40',
          taskTag: TaskTag.routine,
        ),
      );
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-07',
          arriveWork: '09:00',
          lunchStart: '12:00',
          lunchEnd: '13:00',
          leaveWork: '18:00',
          taskTag: TaskTag.core,
        ),
      );

      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(DayPulseApp(controller: controller));
      await tester.pumpAndSettle();

      await tester.tap(find.text('统计'));
      await tester.pumpAndSettle();

      expect(find.text('第2周 (12-07~12-13)'), findsOneWidget);
      expect(find.text('本周净工时合计'), findsOneWidget);
      expect(find.text('8h00m'), findsOneWidget);
      expect(find.text('复制第2周周报素材'), findsOneWidget);
      expect(find.text('展开明细'), findsOneWidget);
      expect(find.text('工作日晚间加班'), findsNothing);

      // Page back to Week 1.
      await tester.tap(
        find.byKey(const ValueKey<String>('stats_period_prev')),
      );
      await tester.pumpAndSettle();

      expect(find.text('第1周 (11-30~12-06)'), findsOneWidget);
      expect(find.text('复制第1周周报素材'), findsOneWidget);
      expect(
        find.byKey(const ValueKey<String>('stats_alerts_card')),
        findsOneWidget,
      );
      expect(find.text('20:30 后离岗 1 天'), findsOneWidget);

      // Expand details and jump from daily row to Today tab.
      final detailToggleFinder = find.byKey(
        const ValueKey<String>('stats_detail_toggle'),
      );
      await tester.ensureVisible(detailToggleFinder);
      await tester.pumpAndSettle();
      await tester.tap(detailToggleFinder);
      await tester.pumpAndSettle();

      expect(find.text('明细统计'), findsOneWidget);
      expect(find.text('工作日晚间加班'), findsOneWidget);
      expect(find.text('周六明细'), findsOneWidget);

      final rowFinder = find.byKey(
        const ValueKey<String>('stats_daily_row_2026-12-01'),
      );
      await tester.ensureVisible(rowFinder);
      await tester.pumpAndSettle();
      await tester.tap(rowFinder);
      await tester.pumpAndSettle();

      expect(controller.selectedDateKey, equals('2026-12-01'));
      expect(find.text('12-01 周二'), findsOneWidget);

      // Switch back to Stats tab and test scope switching + settings update.
      await tester.tap(find.text('统计'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey<String>('stats_scope_thisMonth')),
      );
      await tester.pumpAndSettle();
      expect(find.text('周均净工时'), findsOneWidget);
      expect(find.text('2026-12'), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey<String>('stats_settings_button')),
      );
      await tester.pumpAndSettle();
      final incFinder = find.byKey(
        const ValueKey<String>('setting_lateAlertDays_inc'),
      );
      await tester.ensureVisible(incFinder);
      await tester.pumpAndSettle();
      await tester.tap(incFinder);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('settings_save_button')),
      );
      await tester.pumpAndSettle();

      expect(find.text('已保存设置'), findsOneWidget);

      // Verify Dark theme on 360dp renders cleanly with zero overflow.
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(platformBrightness: Brightness.dark),
          child: DayPulseApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('统计'));
      await tester.pumpAndSettle();
      expect(find.text('统计'), findsWidgets);

      controller.dispose();
    },
  );

  testWidgets(
    'StatsPage floating notice copies weekly report and auto-dismisses under accessibleNavigation',
    (tester) async {
      String? copiedClipboardText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedClipboardText = args['text'] as String?;
        }
        return null;
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final now = DateTime(2026, 12, 1, 18, 0);
      final repo = DayPulseRepository(InMemoryAppStore());
      await repo.saveRecord(
        const DayRecord(
          date: '2026-12-01',
          arriveWork: '09:00',
          leaveWork: '18:00',
        ),
      );
      final controller = TodayController(
        repository: repo,
        nowProvider: () => now,
      );
      await controller.init();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(accessibleNavigation: true),
          child: DayPulseApp(controller: controller),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('统计'));
      await tester.pumpAndSettle();

      final weeklyBtnFinder = find.byKey(
        const ValueKey<String>('stats_copy_weekly_button'),
      );
      await tester.tap(weeklyBtnFinder);
      await tester.pumpAndSettle();

      expect(
        copiedClipboardText,
        startsWith('# 第1周 2026-11-30 ~ 2026-12-06\n'),
      );
      final noticeFinder = find.byKey(
        const ValueKey<String>('stats_floating_notice'),
      );
      expect(noticeFinder, findsOneWidget);
      expect(find.text('已复制第1周周报素材（1 天）'), findsOneWidget);

      // Notice floats near the top and never overlaps bottom CTA.
      final noticeRect = tester.getRect(noticeFinder);
      final buttonRect = tester.getRect(weeklyBtnFinder);
      expect(noticeRect.bottom, lessThan(buttonRect.top));

      // Auto-dismisses after 2s even with accessibleNavigation=true (DP-003).
      await tester.pump(const Duration(milliseconds: 2200));
      await tester.pumpAndSettle();
      expect(noticeFinder, findsNothing);

      controller.dispose();
    },
  );
}
