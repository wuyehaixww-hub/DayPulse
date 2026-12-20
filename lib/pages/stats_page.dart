import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../logic/calc.dart';
import '../logic/export.dart';
import '../logic/today_controller.dart';
import '../models/day_record.dart';
import '../theme/app_theme.dart';
import '../theme/day_pulse_widgets.dart';
import 'backup_actions.dart';
import 'settings_sheet.dart';

/// Statistics tab implementing PRD §4.3 progressive disclosure and §4.4 exports.
class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.controller,
    this.onOpenDate,
  });

  final TodayController controller;
  final ValueChanged<String>? onOpenDate;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  late StatsRangeKind _rangeKind;
  late StatsPeriod _period;
  bool _detailsExpanded = false;
  bool _isBusy = false;

  final FloatingNoticeController _noticeController = FloatingNoticeController();
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listViewportKey = GlobalKey();
  final GlobalKey _detailCardKey = GlobalKey();

  bool _autoScrollYieldedToUser = false;
  bool _followFrameScheduled = false;

  @override
  void initState() {
    super.initState();
    _rangeKind = StatsRangeKind.thisWeek;
    _period = StatsPeriod.initial(
      kind: _rangeKind,
      todayKey: widget.controller.todayKey,
      settings: widget.controller.settings,
    );
  }

  @override
  void didUpdateWidget(covariant StatsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      _period = StatsPeriod.initial(
        kind: _rangeKind,
        todayKey: widget.controller.todayKey,
        settings: widget.controller.settings,
      );
    }
  }

  @override
  void dispose() {
    _noticeController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _runGuarded(Future<void> Function() task) async {
    if (_isBusy) {
      return;
    }
    _isBusy = true;
    try {
      await task();
    } finally {
      _isBusy = false;
    }
  }

  void _showNotice(String message) {
    if (!mounted) {
      return;
    }
    _noticeController.show(message);
  }

  void _selectRange(StatsRangeKind kind) {
    if (_rangeKind == kind) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _rangeKind = kind;
      _period = StatsPeriod.initial(
        kind: kind,
        todayKey: widget.controller.todayKey,
        settings: widget.controller.settings,
      );
    });
    if (_scrollController.hasClients && _scrollController.offset != 0) {
      _scrollController.jumpTo(0);
    }
  }

  void _goPreviousPeriod() {
    final next = _period.previous(
      todayKey: widget.controller.todayKey,
      settings: widget.controller.settings,
    );
    if (next == _period) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _period = next;
    });
  }

  void _goNextPeriod() {
    final next = _period.next(
      todayKey: widget.controller.todayKey,
      settings: widget.controller.settings,
    );
    if (next == _period) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _period = next;
    });
  }

  void _jumpToCurrentPeriod() {
    if (!_period.canGoNext) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _period = StatsPeriod.initial(
        kind: _rangeKind,
        todayKey: widget.controller.todayKey,
        settings: widget.controller.settings,
      );
    });
  }

  void _toggleDetails() {
    unawaited(HapticFeedback.selectionClick());
    _autoScrollYieldedToUser = false;
    setState(() {
      _detailsExpanded = !_detailsExpanded;
    });
  }

  void _scheduleFollowDetailBottom() {
    if (_autoScrollYieldedToUser || _followFrameScheduled || !_detailsExpanded) {
      return;
    }
    _followFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followFrameScheduled = false;
      _followDetailBottomStep(animate: false);
    });
  }

  void _settleDetailBottomVisible() {
    if (!_detailsExpanded) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followDetailBottomStep(animate: true);
    });
  }

  void _followDetailBottomStep({required bool animate}) {
    if (!mounted ||
        _autoScrollYieldedToUser ||
        !_scrollController.hasClients ||
        !_detailsExpanded) {
      return;
    }
    final cardBox =
        _detailCardKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportBox =
        _listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (cardBox == null ||
        viewportBox == null ||
        !cardBox.hasSize ||
        !viewportBox.hasSize) {
      return;
    }
    final cardTop = cardBox.localToGlobal(Offset.zero).dy;
    final viewportTop = viewportBox.localToGlobal(Offset.zero).dy;
    final viewportHeight = viewportBox.size.height;
    final cardBottom = cardTop + cardBox.size.height;
    final targetRevealBottom = viewportTop + viewportHeight - 12.0;

    // Gentle scroll: reveal details without pushing card header off-screen.
    final maxAllowedShift = (cardTop - viewportTop - 12.0).clamp(0.0, 220.0);
    final overflow = cardBottom - targetRevealBottom;
    if (overflow <= 0.5 || maxAllowedShift <= 0.5) {
      return;
    }
    final delta = overflow.clamp(0.0, maxAllowedShift);
    final pos = _scrollController.position;
    final target = (pos.pixels + delta).clamp(
      pos.minScrollExtent,
      pos.maxScrollExtent,
    );
    if ((target - pos.pixels).abs() <= 0.5) {
      return;
    }
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (animate && !reduce) {
      unawaited(
        _scrollController.animateTo(
          target,
          duration: DayPulseMotion.scrollFollow,
          curve: DayPulseMotion.easeOutCubic,
        ),
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  Future<void> _openSettings() async {
    unawaited(HapticFeedback.selectionClick());
    final saved = await showSettingsSheet(
      context,
      controller: widget.controller,
    );
    if (saved && mounted) {
      setState(() {
        _period = _period.withUpdatedSettings(widget.controller.settings);
      });
      _showNotice('已保存设置');
    }
  }

  StatsPeriod _resolveTargetWeek(StatsPeriod activePeriod) {
    if (activePeriod.kind == StatsRangeKind.thisWeek) {
      return activePeriod;
    }
    return StatsPeriod.initial(
      kind: StatsRangeKind.thisWeek,
      todayKey: widget.controller.todayKey,
      settings: widget.controller.settings,
    );
  }

  StatsPeriod _resolveTargetMonth(StatsPeriod activePeriod) {
    if (activePeriod.kind == StatsRangeKind.thisMonth) {
      return activePeriod;
    }
    return StatsPeriod.initial(
      kind: StatsRangeKind.thisMonth,
      todayKey: widget.controller.todayKey,
      settings: widget.controller.settings,
    );
  }

  Future<void> _copyWeeklyReport(StatsPeriod targetWeek) async {
    await _runGuarded(() async {
      final c = widget.controller;
      final weekSummary = calculateStatsSummary(
        records: c.allRecords,
        settings: c.settings,
        period: targetWeek,
        todayKey: c.todayKey,
        lastBackupAt: c.lastBackupAt,
      );
      final md = buildWeeklyReportMarkdown(
        records: c.allRecords,
        settings: c.settings,
        weekPeriod: targetWeek,
        todayKey: c.todayKey,
        lastBackupAt: c.lastBackupAt,
      );
      await Clipboard.setData(ClipboardData(text: md));
      unawaited(HapticFeedback.lightImpact());
      if (weekSummary.dailyRows.isEmpty) {
        _showNotice('当前范围暂无记录，已复制空白模板');
      } else {
        final weekPrefix =
            targetWeek.weekNumber != null ? '第${targetWeek.weekNumber}周' : '';
        _showNotice('已复制$weekPrefix周报素材（${weekSummary.dailyRows.length} 天）');
      }
    });
  }

  Future<void> _copyDailyMarkdownTable(StatsSummary summary) async {
    await _runGuarded(() async {
      final md = buildDailyMarkdownTable(summary.dailyRows);
      await Clipboard.setData(ClipboardData(text: md));
      unawaited(HapticFeedback.lightImpact());
      if (summary.dailyRows.isEmpty) {
        _showNotice('当前范围暂无记录，已复制空白模板');
      } else {
        _showNotice('已复制 Markdown 表（${summary.dailyRows.length} 天）');
      }
    });
  }

  Future<void> _copyMonthlySummary(StatsPeriod targetMonth) async {
    await _runGuarded(() async {
      final c = widget.controller;
      final monthSummary = calculateStatsSummary(
        records: c.allRecords,
        settings: c.settings,
        period: targetMonth,
        todayKey: c.todayKey,
        lastBackupAt: c.lastBackupAt,
      );
      final md = buildMonthlySummaryMarkdown(
        records: c.allRecords,
        settings: c.settings,
        monthPeriod: targetMonth,
        todayKey: c.todayKey,
        lastBackupAt: c.lastBackupAt,
      );
      await Clipboard.setData(ClipboardData(text: md));
      unawaited(HapticFeedback.lightImpact());
      if (monthSummary.dailyRows.isEmpty) {
        _showNotice('当前范围暂无记录，已复制空白模板');
      } else {
        _showNotice(
          '已复制 ${targetMonth.displayLabel} 月度汇总（${monthSummary.dailyRows.length} 天）',
        );
      }
    });
  }

  Future<void> _openMoreExportAndBackup(
    StatsPeriod activePeriod,
    StatsSummary summary,
  ) async {
    unawaited(HapticFeedback.selectionClick());
    final colors = DayPulseColors.of(context);
    final targetMonth = _resolveTargetMonth(activePeriod);
    final canRollback = widget.controller.canRollbackRestore;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxHeight),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SheetDragHandle(),
                  const SizedBox(height: 12),
                  Text(
                    '更多导出与备份',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: colors.surfaceSecondary.withValues(
                                alpha: 0.55,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SheetActionRow(
                                  key: const ValueKey<String>(
                                    'export_md_table',
                                  ),
                                  label: '复制 Markdown 表',
                                  subtitle: activePeriod.displayLabel,
                                  color: colors.accent,
                                  onTap: () => Navigator.of(sheetContext)
                                      .pop('md_table'),
                                ),
                                const Divider(height: 0.5),
                                SheetActionRow(
                                  key: const ValueKey<String>('export_csv'),
                                  label: '导出 CSV（当前范围）',
                                  subtitle: activePeriod.displayLabel,
                                  color: colors.accent,
                                  onTap: () =>
                                      Navigator.of(sheetContext).pop('csv'),
                                ),
                                const Divider(height: 0.5),
                                SheetActionRow(
                                  key: const ValueKey<String>('export_monthly'),
                                  label:
                                      '复制月度汇总素材（${targetMonth.displayLabel}）',
                                  color: colors.accent,
                                  onTap: () =>
                                      Navigator.of(sheetContext).pop('monthly'),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            decoration: BoxDecoration(
                              color: colors.surfaceSecondary.withValues(
                                alpha: 0.55,
                              ),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SheetActionRow(
                                  key: const ValueKey<String>(
                                    'backup_copy_json',
                                  ),
                                  label: '复制 JSON 备份',
                                  color: colors.textPrimary,
                                  onTap: () => Navigator.of(sheetContext)
                                      .pop('backup_copy'),
                                ),
                                const Divider(height: 0.5),
                                SheetActionRow(
                                  key: const ValueKey<String>(
                                    'backup_share_json',
                                  ),
                                  label: '分享 JSON 备份文件',
                                  color: colors.textPrimary,
                                  onTap: () => Navigator.of(sheetContext)
                                      .pop('backup_share'),
                                ),
                                const Divider(height: 0.5),
                                SheetActionRow(
                                  key: const ValueKey<String>(
                                    'backup_restore_clipboard',
                                  ),
                                  label: '从剪贴板恢复',
                                  color: colors.textPrimary,
                                  onTap: () => Navigator.of(sheetContext)
                                      .pop('backup_restore'),
                                ),
                                if (canRollback) ...[
                                  const Divider(height: 0.5),
                                  SheetActionRow(
                                    key: const ValueKey<String>(
                                      'backup_rollback',
                                    ),
                                    label: '回退到恢复前',
                                    color: colors.destructive,
                                    onTap: () => Navigator.of(sheetContext)
                                        .pop('backup_rollback'),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    decoration: BoxDecoration(
                      color: colors.surfaceSecondary.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: SheetActionRow(
                      label: '取消',
                      color: colors.textSecondary,
                      onTap: () => Navigator.of(sheetContext).pop(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (!mounted || action == null) {
      return;
    }

    switch (action) {
      case 'md_table':
        await _copyDailyMarkdownTable(summary);
      case 'csv':
        await _runGuarded(
          () => shareCsvExportAction(
            period: activePeriod,
            summary: summary,
            onMessage: _showNotice,
          ),
        );
      case 'monthly':
        await _copyMonthlySummary(targetMonth);
      case 'backup_copy':
        await _runGuarded(
          () => copyJsonBackupAction(
            controller: widget.controller,
            onMessage: _showNotice,
          ),
        );
      case 'backup_share':
        await _runGuarded(
          () => shareJsonBackupAction(
            controller: widget.controller,
            onMessage: _showNotice,
          ),
        );
      case 'backup_restore':
        await _runGuarded(
          () => restoreBackupFromClipboardAction(
            context: context,
            controller: widget.controller,
            onMessage: _showNotice,
          ),
        );
      case 'backup_rollback':
        await _runGuarded(
          () => rollbackBackupAction(
            context: context,
            controller: widget.controller,
            onMessage: _showNotice,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        final activePeriod = _period.withUpdatedSettings(c.settings);
        final summary = calculateStatsSummary(
          records: c.allRecords,
          settings: c.settings,
          period: activePeriod,
          todayKey: c.todayKey,
          lastBackupAt: c.lastBackupAt,
        );
        final targetWeek = _resolveTargetWeek(activePeriod);

        return SafeArea(
          bottom: false,
          child: Column(
            children: [
              _buildHeader(colors),
              _buildSegmentedScopeBar(colors),
              _buildPeriodNavigator(colors, activePeriod),
              Expanded(
                child: Stack(
                  children: [
                    Container(
                      key: _listViewportKey,
                      child: NotificationListener<UserScrollNotification>(
                        onNotification: (notification) {
                          if (notification.direction != ScrollDirection.idle) {
                            _autoScrollYieldedToUser = true;
                          }
                          return false;
                        },
                        child: ListView(
                          controller: _scrollController,
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
                          children: [
                            _buildHeadlineGrid(colors, activePeriod, summary),
                            const SizedBox(height: 10),
                            _buildSubSummaryLine(colors, summary),
                            if (summary.alerts.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildAlertsCard(
                                colors,
                                activePeriod,
                                summary,
                              ),
                            ],
                            const SizedBox(height: 12),
                            _buildDetailsCard(colors, activePeriod, summary),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      top: 4,
                      left: 16,
                      right: 16,
                      child: AnimatedBuilder(
                        animation: _noticeController,
                        builder: (context, _) {
                          final notice = _noticeController.current;
                          return IgnorePointer(
                            ignoring: notice == null,
                            child: FloatingNoticeCapsule(
                              bannerKey: const ValueKey<String>(
                                'stats_floating_notice',
                              ),
                              notice: notice,
                              onDismiss: _noticeController.dismiss,
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              _buildBottomExportFooter(
                colors,
                activePeriod,
                targetWeek,
                summary,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildHeader(DayPulseColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '统计',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.4,
                color: colors.textPrimary,
              ),
            ),
          ),
          ExpandedTapTarget(
            key: const ValueKey<String>('stats_settings_button'),
            semanticLabel: '设置',
            onTap: _openSettings,
            child: Icon(
              Icons.settings_outlined,
              size: 22,
              color: colors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentedScopeBar(DayPulseColors colors) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final selectedIndex = StatsRangeKind.values.indexOf(_rangeKind);
    final alignmentX = -1.0 + (2.0 * selectedIndex / 3.0);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Container(
        height: 36,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: colors.surfaceSecondary,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: Alignment(alignmentX, 0),
              duration: reduceMotion ? Duration.zero : DayPulseMotion.fast,
              curve: DayPulseMotion.standard,
              child: FractionallySizedBox(
                widthFactor: 0.25,
                heightFactor: 1.0,
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(8.5),
                    border: isDark
                        ? Border.all(color: colors.border, width: 0.5)
                        : null,
                    boxShadow: isDark
                        ? null
                        : <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final kind in StatsRangeKind.values)
                  Expanded(
                    child: GestureDetector(
                      key: ValueKey<String>('stats_scope_${kind.name}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _selectRange(kind),
                      child: Center(
                        child: Text(
                          kind.label,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: _rangeKind == kind
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _rangeKind == kind
                                ? colors.textPrimary
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPeriodNavigator(DayPulseColors colors, StatsPeriod period) {
    if (period.kind == StatsRangeKind.last7Days ||
        period.kind == StatsRangeKind.all) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
        child: Text(
          period.displayLabel,
          key: const ValueKey<String>('stats_period_label'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: colors.textSecondary,
            fontFeatures: kTabularFigures,
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
      child: Row(
        children: [
          ExpandedTapTarget(
            key: const ValueKey<String>('stats_period_prev'),
            minHeight: 44,
            semanticLabel: '上一周期',
            enabled: period.canGoPrevious,
            onTap: _goPreviousPeriod,
            child: Icon(
              Icons.chevron_left_rounded,
              size: 22,
              color: period.canGoPrevious
                  ? colors.textPrimary
                  : colors.textTertiary.withValues(alpha: 0.4),
            ),
          ),
          Expanded(
            child: ExpandedTapTarget(
              minHeight: 44,
              semanticLabel: period.canGoNext ? '回到当前周期' : period.displayLabel,
              enabled: period.canGoNext,
              onTap: _jumpToCurrentPeriod,
              child: AnimatedSwitcher(
                duration: DayPulseMotion.fast,
                child: FittedBox(
                  key: ValueKey<String>(period.displayLabel),
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        period.displayLabel,
                        key: const ValueKey<String>('stats_period_label'),
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      if (period.canGoNext) ...[
                        const SizedBox(width: 6),
                        Text(
                          '回到当前',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          ExpandedTapTarget(
            key: const ValueKey<String>('stats_period_next'),
            minHeight: 44,
            semanticLabel: '下一周期',
            enabled: period.canGoNext,
            onTap: _goNextPeriod,
            child: Icon(
              Icons.chevron_right_rounded,
              size: 22,
              color: period.canGoNext
                  ? colors.textPrimary
                  : colors.textTertiary.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeadlineGrid(
    DayPulseColors colors,
    StatsPeriod period,
    StatsSummary summary,
  ) {
    final isThisWeek = period.kind == StatsRangeKind.thisWeek;
    final netLabel = isThisWeek ? '本周净工时合计' : '周均净工时';
    final netValue = formatDuration(
      isThisWeek ? summary.totalNetWorkMinutes : summary.weeklyAvgNetWorkMinutes,
    );
    final commuteValue = formatDuration(summary.avgCommuteMinutes);
    final studyValue = formatDuration(summary.avgStudyMinutes);
    final coreValue = formatCoreRatio(summary.coreRatio);

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _HeadlineCard(
                colors: colors,
                label: netLabel,
                value: netValue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeadlineCard(
                colors: colors,
                label: '日均通勤',
                value: commuteValue,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _HeadlineCard(
                colors: colors,
                label: '晚均自学',
                value: studyValue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeadlineCard(
                colors: colors,
                label: '核心占比',
                value: coreValue,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildSubSummaryLine(DayPulseColors colors, StatsSummary summary) {
    final backupText = summary.daysSinceLastBackup == null
        ? '尚未备份'
        : '距上次备份 ${summary.daysSinceLastBackup} 天';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        '已记录 ${summary.recordedDaysCount} 天 · 未定 ${summary.untaggedDays} 天 · $backupText',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          color: colors.textSecondary,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }

  Widget _buildAlertsCard(
    DayPulseColors colors,
    StatsPeriod activePeriod,
    StatsSummary summary,
  ) {
    return Container(
      key: const ValueKey<String>('stats_alerts_card'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < summary.alerts.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            () {
              final alert = summary.alerts[i];
              final dotColor = alert.severity == StatsAlertSeverity.danger
                  ? colors.destructive
                  : colors.warning;
              final isBackupAlert = alert.message.contains('备份');
              final rowContent = Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      alert.message,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: colors.textPrimary,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                  if (isBackupAlert)
                    Text(
                      '去备份',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                        color: colors.accent,
                      ),
                    ),
                ],
              );

              if (!isBackupAlert) {
                return rowContent;
              }
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _openMoreExportAndBackup(activePeriod, summary),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: rowContent,
                ),
              );
            }(),
          ],
        ],
      ),
    );
  }

  Widget _buildDetailsCard(
    DayPulseColors colors,
    StatsPeriod period,
    StatsSummary summary,
  ) {
    final isThisWeek = period.kind == StatsRangeKind.thisWeek;

    return Container(
      key: _detailCardKey,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 0.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PressableScale(
            child: GestureDetector(
              key: const ValueKey<String>('stats_detail_toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: _toggleDetails,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: DayPulseMotion.fast,
                          layoutBuilder: (currentChild, previousChildren) {
                            return Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ...previousChildren,
                                ?currentChild,
                              ],
                            );
                          },
                          child: Text(
                            _detailsExpanded ? '明细统计' : '展开明细',
                            key: ValueKey<bool>(_detailsExpanded),
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                      if (!_detailsExpanded)
                        Text(
                          '加班 ${formatDuration(summary.totalOvertimeMinutes)}',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: colors.textSecondary,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      const SizedBox(width: 6),
                      AnimatedRotation(
                        turns: _detailsExpanded ? 0.5 : 0.0,
                        duration: DayPulseMotion.moderate,
                        curve: DayPulseMotion.standard,
                        child: Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 20,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          RevealTransition(
            visible: _detailsExpanded,
            maintainChild: false,
            onExpandTick: _scheduleFollowDetailBottom,
            onExpanded: _settleDetailBottomVisible,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(color: colors.border, height: 0.5),
                  const SizedBox(height: 12),
                  _DetailSectionTitle(title: '加班统计', colors: colors),
                  const SizedBox(height: 6),
                  if (isThisWeek)
                    _DetailMetricRow(
                      label: '本周加班合计',
                      value: formatDuration(summary.totalOvertimeMinutes),
                      colors: colors,
                    )
                  else ...[
                    _DetailMetricRow(
                      label: '周均加班',
                      value: formatDuration(summary.weeklyAvgOvertimeMinutes),
                      colors: colors,
                    ),
                    _DetailMetricRow(
                      label: '加班合计',
                      value: formatDuration(summary.totalOvertimeMinutes),
                      colors: colors,
                    ),
                  ],
                  _DetailMetricRow(
                    label: '工作日晚间加班',
                    value: '${summary.workdayOvertimeDays} 天',
                    colors: colors,
                  ),
                  _DetailMetricRow(
                    label: '周六 / 休息日加班',
                    value: '${summary.weekendOrRestOvertimeDays} 天',
                    colors: colors,
                  ),
                  const SizedBox(height: 10),
                  Divider(color: colors.border, height: 0.5),
                  const SizedBox(height: 12),
                  _DetailSectionTitle(title: '时长均值', colors: colors),
                  const SizedBox(height: 6),
                  _DetailMetricRow(
                    label: '平均在岗',
                    value: formatDuration(summary.avgOnSiteMinutes),
                    colors: colors,
                  ),
                  _DetailMetricRow(
                    label: '平均离家时长',
                    value: formatDuration(summary.avgAwayFromHomeMinutes),
                    colors: colors,
                  ),
                  _DetailMetricRow(
                    label: '早段通勤均值',
                    value: formatDuration(summary.avgMorningCommuteMinutes),
                    colors: colors,
                  ),
                  _DetailMetricRow(
                    label: '晚段通勤均值',
                    value: formatDuration(summary.avgEveningCommuteMinutes),
                    colors: colors,
                  ),
                  if (summary.saturdayEntries.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Divider(color: colors.border, height: 0.5),
                    const SizedBox(height: 12),
                    _DetailSectionTitle(title: '周六明细', colors: colors),
                    const SizedBox(height: 6),
                    for (final entry in summary.saturdayEntries)
                      _buildSaturdayRow(colors, entry),
                  ],
                  const SizedBox(height: 10),
                  Divider(color: colors.border, height: 0.5),
                  const SizedBox(height: 12),
                  _DetailSectionTitle(title: '每日明细', colors: colors),
                  const SizedBox(height: 6),
                  if (summary.dailyRows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        '本期暂无记录',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textTertiary,
                        ),
                      ),
                    )
                  else
                    for (var i = 0; i < summary.dailyRows.length; i++) ...[
                      if (i > 0) Divider(color: colors.border, height: 0.5),
                      _buildDailyRow(colors, summary.dailyRows[i]),
                    ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSaturdayRow(DayPulseColors colors, SaturdayEntry entry) {
    final leaveStr = entry.leaveWork == null
        ? '--'
        : (entry.leaveWorkPlusOne ? '${entry.leaveWork}+1' : entry.leaveWork!);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(
            '${formatShortMonthDay(entry.date)} 周六',
            style: TextStyle(
              fontSize: 13,
              color: colors.textSecondary,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: entry.isLateLeave
                  ? colors.warningSoft
                  : colors.surfaceSecondary,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              '离岗 $leaveStr',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: entry.isLateLeave ? colors.warning : colors.textPrimary,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
          const Spacer(),
          Text(
            '加班 ${formatDuration(entry.overtimeMinutes)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: colors.textPrimary,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDailyRow(DayPulseColors colors, DailyStatRow row) {
    final r = row.record;
    final m = row.metrics;
    final weekday = kWeekdayShortNames[parseDateKey(r.date).weekday - 1];
    final canOpen = widget.onOpenDate != null;

    return GestureDetector(
      key: ValueKey<String>('stats_daily_row_${r.date}'),
      behavior: HitTestBehavior.opaque,
      onTap: canOpen
          ? () {
              unawaited(HapticFeedback.selectionClick());
              widget.onOpenDate!(r.date);
            }
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        '${formatShortMonthDay(r.date)} 周$weekday',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        r.effectiveDayType.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.textSecondary,
                        ),
                      ),
                      if (r.taskTag != TaskTag.none) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentSoft,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            r.taskTag.label,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w500,
                              color: colors.accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '通勤 ${formatDuration(m.commuteMinutes)} · 加班 ${formatDuration(m.overtimeMinutes)} · 自学 ${r.studyMinutes != null ? formatDuration(r.studyMinutes) : '--'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.textSecondary,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatDuration(m.netWorkMinutes),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: m.netWorkMinutes != null
                        ? colors.textPrimary
                        : colors.textTertiary,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                Text(
                  '净工时',
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.textTertiary,
                  ),
                ),
              ],
            ),
            if (canOpen) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: colors.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBottomExportFooter(
    DayPulseColors colors,
    StatsPeriod activePeriod,
    StatsPeriod targetWeek,
    StatsSummary summary,
  ) {
    final weeklyButtonLabel = targetWeek.weekNumber != null
        ? '复制第${targetWeek.weekNumber}周周报素材'
        : '复制周报素材';

    return Container(
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(
          top: BorderSide(color: colors.border, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PressableScale(
            child: GestureDetector(
              key: const ValueKey<String>('stats_copy_weekly_button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _copyWeeklyReport(targetWeek),
              child: Container(
                height: 46,
                decoration: BoxDecoration(
                  color: colors.accent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Center(
                  child: Text(
                    weeklyButtonLabel,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          PressableScale(
            child: GestureDetector(
              key: const ValueKey<String>('stats_more_export_button'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _openMoreExportAndBackup(activePeriod, summary),
              child: Container(
                height: 40,
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.border, width: 0.5),
                ),
                child: Center(
                  child: Text(
                    '更多导出与备份',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeadlineCard extends StatelessWidget {
  const _HeadlineCard({
    required this.colors,
    required this.label,
    required this.value,
  });

  final DayPulseColors colors;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 74),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w500,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: DayPulseMotion.fast,
            layoutBuilder: (currentChild, previousChildren) {
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ...previousChildren,
                  ?currentChild,
                ],
              );
            },
            child: Text(
              value,
              key: ValueKey<String>(value),
              style: TextStyle(
                fontSize: 23,
                height: 1.1,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.4,
                color: value == '--' ? colors.textTertiary : colors.textPrimary,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailSectionTitle extends StatelessWidget {
  const _DetailSectionTitle({
    required this.title,
    required this.colors,
  });

  final String title;
  final DayPulseColors colors;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: colors.textSecondary,
      ),
    );
  }
}

class _DetailMetricRow extends StatelessWidget {
  const _DetailMetricRow({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final DayPulseColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                color: colors.textSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: value == '--' ? colors.textTertiary : colors.textPrimary,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
