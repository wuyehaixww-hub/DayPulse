import 'dart:async';

import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Immutable payload displayed inside [FloatingNoticeCapsule].
class FloatingNoticeData {
  const FloatingNoticeData({
    required this.id,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final int id;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Independent-Timer notice controller immune to Material SnackBar accessibility lock (DP-003).
class FloatingNoticeController extends ChangeNotifier {
  FloatingNoticeData? _current;
  Timer? _timer;
  int _seq = 0;
  bool _disposed = false;

  FloatingNoticeData? get current => _current;

  void show(
    String message, {
    Duration duration = const Duration(seconds: 2),
    String? actionLabel,
    VoidCallback? onAction,
  }) {
    if (_disposed) {
      return;
    }
    _timer?.cancel();
    final seq = ++_seq;
    _current = FloatingNoticeData(
      id: seq,
      message: message,
      actionLabel: actionLabel,
      onAction: onAction,
    );
    notifyListeners();
    _timer = Timer(duration, () {
      if (!_disposed && _current?.id == seq) {
        _current = null;
        notifyListeners();
      }
    });
  }

  void dismiss() {
    _timer?.cancel();
    _timer = null;
    if (_current != null) {
      _current = null;
      if (!_disposed) {
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}

/// Non-displacing Apple-style floating notice capsule (DP-003).
class FloatingNoticeCapsule extends StatelessWidget {
  const FloatingNoticeCapsule({
    super.key,
    required this.notice,
    required this.onDismiss,
    this.bannerKey,
  });

  final FloatingNoticeData? notice;
  final VoidCallback onDismiss;
  final Key? bannerKey;

  @override
  Widget build(BuildContext context) {
    final current = notice;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final capsuleBg =
        isDark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, -0.15),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: current == null
          ? const SizedBox.shrink(key: ValueKey<String>('notice_empty'))
          : Center(
              key: ValueKey<String>('notice_wrap_${current.id}'),
              child: Dismissible(
                key: ValueKey<String>('notice_${current.id}'),
                direction: DismissDirection.horizontal,
                onDismissed: (_) => onDismiss(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: current.actionLabel == null ? onDismiss : null,
                  child: Container(
                    key: bannerKey,
                    constraints: const BoxConstraints(minHeight: 38),
                    padding: EdgeInsets.fromLTRB(
                      14,
                      0,
                      current.actionLabel != null ? 4 : 14,
                      0,
                    ),
                    decoration: BoxDecoration(
                      color: capsuleBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.5,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: isDark ? 0.35 : 0.14,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Text(
                              current.message,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                color: Color(0xFFF2F2F7),
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                        ),
                        if (current.actionLabel != null) ...[
                          const SizedBox(width: 4),
                          ExpandedTapTarget(
                            minWidth: 56,
                            minHeight: 38,
                            semanticLabel: current.actionLabel,
                            onTap: () {
                              final cb = current.onAction;
                              onDismiss();
                              cb?.call();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Text(
                                current.actionLabel!,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF64D2FF),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Standard modal bottom-sheet grab handle.
class SheetDragHandle extends StatelessWidget {
  const SheetDragHandle({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    return Container(
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: colors.border,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

/// Standard centered action row inside an Apple-style grouped bottom sheet.
class SheetActionRow extends StatelessWidget {
  const SheetActionRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.color,
    required this.onTap,
  });

  final String label;
  final String? subtitle;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    return PressableScale(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: color,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textTertiary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Standard checkmark row inside an Apple-style grouped bottom sheet.
class SheetCheckRow extends StatelessWidget {
  const SheetCheckRow({
    super.key,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.textColor,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accentColor;
  final Color textColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  color: selected ? accentColor : textColor,
                ),
              ),
              const Spacer(),
              if (selected)
                Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: accentColor,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
