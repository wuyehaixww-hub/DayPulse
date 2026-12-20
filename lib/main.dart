import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import '../data/store.dart';
import '../logic/today_controller.dart';
import '../pages/stats_page.dart';
import '../pages/today_page.dart';
import '../theme/app_theme.dart';

void main() {
  runApp(const DayPulseApp());
}

/// Root Material 3 application shell for DayPulse.
class DayPulseApp extends StatelessWidget {
  const DayPulseApp({
    super.key,
    this.controller,
  });

  /// Optional injected controller for deterministic widget testing.
  final TodayController? controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DayPulse',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN')],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: DayPulseShell(controller: controller),
    );
  }
}

/// Top-level two-tab shell (`今日` / `统计`).
class DayPulseShell extends StatefulWidget {
  const DayPulseShell({
    super.key,
    this.controller,
  });

  final TodayController? controller;

  @override
  State<DayPulseShell> createState() => _DayPulseShellState();
}

class _DayPulseShellState extends State<DayPulseShell> {
  late final TodayController _controller;
  late final bool _ownsController;
  late final Future<void> _initFuture;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    if (widget.controller != null) {
      _controller = widget.controller!;
      _ownsController = false;
    } else {
      _controller = TodayController(
        repository: DayPulseRepository(SharedPrefsStore()),
      );
      _ownsController = true;
    }
    _initFuture = _controller.isInitialized
        ? Future<void>.value()
        : _controller.init();
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  Future<void> _switchTab(int index) async {
    if (_tabIndex == index) {
      return;
    }
    FocusScope.of(context).unfocus();
    unawaited(HapticFeedback.selectionClick());
    if (_tabIndex == 0) {
      await _controller.flushPendingText();
    }
    if (mounted) {
      setState(() {
        _tabIndex = index;
      });
    }
  }

  Future<void> _openDateOnTodayTab(String dateKey) async {
    await _controller.selectDate(dateKey);
    if (mounted) {
      setState(() {
        _tabIndex = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    return FutureBuilder<void>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            backgroundColor: colors.canvas,
            body: Center(
              child: CircularProgressIndicator(
                strokeWidth: 2.2,
                color: colors.accent,
              ),
            ),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            backgroundColor: colors.canvas,
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '数据加载异常：${snapshot.error}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
            ),
          );
        }

        return Scaffold(
          backgroundColor: colors.canvas,
          body: IndexedStack(
            index: _tabIndex,
            children: [
              TodayPage(controller: _controller),
              StatsPage(
                controller: _controller,
                onOpenDate: _openDateOnTodayTab,
              ),
            ],
          ),
          bottomNavigationBar: _AppleBottomBar(
            currentIndex: _tabIndex,
            onSelect: _switchTab,
          ),
        );
      },
    );
  }
}

class _AppleBottomBar extends StatelessWidget {
  const _AppleBottomBar({
    required this.currentIndex,
    required this.onSelect,
  });

  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(
          top: BorderSide(color: colors.border, width: 0.5),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 54,
          child: Row(
            children: [
              Expanded(
                child: _BottomBarItem(
                  icon: currentIndex == 0
                      ? Icons.today_rounded
                      : Icons.today_outlined,
                  label: '今日',
                  selected: currentIndex == 0,
                  onTap: () => onSelect(0),
                ),
              ),
              Expanded(
                child: _BottomBarItem(
                  icon: currentIndex == 1
                      ? Icons.bar_chart_rounded
                      : Icons.bar_chart_outlined,
                  label: '统计',
                  selected: currentIndex == 1,
                  onTap: () => onSelect(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BottomBarItem extends StatelessWidget {
  const _BottomBarItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = DayPulseColors.of(context);
    final color = selected ? colors.accent : colors.textSecondary;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22, color: color),
          const SizedBox(height: 2),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
