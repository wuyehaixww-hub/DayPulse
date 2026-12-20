import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../logic/calc.dart';
import '../logic/today_controller.dart';
import '../models/day_record.dart';
import '../theme/app_theme.dart';
import '../theme/day_pulse_widgets.dart';

const List<String> _weekdayNames = <String>[
  '周一',
  '周二',
  '周三',
  '周四',
  '周五',
  '周六',
  '周日',
];

/// Primary Today tab implementing PRD §4.2 and §7.
class TodayPage extends StatefulWidget {
  const TodayPage({
    super.key,
    required this.controller,
  });

  final TodayController controller;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> with WidgetsBindingObserver {
  late final TextEditingController _noteController;
  late final TextEditingController _keywordsController;
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listViewportKey = GlobalKey();
  final GlobalKey _closingCardKey = GlobalKey();

  int _lastSyncedRevision = -1;
  bool _isSyncingControllers = false;
  bool _isActionBusy = false;
  bool _overLimitDialogVisible = false;
  Timer? _studyTicker;
  final FloatingNoticeController _noticeController = FloatingNoticeController();

  double? _scrollOffsetBeforeExpand;
  bool _autoScrollYieldedToUser = false;
  bool _previousClosingExpanded = false;
  bool _followFrameScheduled = false;
  bool _suppressNextAutoScroll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noteController = TextEditingController();
    _keywordsController = TextEditingController();
    _previousClosingExpanded = widget.controller.isClosingExpanded;
    widget.controller.addListener(_onControllerChanged);
    _syncControllersFromRecord();
    _syncStudyTicker();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _checkOverLimitStudyTimer();
      }
    });
  }

  @override
  void didUpdateWidget(covariant TodayPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _lastSyncedRevision = -1;
      _previousClosingExpanded = widget.controller.isClosingExpanded;
      _syncControllersFromRecord();
      _syncStudyTicker();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    _studyTicker?.cancel();
    _noticeController.dispose();
    _scrollController.dispose();
    _noteController.dispose();
    _keywordsController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _studyTicker?.cancel();
      _studyTicker = null;
      unawaited(widget.controller.onAppLifecyclePaused());
    } else if (state == AppLifecycleState.resumed) {
      _syncStudyTicker();
      if (mounted) {
        setState(() {});
        _checkOverLimitStudyTimer();
      }
    }
  }

  void _onControllerChanged() {
    final c = widget.controller;
    final revisionChanged =
        c.isInitialized && _lastSyncedRevision != c.textSyncRevision;
    _syncControllersFromRecord();
    _syncStudyTicker();
    if (revisionChanged) {
      _suppressNextAutoScroll = true;
      _scrollOffsetBeforeExpand = null;
      _autoScrollYieldedToUser = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _scrollController.hasClients && _scrollController.offset != 0) {
          _scrollController.jumpTo(0);
        }
      });
    }
    _handleClosingExpansionTransition(c.isClosingExpanded);
    if (mounted) {
      setState(() {});
    }
  }

  void _handleClosingExpansionTransition(bool expanded) {
    if (expanded == _previousClosingExpanded) {
      if (_suppressNextAutoScroll) {
        _suppressNextAutoScroll = false;
      }
      return;
    }
    _previousClosingExpanded = expanded;
    if (_suppressNextAutoScroll) {
      _suppressNextAutoScroll = false;
      return;
    }
    if (expanded) {
      _scrollOffsetBeforeExpand =
          _scrollController.hasClients ? _scrollController.offset : 0.0;
      _autoScrollYieldedToUser = false;
    } else {
      _autoScrollYieldedToUser = false;
      _animateScrollReturnAfterCollapse();
    }
  }

  void _scheduleFollowClosingBottom() {
    if (_autoScrollYieldedToUser || _followFrameScheduled) {
      return;
    }
    _followFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followFrameScheduled = false;
      _followClosingBottomStep(animate: false);
    });
  }

  void _settleClosingBottomVisible() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followClosingBottomStep(animate: true);
    });
  }

  void _followClosingBottomStep({required bool animate}) {
    if (!mounted ||
        _autoScrollYieldedToUser ||
        !_scrollController.hasClients ||
        !widget.controller.isClosingExpanded) {
      return;
    }
    final cardBox =
        _closingCardKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportBox =
        _listViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (cardBox == null ||
        viewportBox == null ||
        !cardBox.hasSize ||
        !viewportBox.hasSize) {
      return;
    }
    final cardBottom =
        cardBox.localToGlobal(Offset(0, cardBox.size.height)).dy;
    final viewportBottom =
        viewportBox.localToGlobal(Offset(0, viewportBox.size.height)).dy;
    final overflow = cardBottom - (viewportBottom - 12.0);
    if (overflow <= 0.5) {
      return;
    }
    final pos = _scrollController.position;
    final target = (pos.pixels + overflow).clamp(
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
          duration: const Duration(milliseconds: 180),
          curve: DayPulseMotion.easeOutCubic,
        ),
      );
    } else {
      _scrollController.jumpTo(target);
    }
  }

  void _animateScrollReturnAfterCollapse() {
    if (!mounted ||
        _autoScrollYieldedToUser ||
        !_scrollController.hasClients) {
      return;
    }
    final returnOffset = _scrollOffsetBeforeExpand ?? 0.0;
    final pos = _scrollController.position;
    final target = returnOffset.clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if ((pos.pixels - target).abs() <= 0.5) {
      return;
    }
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _scrollController.jumpTo(target);
    } else {
      unawaited(
        _scrollController.animateTo(
          target,
          duration: DayPulseMotion.collapse,
          curve: DayPulseMotion.standard,
        ),
      );
    }
  }

  void _settleScrollAfterCollapsed() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _autoScrollYieldedToUser ||
          !_scrollController.hasClients ||
          widget.controller.isClosingExpanded) {
        _scrollOffsetBeforeExpand = null;
        return;
      }
      final returnOffset = _scrollOffsetBeforeExpand ?? 0.0;
      _scrollOffsetBeforeExpand = null;
      final pos = _scrollController.position;
      final target =
          returnOffset.clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((pos.pixels - target).abs() <= 0.5) {
        return;
      }
      final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
      if (reduce) {
        _scrollController.jumpTo(target);
      } else {
        unawaited(
          _scrollController.animateTo(
            target,
            duration: const Duration(milliseconds: 150),
            curve: DayPulseMotion.standard,
          ),
        );
      }
    });
  }

  void _syncControllersFromRecord() {
    final c = widget.controller;
    if (!c.isInitialized || _lastSyncedRevision == c.textSyncRevision) {
      return;
    }
    _lastSyncedRevision = c.textSyncRevision;
    final record = c.currentRecord;
    _isSyncingControllers = true;
    try {
      if (_noteController.text != record.note) {
        _noteController.value = TextEditingValue(
          text: record.note,
          selection: TextSelection.collapsed(offset: record.note.length),
        );
      }
      if (_keywordsController.text != record.keywords) {
        _keywordsController.value = TextEditingValue(
          text: record.keywords,
          selection: TextSelection.collapsed(offset: record.keywords.length),
        );
      }
    } finally {
      _isSyncingControllers = false;
    }
  }

  void _syncStudyTicker() {
    final running = widget.controller.isStudyTimerRunning;
    if (running && _studyTicker == null) {
      _studyTicker = Timer.periodic(const Duration(seconds: 15), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    } else if (!running && _studyTicker != null) {
      _studyTicker?.cancel();
      _studyTicker = null;
    }
  }

  void _dismissKeyboard() {
    FocusScope.of(context).unfocus();
  }

  void _dismissNotice() {
    _noticeController.dismiss();
  }

  void _showMessage(
    String message, {
    Duration duration = const Duration(seconds: 2),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (!mounted) {
      return;
    }
    _noticeController.show(
      message,
      duration: duration,
      actionLabel: actionLabel,
      onAction: onAction,
    );
  }

  Future<void> _runGuarded(Future<void> Function() task) async {
    if (_isActionBusy) {
      return;
    }
    _isActionBusy = true;
    try {
      await task();
    } finally {
      _isActionBusy = false;
    }
  }

  String _formatDateHeader(String dateKey) {
    final dt = parseDateKey(dateKey);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final week = _weekdayNames[dt.weekday - 1];
    return '$mm-$dd $week';
  }

  Future<String?> _pickTime24h({
    String? initialHm,
    required String helpText,
  }) async {
    TimeOfDay initialTime;
    if (initialHm != null && isValidTimeString(initialHm)) {
      initialTime = TimeOfDay(
        hour: int.parse(initialHm.substring(0, 2)),
        minute: int.parse(initialHm.substring(3, 5)),
      );
    } else {
      final now = DateTime.now();
      initialTime = TimeOfDay(hour: now.hour, minute: now.minute);
    }

    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: helpText,
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked == null) {
      return null;
    }
    final h = picked.hour.toString().padLeft(2, '0');
    final m = picked.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _openDateCalendarPicker() async {
    _dismissKeyboard();
    unawaited(HapticFeedback.heavyImpact());
    final today = parseDateKey(widget.controller.todayKey);
    final current = parseDateKey(widget.controller.selectedDateKey);
    final picked = await showDatePicker(
      context: context,
      initialDate: current.isAfter(today) ? today : current,
      firstDate: DateTime(2020, 1, 1),
      lastDate: today,
      locale: const Locale('zh', 'CN'),
    );
    if (picked != null) {
      _dismissNotice();
      await widget.controller.selectDate(formatDateKey(picked));
    }
  }

  Future<void> _handleCardTap(TimeNode node) async {
    _dismissKeyboard();
    await _runGuarded(() async {
      final res = await widget.controller.handleCardTap(node);
      if (!mounted) {
        return;
      }
      switch (res.outcome) {
        case CardTapOutcome.punchedNow:
          unawaited(HapticFeedback.mediumImpact());
          _showMessage(
            '已记录 ${node.label} ${res.recordedTime}',
            duration: const Duration(seconds: 3),
            actionLabel: '撤销',
            onAction: () {
              unawaited(HapticFeedback.lightImpact());
              unawaited(widget.controller.undoLastNodeAction());
            },
          );
        case CardTapOutcome.alreadyFilledHint:
          unawaited(HapticFeedback.selectionClick());
          _showMessage('长按可修改或清除');
        case CardTapOutcome.openTimePickerForBackfill:
          unawaited(HapticFeedback.selectionClick());
          final hm = await _pickTime24h(
            helpText: '补录 ${node.label}',
          );
          if (hm != null && mounted) {
            await widget.controller.setNodeTime(node, hm);
            unawaited(HapticFeedback.lightImpact());
          }
      }
    });
  }

  Future<void> _handleCardLongPress(TimeNode node) async {
    _dismissKeyboard();
    unawaited(HapticFeedback.heavyImpact());
    final currentVal = widget.controller.currentRecord.timeOf(node);
    final colors = DayPulseColors.of(context);

    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '${node.label} · ${currentVal ?? '未记录'}',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceSecondary.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SheetActionRow(
                        label: currentVal == null ? '录入时间' : '修改时间',
                        color: colors.accent,
                        onTap: () => Navigator.of(sheetContext).pop('edit'),
                      ),
                      if (currentVal != null) ...[
                        const Divider(height: 0.5),
                        SheetActionRow(
                          label: '清除该时间',
                          color: colors.destructive,
                          onTap: () => Navigator.of(sheetContext).pop('clear'),
                        ),
                      ],
                    ],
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
        );
      },
    );

    if (!mounted || action == null) {
      return;
    }

    if (action == 'edit') {
      final hm = await _pickTime24h(
        initialHm: currentVal,
        helpText: '修改 ${node.label}',
      );
      if (hm != null && mounted) {
        await widget.controller.setNodeTime(node, hm);
        unawaited(HapticFeedback.lightImpact());
      }
    } else if (action == 'clear') {
      final cleared = await widget.controller.clearNodeTime(node);
      if (cleared && mounted) {
        unawaited(HapticFeedback.lightImpact());
        _showMessage(
          '已清除 ${node.label} $currentVal',
          duration: const Duration(seconds: 3),
          actionLabel: '撤销',
          onAction: () {
            unawaited(HapticFeedback.lightImpact());
            unawaited(widget.controller.undoLastNodeAction());
          },
        );
      }
    }
  }

  Future<void> _openDayTypePicker() async {
    _dismissKeyboard();
    unawaited(HapticFeedback.selectionClick());
    final colors = DayPulseColors.of(context);
    final record = widget.controller.currentRecord;
    final defaultType = DayType.defaultForDateKey(record.date);

    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '日类型（星期默认：${defaultType.label}）',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceSecondary.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < DayType.values.length; i++) ...[
                        if (i > 0) const Divider(height: 0.5),
                        SheetCheckRow(
                          label: DayType.values[i].label,
                          selected: record.effectiveDayType == DayType.values[i],
                          accentColor: colors.accent,
                          textColor: colors.textPrimary,
                          onTap: () => Navigator.of(sheetContext)
                              .pop(DayType.values[i].code),
                        ),
                      ],
                      if (record.dayType != null) ...[
                        const Divider(height: 0.5),
                        SheetActionRow(
                          label: '恢复默认（${defaultType.label}）',
                          color: colors.accent,
                          onTap: () => Navigator.of(sheetContext).pop('default'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (!mounted || selected == null) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    if (selected == 'default') {
      await widget.controller.setDayType(null);
    } else {
      final type = DayType.tryFromCode(selected);
      if (type != null) {
        await widget.controller.setDayType(type);
      }
    }
  }

  Future<void> _openManualStudyEditor() async {
    _dismissKeyboard();
    unawaited(HapticFeedback.selectionClick());
    final current = widget.controller.currentRecord.studyMinutes;
    final inputController = TextEditingController(
      text: current?.toString() ?? '',
    );

    final result = await showModalBottomSheet<int?>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) {
        final colors = DayPulseColors.of(sheetContext);
        final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                '自学时长（分钟）',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: inputController,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  fontFeatures: kTabularFigures,
                ),
                decoration: const InputDecoration(
                  hintText: '输入分钟数（如 45）',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: [15, 30, 60].map((delta) {
                  return ActionChip(
                    label: Text('+$delta 分钟'),
                    onPressed: () {
                      final base =
                          int.tryParse(inputController.text.trim()) ?? 0;
                      final next = (base + delta).clamp(0, 1440);
                      inputController.text = '$next';
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(-1),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.destructive,
                    ),
                    child: const Text('清除'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.of(sheetContext).pop(),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final parsed = int.tryParse(inputController.text.trim());
                      if (parsed == null) {
                        Navigator.of(sheetContext).pop(-1);
                      } else {
                        Navigator.of(sheetContext).pop(parsed.clamp(0, 1440));
                      }
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    inputController.dispose();
    if (!mounted || result == null) {
      return;
    }
    await widget.controller.setStudyMinutes(result < 0 ? null : result);
    unawaited(HapticFeedback.lightImpact());
  }

  Future<void> _handleStudyTimerAction() async {
    _dismissKeyboard();
    await _runGuarded(() async {
      if (!widget.controller.isStudyTimerRunning) {
        await widget.controller.startStudyTimer();
        unawaited(HapticFeedback.mediumImpact());
        return;
      }
      if (widget.controller.isStudyTimerOverLimit) {
        await _showOverLimitStudyDialog();
        return;
      }
      final res = await widget.controller.stopStudyTimer();
      if (res.stopped && mounted) {
        unawaited(HapticFeedback.mediumImpact());
        _showMessage('已累加自学 ${res.addedMinutes} 分钟');
      }
    });
  }

  Future<void> _checkOverLimitStudyTimer() async {
    if (!mounted ||
        _overLimitDialogVisible ||
        !widget.controller.isStudyTimerOverLimit) {
      return;
    }
    await _showOverLimitStudyDialog();
  }

  Future<void> _showOverLimitStudyDialog() async {
    if (_overLimitDialogVisible || !mounted) {
      return;
    }
    final elapsed = widget.controller.activeStudyElapsed;
    if (elapsed == null) {
      return;
    }
    _overLimitDialogVisible = true;
    try {
      final totalMinutes = elapsed.inMinutes;
      final hours = totalMinutes ~/ 60;
      final mins = totalMinutes % 60;

      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('自学计时提醒'),
            content: Text(
              '计时已持续 $hours 小时 $mins 分钟，请选择处理方式。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('discard'),
                child: const Text('丢弃'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop('manual'),
                child: const Text('手动输入分钟'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop('actual'),
                child: Text('按实际累计（$totalMinutes 分钟）'),
              ),
            ],
          );
        },
      );

      if (!mounted || choice == null) {
        return;
      }

      if (choice == 'actual') {
        final res = await widget.controller.stopStudyTimer();
        if (res.stopped && mounted) {
          _showMessage('已累加自学 ${res.addedMinutes} 分钟');
        }
      } else if (choice == 'discard') {
        await widget.controller.discardStudyTimer();
        if (mounted) {
          _showMessage('已丢弃本次计时');
        }
      } else if (choice == 'manual') {
        final manual = await _askManualStudyMinutesForTimer();
        if (manual != null && mounted) {
          final res =
              await widget.controller.resolveStudyTimerWithManualMinutes(manual);
          if (res.stopped && mounted) {
            _showMessage('已累加自学 ${res.addedMinutes} 分钟');
          }
        }
      }
    } finally {
      _overLimitDialogVisible = false;
    }
  }

  Future<int?> _askManualStudyMinutesForTimer() async {
    final textCtrl = TextEditingController();
    final picked = await showDialog<int>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('输入本次自学分钟'),
          content: TextField(
            controller: textCtrl,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            decoration: const InputDecoration(hintText: '分钟数'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () {
                final val = int.tryParse(textCtrl.text.trim());
                if (val == null) {
                  return;
                }
                Navigator.of(dialogContext).pop(val.clamp(0, 1440));
              },
              child: const Text('确认'),
            ),
          ],
        );
      },
    );
    textCtrl.dispose();
    return picked;
  }

  Future<void> _handleMainButtonTap() async {
    final rec = widget.controller.mainButtonRecommendation;
    switch (rec.kind) {
      case MainButtonKind.hidden:
        return;
      case MainButtonKind.punchNode:
        if (rec.node != null) {
          await _handleCardTap(rec.node!);
        }
      case MainButtonKind.studyTimer:
        await _handleStudyTimerAction();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    final c = widget.controller;
    final record = c.currentRecord;
    final metrics = c.currentMetrics;
    final rec = c.mainButtonRecommendation;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          _buildTopBar(colors, c, record),
          _buildIncompleteBadge(colors, c),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 2),
            child: _buildSummaryLine(colors, c, metrics),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Center(
                child: AnimatedBuilder(
                  animation: _noticeController,
                  builder: (context, _) {
                    return FloatingNoticeCapsule(
                      bannerKey: const ValueKey<String>(
                        'floating_notice_banner',
                      ),
                      notice: _noticeController.current,
                      onDismiss: _noticeController.dismiss,
                    );
                  },
                ),
              ),
            ),
          ),
          Expanded(
            child: Container(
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
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                  children: [
                    if (!c.isViewingToday && c.isStudyTimerRunning) ...[
                      _buildRunningTimerBanner(colors, c),
                      const SizedBox(height: 14),
                    ],
                    if (c.isRestOrLeaveView)
                      _buildRestOrLeaveCard(colors, c, record)
                    else
                      _buildNodeGrid(colors, c, record, metrics, rec),
                    const SizedBox(height: 14),
                    _buildClosingSection(colors, c, record),
                  ],
                ),
              ),
            ),
          ),
          if (rec.kind != MainButtonKind.hidden)
            _buildBottomPrimaryButton(colors, c, rec),
        ],
      ),
    );
  }

  Widget _buildTopBar(
    DayPulseColors colors,
    TodayController c,
    DayRecord record,
  ) {
    final isToday = c.isViewingToday;
    final headerText = _formatDateHeader(c.selectedDateKey);

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      child: Row(
        children: [
          ExpandedTapTarget(
            semanticLabel: '前一天',
            onTap: () {
              _dismissKeyboard();
              _dismissNotice();
              unawaited(HapticFeedback.selectionClick());
              unawaited(c.goPreviousDay());
            },
            child: Icon(
              Icons.chevron_left_rounded,
              size: 24,
              color: colors.textPrimary,
            ),
          ),
          Expanded(
            child: ExpandedTapTarget(
              semanticLabel: isToday ? '长按选择日期' : '回到今天，长按选择日期',
              onTap: () {
                if (!isToday) {
                  _dismissKeyboard();
                  _dismissNotice();
                  unawaited(HapticFeedback.selectionClick());
                  unawaited(c.goToday());
                }
              },
              onLongPress: _openDateCalendarPicker,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.center,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      headerText,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                        color: colors.textPrimary,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (isToday) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accentSoft,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '今天',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: colors.accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          ExpandedTapTarget(
            semanticLabel: '后一天',
            enabled: c.canGoNextDay,
            onTap: () {
              _dismissKeyboard();
              _dismissNotice();
              unawaited(HapticFeedback.selectionClick());
              unawaited(c.goNextDay());
            },
            child: Icon(
              Icons.chevron_right_rounded,
              size: 24,
              color: c.canGoNextDay
                  ? colors.textPrimary
                  : colors.textTertiary.withValues(alpha: 0.4),
            ),
          ),
          const SizedBox(width: 2),
          ExpandedTapTarget(
            semanticLabel: '切换日类型',
            minWidth: 48,
            onTap: _openDayTypePicker,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: colors.border, width: 0.5),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    record.effectiveDayType.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 15,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
    );
  }

  Widget _buildIncompleteBadge(DayPulseColors colors, TodayController c) {
    final count = c.incompleteDaysCount;
    if (count == 0) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      child: Center(
        child: ExpandedTapTarget(
          key: const ValueKey<String>('incomplete_days_badge'),
          minHeight: 36,
          semanticLabel: '$count 天未完成，点击跳至最近未完成日期',
          onTap: () async {
            _dismissKeyboard();
            _dismissNotice();
            unawaited(HapticFeedback.selectionClick());
            final target = await c.jumpToLatestIncompleteDay();
            if (target != null && mounted) {
              _showMessage('已跳至 ${_formatDateHeader(target)}');
            }
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: colors.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colors.border, width: 0.5),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6.5,
                  height: 6.5,
                  decoration: BoxDecoration(
                    color: colors.destructive,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '$count 天未完成',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.textPrimary,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 15,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryLine(
    DayPulseColors colors,
    TodayController c,
    DayMetrics metrics,
  ) {
    final commuteText = formatDuration(metrics.commuteMinutes);
    final netText = formatDuration(metrics.netWorkMinutes);
    final estBadge = metrics.showLunchEstimateBadge ? '(估)' : '';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        '通勤 $commuteText  ·  净工时 $netText$estBadge',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          color: colors.textSecondary,
          fontWeight: FontWeight.w500,
          fontFeatures: kTabularFigures,
        ),
      ),
    );
  }

  Widget _buildRunningTimerBanner(
    DayPulseColors colors,
    TodayController c,
  ) {
    return GestureDetector(
      onTap: () {
        _dismissKeyboard();
        _dismissNotice();
        unawaited(HapticFeedback.selectionClick());
        unawaited(c.goToday());
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: colors.runningSoft,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: colors.running,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '自学计时中 · 已 ${c.activeStudyElapsedMinutes} 分钟 · 返回今天',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary,
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRestOrLeaveCard(
    DayPulseColors colors,
    TodayController c,
    DayRecord record,
  ) {
    final prefix = c.isViewingToday ? '今天' : '当天';
    final label = record.effectiveDayType.label;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.border, width: 0.5),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '$prefix是$label日',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary,
              ),
            ),
          ),
          ExpandedTapTarget(
            minHeight: 48,
            onTap: () {
              unawaited(HapticFeedback.selectionClick());
              unawaited(c.setDayType(DayType.work));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '切回工作日',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: colors.accent,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNodeGrid(
    DayPulseColors colors,
    TodayController c,
    DayRecord record,
    DayMetrics metrics,
    MainButtonRecommendation rec,
  ) {
    const pairs = <(TimeNode, TimeNode)>[
      (TimeNode.leaveHome, TimeNode.arriveWork),
      (TimeNode.lunchStart, TimeNode.lunchEnd),
      (TimeNode.leaveWork, TimeNode.arriveHome),
    ];

    return Column(
      children: [
        for (var row = 0; row < pairs.length; row++) ...[
          if (row > 0) const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildNodeCard(
                  colors: colors,
                  c: c,
                  record: record,
                  metrics: metrics,
                  rec: rec,
                  node: pairs[row].$1,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildNodeCard(
                  colors: colors,
                  c: c,
                  record: record,
                  metrics: metrics,
                  rec: rec,
                  node: pairs[row].$2,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildNodeCard({
    required DayPulseColors colors,
    required TodayController c,
    required DayRecord record,
    required DayMetrics metrics,
    required MainButtonRecommendation rec,
    required TimeNode node,
  }) {
    final value = record.timeOf(node);
    final isRecommended = c.isViewingToday &&
        rec.kind == MainButtonKind.punchNode &&
        rec.node == node;
    final hasOrderWarning = metrics.orderWarningNodes.contains(node);
    final isLunchWarning = metrics.lunchIncomplete &&
        (node == TimeNode.lunchStart || node == TimeNode.lunchEnd);
    final hasWarningBorder = hasOrderWarning || isLunchWarning;
    final plusOne = showsPlusOne(node, value);

    final Color borderColor;
    final double borderWidth;
    if (hasWarningBorder) {
      borderColor = colors.warning;
      borderWidth = 1.2;
    } else if (isRecommended) {
      borderColor = colors.accent;
      borderWidth = 1.2;
    } else {
      borderColor = colors.border;
      borderWidth = 0.5;
    }

    String? badgeText;
    bool badgeIsWarning = false;
    if (hasOrderWarning) {
      badgeText = '顺序异常';
      badgeIsWarning = true;
    } else if (isLunchWarning && value != null) {
      badgeText = '不完整';
      badgeIsWarning = true;
    } else if (plusOne) {
      badgeText = '+1';
    }

    return PressableScale(
      child: GestureDetector(
        key: ValueKey<String>('node_card_${node.code}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => _handleCardTap(node),
        onLongPress: () => _handleCardLongPress(node),
        child: Container(
          constraints: const BoxConstraints(minHeight: 86),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: borderColor, width: borderWidth),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text(
                    node.label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: isRecommended ? colors.accent : colors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  if (badgeText != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: badgeIsWarning
                            ? colors.warningSoft
                            : colors.surfaceSecondary,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: badgeIsWarning
                              ? colors.warning
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                value ?? '—',
                style: TextStyle(
                  fontSize: 24,
                  height: 1.1,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                  color: value != null ? colors.textPrimary : colors.textTertiary,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildClosingSection(
    DayPulseColors colors,
    TodayController c,
    DayRecord record,
  ) {
    final expanded = c.isClosingExpanded;
    final noteLen = record.note.trim().length;
    final studyText =
        record.studyMinutes != null ? '${record.studyMinutes}m' : '--';
    const selectableTags = <TaskTag>[
      TaskTag.routine,
      TaskTag.core,
      TaskTag.mixed,
    ];

    return Container(
      key: _closingCardKey,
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
              key: const ValueKey<String>('closing_header_toggle'),
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (expanded) {
                  _dismissKeyboard();
                }
                unawaited(HapticFeedback.selectionClick());
                c.toggleClosingExpanded();
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: DayPulseMotion.fast,
                          switchInCurve: DayPulseMotion.standard,
                          switchOutCurve: DayPulseMotion.standard,
                          layoutBuilder: (currentChild, previousChildren) {
                            return Stack(
                              alignment: Alignment.centerLeft,
                              children: [
                                ...previousChildren,
                                ?currentChild,
                              ],
                            );
                          },
                          child: expanded
                              ? Text(
                                  '记录收尾',
                                  key: const ValueKey<String>(
                                    'closing_title_text',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: colors.textSecondary,
                                  ),
                                )
                              : Text(
                                  '分类 ${record.taskTag.label} · 备注 $noteLen 字 · 自学 $studyText',
                                  key: const ValueKey<String>(
                                    'closing_summary_text',
                                  ),
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: colors.textSecondary,
                                    fontFeatures: kTabularFigures,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0.0,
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
            visible: expanded,
            maintainChild: true,
            onExpandTick: _scheduleFollowClosingBottom,
            onExpanded: _settleClosingBottomVisible,
            onCollapsed: _settleScrollAfterCollapsed,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Divider(color: colors.border, height: 0.5),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        '分类',
                        style: TextStyle(
                          fontSize: 13,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: selectableTags.map((tag) {
                            final selected = record.taskTag == tag;
                            return Tooltip(
                              message: tag.tooltip,
                              triggerMode: TooltipTriggerMode.longPress,
                              child: ChoiceChip(
                                label: Text(tag.label),
                                selected: selected,
                                showCheckmark: false,
                                materialTapTargetSize:
                                    MaterialTapTargetSize.padded,
                                labelStyle: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  color: selected
                                      ? colors.accent
                                      : colors.textPrimary,
                                ),
                                selectedColor: colors.accentSoft,
                                backgroundColor: colors.surfaceSecondary,
                                side: BorderSide(
                                  color: selected
                                      ? colors.accent
                                      : Colors.transparent,
                                  width: 1,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                onSelected: (_) {
                                  _dismissKeyboard();
                                  unawaited(HapticFeedback.selectionClick());
                                  unawaited(c.toggleTaskTag(tag));
                                },
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _noteController,
                    minLines: 1,
                    maxLines: 3,
                    keyboardType: TextInputType.multiline,
                    style: TextStyle(fontSize: 14, color: colors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: '备注',
                      hintText: '补充今日事项与过程记录',
                    ),
                    onChanged: (value) {
                      if (!_isSyncingControllers) {
                        c.onNoteChanged(value);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _keywordsController,
                    minLines: 1,
                    maxLines: 3,
                    keyboardType: TextInputType.multiline,
                    style: TextStyle(fontSize: 14, color: colors.textPrimary),
                    decoration: const InputDecoration(
                      labelText: '关键词',
                      hintText: '例如：脚本, 串口, 自动化',
                    ),
                    onChanged: (value) {
                      if (!_isSyncingControllers) {
                        c.onKeywordsChanged(value);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: ExpandedTapTarget(
                          minHeight: 48,
                          semanticLabel: '手动输入自学分钟',
                          onTap: _openManualStudyEditor,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '自学',
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    color: colors.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  record.studyMinutes != null
                                      ? '${record.studyMinutes} 分钟'
                                      : '--',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: record.studyMinutes != null
                                        ? colors.textPrimary
                                        : colors.textTertiary,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 14,
                                  color: colors.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (c.isViewingToday)
                        ExpandedTapTarget(
                          minHeight: 48,
                          semanticLabel:
                              c.isStudyTimerRunning ? '停止自学计时' : '开始自学计时',
                          onTap: _handleStudyTimerAction,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.isStudyTimerRunning
                                  ? colors.runningSoft
                                  : colors.surfaceSecondary,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (c.isStudyTimerRunning) ...[
                                  Container(
                                    width: 7,
                                    height: 7,
                                    decoration: BoxDecoration(
                                      color: colors.running,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Text(
                                  c.isStudyTimerRunning
                                      ? '停止 · ${c.activeStudyElapsedMinutes}m'
                                      : '开始计时',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: c.isStudyTimerRunning
                                        ? colors.running
                                        : colors.textPrimary,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPrimaryButton(
    DayPulseColors colors,
    TodayController c,
    MainButtonRecommendation rec,
  ) {
    final bool isStudy = rec.kind == MainButtonKind.studyTimer;
    final bool isRunning = isStudy && c.isStudyTimerRunning;

    final Color bgColor;
    final Color fgColor;
    final String label;

    if (!isStudy) {
      bgColor = colors.accent;
      fgColor = Colors.white;
      label = '打卡：${rec.node!.label}';
    } else if (isRunning) {
      bgColor = colors.surface;
      fgColor = colors.textPrimary;
      label = '停止自学 · 已 ${c.activeStudyElapsedMinutes} 分钟';
    } else {
      bgColor = colors.textPrimary;
      fgColor = colors.surface;
      label = '开始自学';
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: PressableScale(
        child: GestureDetector(
          key: const ValueKey<String>('primary_action_button'),
          behavior: HitTestBehavior.opaque,
          onTap: _handleMainButtonTap,
          child: Container(
            height: 56,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(14),
              border: isRunning
                  ? Border.all(color: colors.running, width: 1.2)
                  : null,
            ),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (isRunning) ...[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colors.running,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: fgColor,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
