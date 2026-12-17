import 'dart:async';

import '../services/frame_summary.dart';

import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/material.dart';

import 'voice_recorder_screen.dart';
import 'activities_screen.dart';
import 'transcriptions_screen.dart';
import 'user_profile_screen.dart';

enum HomeTab { activities, calendar, recorder, history, profile }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.initialTab = HomeTab.recorder});
  final HomeTab initialTab;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late HomeTab _tab = widget.initialTab;
  bool get _agenda => _tab == HomeTab.activities || _tab == HomeTab.calendar;
  late bool _visitedAgenda = _agenda;
  int _refresh = 0;
  late bool _visitedHistory = _tab == HomeTab.history;
  late bool _showCalendar = _tab == HomeTab.calendar;

  @override
  void initState() {
    super.initState();
    if (kProfileMode)
      SchedulerBinding.instance.addTimingsCallback(_measureFrames);
  }

  @override
  void dispose() {
    if (kProfileMode)
      SchedulerBinding.instance.removeTimingsCallback(_measureFrames);
    _flushTimer?.cancel();
    _flush();
    super.dispose();
  }

  FrameSummary _summary = FrameSummary();
  double _hz = 60;
  Timer? _flushTimer;

  void _flush() {
    if (_summary.count == 0) return;
    debugPrint(_summary.report(_hz));
    _summary = FrameSummary();
  }

  void _measureFrames(List<FrameTiming> frames) {
    if (!mounted || frames.isEmpty) return;
    final rate = View.of(context).display.refreshRate;
    final hz = rate > 0 ? rate : 60.0;
    if (hz != _hz) _flush();
    _hz = hz;
    for (final frame in frames) {
      _summary.record(
        frame.buildDuration.inMicroseconds,
        frame.rasterDuration.inMicroseconds,
        hz,
      );
      if (_summary.count == 120) _flush();
    }
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(seconds: 2), _flush);
  }

  void _select(HomeTab next) {
    if (_tab == next) return;
    if (kProfileMode) debugPrint('Navegación | ${_tab.name} → ${next.name}');
    final wasAgenda = _agenda;
    setState(() {
      _tab = next;
      if (_tab == HomeTab.history) _visitedHistory = true;
      if (_agenda) _showCalendar = _tab == HomeTab.calendar;
      if (_agenda && !wasAgenda) {
        if (_visitedAgenda) _refresh++;
        _visitedAgenda = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: switch (_tab) {
          HomeTab.activities || HomeTab.calendar => 0,
          HomeTab.recorder => 1,
          HomeTab.history => 2,
          HomeTab.profile => 3,
        },
        children: [
          if (_visitedAgenda)
            ActivitiesScreen(
              refreshVersion: _refresh,
              calendarMode: _showCalendar,
              active: _agenda,
            )
          else
            const SizedBox.shrink(),
          TickerMode(
            enabled: _tab == HomeTab.recorder,
            child: const VoiceRecorderScreen(),
          ),
          if (_visitedHistory)
            TickerMode(
              enabled: _tab == HomeTab.history,
              child: TranscriptionsScreen(
                active: _tab == HomeTab.history,
                onRecord: () => _select(HomeTab.recorder),
              ),
            )
          else
            const SizedBox.shrink(),
          if (_tab == HomeTab.profile)
            const UserProfileScreen()
          else
            const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: Material(
        color: Theme.of(context).colorScheme.surface,
        elevation: 0,
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Row(
                children: [
                  _button(
                    HomeTab.activities,
                    'Actividades',
                    Icons.checklist_rounded,
                  ),
                  _button(
                    HomeTab.calendar,
                    'Calendario',
                    Icons.calendar_month_rounded,
                  ),
                  _button(HomeTab.recorder, 'Grabar', Icons.mic_rounded),
                  _button(HomeTab.history, 'Historial', Icons.history_rounded),
                  _button(
                    HomeTab.profile,
                    'Perfil',
                    Icons.person_outline_rounded,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _button(HomeTab tab, String label, IconData icon) {
    final colors = Theme.of(context).colorScheme;
    final selected = _tab == tab;
    final mic = tab == HomeTab.recorder;
    final color = selected || mic ? colors.primary : colors.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => _select(tab),
          borderRadius: BorderRadius.circular(20),
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 48,
                    child: Center(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        width: mic ? 48 : 44,
                        height: mic ? 48 : 32,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(30),
                          color: mic
                              ? const Color(0xff5844df)
                              : selected
                              ? colors.primaryContainer
                              : Colors.transparent,
                          border: mic
                              ? Border.all(
                                  color: selected
                                      ? const Color(0xffc7bbff)
                                      : Colors.transparent,
                                  width: 3,
                                )
                              : null,
                          boxShadow: mic
                              ? [
                                  BoxShadow(
                                    color: const Color(
                                      0xff6143ed,
                                    ).withValues(alpha: selected ? .34 : .16),
                                    blurRadius: 10,
                                  ),
                                ]
                              : null,
                        ),
                        child: Icon(
                          icon,
                          size: mic ? 27 : 23,
                          color: mic
                              ? Colors.white
                              : selected
                              ? colors.onPrimaryContainer
                              : color,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        color: color,
                        fontWeight: selected
                            ? FontWeight.bold
                            : FontWeight.w500,
                      ),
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
