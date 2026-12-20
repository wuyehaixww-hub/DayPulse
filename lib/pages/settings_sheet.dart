import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../logic/calc.dart';
import '../logic/today_controller.dart';
import '../models/day_record.dart';
import '../models/settings.dart';
import '../theme/app_theme.dart';

/// Pure validation for [Settings] parameters (PRD §4.5).
String? validateSettings(Settings settings) {
  if (!isValidDateKey(settings.startDate)) {
    return '起始日期格式无效';
  }
  if (toMin(settings.lunchStart) >= toMin(settings.lunchEnd)) {
    return '午休结束时间须晚于午休开始时间';
  }
  if (toMin(settings.workStart) >= toMin(settings.workEnd)) {
    return '工作日下班时间须晚于标准上班时间';
  }
  if (settings.lateAlertDays < 1 || settings.lateAlertDays > 31) {
    return '晚走警戒天数须在 1 至 31 之间';
  }
  return null;
}

/// Opens the V2 schedule settings bottom sheet and returns `true` if saved.
Future<bool> showSettingsSheet(
  BuildContext context, {
  required TodayController controller,
}) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => SettingsSheet(controller: controller),
  );
  return saved ?? false;
}

/// Schedule & alert-threshold editor bottom sheet (PRD §4.5).
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.controller,
  });

  final TodayController controller;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late Settings _draft;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _draft = widget.controller.settings;
  }

  Future<void> _pickStartDate() async {
    unawaited(HapticFeedback.selectionClick());
    final initial = parseDateKey(_draft.startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2035, 12, 31),
      locale: const Locale('zh', 'CN'),
    );
    if (picked != null && mounted) {
      setState(() {
        _draft = _draft.copyWith(startDate: formatDateKey(picked));
      });
    }
  }

  Future<void> _pickTime({
    required String title,
    required String currentHm,
    required ValueChanged<String> onSelected,
  }) async {
    unawaited(HapticFeedback.selectionClick());
    final initialTime = TimeOfDay(
      hour: int.parse(currentHm.substring(0, 2)),
      minute: int.parse(currentHm.substring(3, 5)),
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: title,
      initialEntryMode: TimePickerEntryMode.dial,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child!,
        );
      },
    );
    if (picked != null && mounted) {
      final hh = picked.hour.toString().padLeft(2, '0');
      final mm = picked.minute.toString().padLeft(2, '0');
      setState(() {
        onSelected('$hh:$mm');
      });
    }
  }

  void _stepLateAlertDays(int delta) {
    final next = (_draft.lateAlertDays + delta).clamp(1, 31);
    if (next == _draft.lateAlertDays) {
      return;
    }
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _draft = _draft.copyWith(lateAlertDays: next);
    });
  }

  void _resetDefaults() {
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _draft = const Settings.defaults();
    });
  }

  Future<void> _save() async {
    if (_saving || validateSettings(_draft) != null) {
      return;
    }
    setState(() {
      _saving = true;
    });
    try {
      await widget.controller.updateSettings(_draft);
      unawaited(HapticFeedback.lightImpact());
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    final validationError = validateSettings(_draft);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                color: colors.border,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Row(
                children: [
                  ExpandedTapTarget(
                    semanticLabel: '取消',
                    onTap: () => Navigator.of(context).pop(false),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '取消',
                        style: TextStyle(
                          fontSize: 15,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '设置',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  ExpandedTapTarget(
                    key: const ValueKey<String>('settings_save_button'),
                    semanticLabel: '保存设置',
                    enabled: validationError == null && !_saving,
                    onTap: _save,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(
                        '保存',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: (validationError == null && !_saving)
                              ? colors.accent
                              : colors.textTertiary,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: colors.border, height: 0.5),
            if (validationError != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: colors.warningSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: colors.warning,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        validationError,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.warning,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                children: [
                  _SectionHeader(label: '周期', colors: colors),
                  _SettingsGroupCard(
                    colors: colors,
                    children: [
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_startDate'),
                        label: '起始日期',
                        value: _draft.startDate,
                        colors: colors,
                        onTap: _pickStartDate,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _SectionHeader(label: '标准作息', colors: colors),
                  _SettingsGroupCard(
                    colors: colors,
                    children: [
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_workStart'),
                        label: '标准上班',
                        subtitle: '仅展示备用',
                        value: _draft.workStart,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '标准上班',
                          currentHm: _draft.workStart,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(workStart: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_lunchStart'),
                        label: '午休开始',
                        value: _draft.lunchStart,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '午休开始',
                          currentHm: _draft.lunchStart,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(lunchStart: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_lunchEnd'),
                        label: '午休结束',
                        value: _draft.lunchEnd,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '午休结束',
                          currentHm: _draft.lunchEnd,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(lunchEnd: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_workEnd'),
                        label: '工作日下班',
                        value: _draft.workEnd,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '工作日下班',
                          currentHm: _draft.workEnd,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(workEnd: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_halfDayEnd'),
                        label: '半天下班',
                        value: _draft.halfDayEnd,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '半天下班',
                          currentHm: _draft.halfDayEnd,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(halfDayEnd: v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _SectionHeader(label: '提醒阈值', colors: colors),
                  _SettingsGroupCard(
                    colors: colors,
                    children: [
                      _SettingValueRow(
                        key: const ValueKey<String>('setting_lateThreshold'),
                        label: '工作日晚走阈值',
                        value: _draft.lateThreshold,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '工作日晚走阈值',
                          currentHm: _draft.lateThreshold,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(lateThreshold: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      _SettingValueRow(
                        key: const ValueKey<String>(
                          'setting_halfDayLateThreshold',
                        ),
                        label: '半天晚走阈值',
                        value: _draft.halfDayLateThreshold,
                        colors: colors,
                        onTap: () => _pickTime(
                          title: '半天晚走阈值',
                          currentHm: _draft.halfDayLateThreshold,
                          onSelected: (v) =>
                              _draft = _draft.copyWith(halfDayLateThreshold: v),
                        ),
                      ),
                      const Divider(height: 0.5),
                      Padding(
                        key: const ValueKey<String>('setting_lateAlertDays'),
                        padding: const EdgeInsets.fromLTRB(14, 4, 8, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '晚走警戒天数',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            ExpandedTapTarget(
                              key: const ValueKey<String>(
                                'setting_lateAlertDays_dec',
                              ),
                              minWidth: 44,
                              minHeight: 44,
                              semanticLabel: '减少晚走警戒天数',
                              enabled: _draft.lateAlertDays > 1,
                              onTap: () => _stepLateAlertDays(-1),
                              child: Icon(
                                Icons.remove_circle_outline_rounded,
                                size: 20,
                                color: _draft.lateAlertDays > 1
                                    ? colors.accent
                                    : colors.textTertiary,
                              ),
                            ),
                            SizedBox(
                              width: 48,
                              child: Text(
                                '${_draft.lateAlertDays} 天',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ),
                            ExpandedTapTarget(
                              key: const ValueKey<String>(
                                'setting_lateAlertDays_inc',
                              ),
                              minWidth: 44,
                              minHeight: 44,
                              semanticLabel: '增加晚走警戒天数',
                              enabled: _draft.lateAlertDays < 31,
                              onTap: () => _stepLateAlertDays(1),
                              child: Icon(
                                Icons.add_circle_outline_rounded,
                                size: 20,
                                color: _draft.lateAlertDays < 31
                                    ? colors.accent
                                    : colors.textTertiary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _SettingsGroupCard(
                    colors: colors,
                    children: [
                      PressableScale(
                        child: GestureDetector(
                          key: const ValueKey<String>('setting_reset_defaults'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _resetDefaults,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Center(
                              child: Text(
                                '恢复默认设置',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w500,
                                  color: colors.destructive,
                                ),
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
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.label,
    required this.colors,
  });

  final String label;
  final DayPulseColors colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({
    required this.colors,
    required this.children,
  });

  final DayPulseColors colors;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: colors.surfaceSecondary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _SettingValueRow extends StatelessWidget {
  const _SettingValueRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.value,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final String value;
  final DayPulseColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return PressableScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 15,
                          color: colors.textPrimary,
                        ),
                      ),
                      if (subtitle != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textTertiary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: colors.textSecondary,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.textTertiary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
