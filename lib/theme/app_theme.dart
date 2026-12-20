import 'package:flutter/material.dart';

/// Tabular numeral feature for aligned timestamps and durations.
const List<FontFeature> kTabularFigures = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// Semantic Apple-inspired color tokens supporting light and dark modes.
@immutable
class DayPulseColors extends ThemeExtension<DayPulseColors> {
  const DayPulseColors({
    required this.canvas,
    required this.surface,
    required this.surfaceSecondary,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.accentSoft,
    required this.warning,
    required this.warningSoft,
    required this.destructive,
    required this.running,
    required this.runningSoft,
  });

  static const DayPulseColors light = DayPulseColors(
    canvas: Color(0xFFF2F2F7),
    surface: Color(0xFFFFFFFF),
    surfaceSecondary: Color(0xFFEBEBF0),
    border: Color(0xFFE5E5EA),
    textPrimary: Color(0xFF1C1C1E),
    textSecondary: Color(0xFF6E6E73),
    textTertiary: Color(0xFFAEAEB2),
    accent: Color(0xFF007AFF),
    accentSoft: Color(0x14007AFF),
    warning: Color(0xFFFF9500),
    warningSoft: Color(0x14FF9500),
    destructive: Color(0xFFFF3B30),
    running: Color(0xFF34C759),
    runningSoft: Color(0x1434C759),
  );

  static const DayPulseColors dark = DayPulseColors(
    canvas: Color(0xFF000000),
    surface: Color(0xFF1C1C1E),
    surfaceSecondary: Color(0xFF2C2C2E),
    border: Color(0xFF38383A),
    textPrimary: Color(0xFFF2F2F7),
    textSecondary: Color(0xFF98989D),
    textTertiary: Color(0xFF636366),
    accent: Color(0xFF0A84FF),
    accentSoft: Color(0x1F0A84FF),
    warning: Color(0xFFFF9F0A),
    warningSoft: Color(0x1FFF9F0A),
    destructive: Color(0xFFFF453A),
    running: Color(0xFF30D158),
    runningSoft: Color(0x1F30D158),
  );

  final Color canvas;
  final Color surface;
  final Color surfaceSecondary;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color accent;
  final Color accentSoft;
  final Color warning;
  final Color warningSoft;
  final Color destructive;
  final Color running;
  final Color runningSoft;

  static DayPulseColors of(BuildContext context) {
    return Theme.of(context).extension<DayPulseColors>() ?? light;
  }

  @override
  DayPulseColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceSecondary,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? accentSoft,
    Color? warning,
    Color? warningSoft,
    Color? destructive,
    Color? running,
    Color? runningSoft,
  }) {
    return DayPulseColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      warning: warning ?? this.warning,
      warningSoft: warningSoft ?? this.warningSoft,
      destructive: destructive ?? this.destructive,
      running: running ?? this.running,
      runningSoft: runningSoft ?? this.runningSoft,
    );
  }

  @override
  DayPulseColors lerp(ThemeExtension<DayPulseColors>? other, double t) {
    if (other is! DayPulseColors) {
      return this;
    }
    return DayPulseColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceSecondary:
          Color.lerp(surfaceSecondary, other.surfaceSecondary, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningSoft: Color.lerp(warningSoft, other.warningSoft, t)!,
      destructive: Color.lerp(destructive, other.destructive, t)!,
      running: Color.lerp(running, other.running, t)!,
      runningSoft: Color.lerp(runningSoft, other.runningSoft, t)!,
    );
  }
}

/// Application Material 3 themes with restrained Apple-inspired aesthetics.
class AppTheme {
  const AppTheme._();

  static ThemeData get light => _build(Brightness.light, DayPulseColors.light);
  static ThemeData get dark => _build(Brightness.dark, DayPulseColors.dark);

  static ThemeData _build(Brightness brightness, DayPulseColors colors) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: brightness,
      surface: colors.surface,
    ).copyWith(
      primary: colors.accent,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      error: colors.destructive,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.canvas,
      extensions: <ThemeExtension<dynamic>>[colors],
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 0.5,
        space: 0.5,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2C2C2E) : const Color(0xFF1C1C1E),
        contentTextStyle: const TextStyle(
          color: Color(0xFFF2F2F7),
          fontSize: 14,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: const Color(0xFF64D2FF),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceSecondary,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 11,
        ),
        hintStyle: TextStyle(
          color: colors.textTertiary,
          fontSize: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.accent, width: 1),
        ),
      ),
    );
  }
}

/// Subtle Apple-like press scale feedback without interfering with gesture arenas.
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = 0.97,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) {
      return;
    }
    setState(() {
      _pressed = value;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: (widget.enabled && _pressed) ? widget.pressedScale : 1.0,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Ensures compact visual controls maintain an accessible >= 48dp hit target.
class ExpandedTapTarget extends StatelessWidget {
  const ExpandedTapTarget({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.minWidth = 48,
    this.minHeight = 48,
    this.semanticLabel,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double minWidth;
  final double minHeight;
  final String? semanticLabel;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: enabled && (onTap != null || onLongPress != null),
      enabled: enabled,
      label: semanticLabel,
      child: PressableScale(
        enabled: enabled && (onTap != null || onLongPress != null),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: minWidth,
              minHeight: minHeight,
            ),
            child: Center(
              widthFactor: 1.0,
              heightFactor: 1.0,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Motion durations and easing curves adapted from verified mobile motion tokens.
abstract final class DayPulseMotion {
  static const Duration fast = Duration(milliseconds: 150);
  static const Duration moderate = Duration(milliseconds: 260);
  static const Duration collapse = Duration(milliseconds: 230);
  static const Duration scrollFollow = Duration(milliseconds: 220);

  static const Curve standard = Cubic(0.2, 0, 0, 1);
  static const Curve standardDecelerate = Cubic(0, 0, 0, 1);
  static const Curve easeOutCubic = Curves.easeOutCubic;
}

/// Smooth vertical reveal transition using `SizeTransition` + `FadeTransition`
/// (avoids `AnimatedSize` relayout churn on form fields and long text).
class RevealTransition extends StatefulWidget {
  const RevealTransition({
    super.key,
    required this.visible,
    required this.child,
    this.expandDuration = DayPulseMotion.moderate,
    this.collapseDuration = DayPulseMotion.collapse,
    this.maintainChild = true,
    this.onExpandTick,
    this.onExpanded,
    this.onCollapsed,
  });

  final bool visible;
  final Widget child;
  final Duration expandDuration;
  final Duration collapseDuration;
  final bool maintainChild;
  final VoidCallback? onExpandTick;
  final VoidCallback? onExpanded;
  final VoidCallback? onCollapsed;

  @override
  State<RevealTransition> createState() => _RevealTransitionState();
}

class _RevealTransitionState extends State<RevealTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.expandDuration,
    reverseDuration: widget.collapseDuration,
  )..value = widget.visible ? 1.0 : 0.0;

  late final Animation<double> _sizeFactor = CurvedAnimation(
    parent: _controller,
    curve: DayPulseMotion.standardDecelerate,
    reverseCurve: DayPulseMotion.standard,
  );

  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: DayPulseMotion.standard,
    reverseCurve: DayPulseMotion.standard,
  );

  bool _reduceMotion = false;
  late bool _showChild = widget.visible || widget.maintainChild;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handleTick);
    _controller.addStatusListener(_handleStatus);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce == _reduceMotion) {
      return;
    }
    _reduceMotion = reduce;
    if (reduce) {
      _showChild = widget.visible || widget.maintainChild;
      _controller.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant RevealTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible == widget.visible) {
      return;
    }
    if (_reduceMotion) {
      _showChild = widget.visible || widget.maintainChild;
      _controller.value = widget.visible ? 1.0 : 0.0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        if (widget.visible) {
          widget.onExpanded?.call();
        } else {
          widget.onCollapsed?.call();
        }
      });
      return;
    }
    if (widget.visible) {
      _showChild = true;
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  void _handleTick() {
    if (widget.visible && _controller.isAnimating) {
      widget.onExpandTick?.call();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      widget.onExpanded?.call();
    } else if (status == AnimationStatus.dismissed) {
      if (!widget.maintainChild && _showChild && mounted) {
        setState(() {
          _showChild = false;
        });
      }
      widget.onCollapsed?.call();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTick);
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizeTransition(
      axis: Axis.vertical,
      alignment: Alignment.topCenter,
      sizeFactor: _sizeFactor,
      child: _showChild
          ? IgnorePointer(
              ignoring: !widget.visible,
              child: ExcludeSemantics(
                excluding: !widget.visible,
                child: FadeTransition(
                  opacity: _opacity,
                  child: widget.child,
                ),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
