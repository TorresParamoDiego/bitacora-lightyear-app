import 'activity_item.dart';

// La cuadrícula usa días civiles. Solo las fechas límite llevan hora local.
DateTime dayKey(DateTime day) => DateTime.utc(day.year, day.month, day.day);

DateTime agendaNow() => DateTime.now();

extension ActivitySchedule on ActivityItem {
  DateTime? get calendarDay {
    final raw = itemDate?.trim().split('T').first ?? '';
    if (raw.isEmpty) return null;
    final date = DateTime.tryParse('${raw}T00:00:00Z');
    if (date == null || date.toIso8601String().split('T').first != raw)
      return null;
    return date;
  }

  DateTime? get deadline {
    final day = calendarDay;
    if (day == null) return null;
    final clock = itemTime?.trim() ?? '';
    if (clock.isEmpty) {
      return DateTime(day.year, day.month, day.day + 1);
    }
    final match = RegExp(
      r'^([01]?\d|2[0-3]):([0-5]\d)(?::([0-5]\d)(?:\.\d+)?)?$',
    ).firstMatch(clock);
    if (match == null) return null;
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3] ?? '0'),
    );
  }

  String scheduleStatus(DateTime now) {
    final state = status?.trim().toLowerCase();
    if (state == 'completed' || state == 'cancelled') return state!;
    final due = deadline;
    if (due == null) return 'undated';
    return now.isBefore(due) ? 'pending' : 'overdue';
  }
}

DateTime shiftMonth(DateTime selected, int delta) {
  final first = DateTime.utc(selected.year, selected.month + delta);
  final days = DateTime.utc(first.year, first.month + 1, 0).day;
  return DateTime.utc(
    first.year,
    first.month,
    selected.day > days ? days : selected.day,
  );
}

Map<int, List<ActivityItem>> monthActivities(
  Iterable<ActivityItem> items,
  DateTime selected,
  Set<String> types,
  String status,
  DateTime now,
) {
  final groups = <int, List<ActivityItem>>{};
  for (final item in items) {
    if (!types.contains(item.type)) continue;
    final date = item.calendarDay;
    if (date == null ||
        date.year != selected.year ||
        date.month != selected.month)
      continue;
    if (status != 'all' && item.scheduleStatus(now) != status) continue;
    (groups[date.day] ??= []).add(item);
  }
  return groups;
}

/// Una sola agrupación por mes. El dueño la invalida al actualizar datos o vencer un plazo.
class MonthAgenda {
  (int, int, String, String)? _key;
  Map<int, List<ActivityItem>> _groups = {};
  final Set<int> _sortedDays = {};

  void invalidate() {
    _key = null;
    _groups = {};
    _sortedDays.clear();
  }

  Map<int, List<ActivityItem>> forDay(
    List<ActivityItem> items,
    DateTime selected,
    Set<String> types,
    String status,
    DateTime now,
  ) {
    final key = (
      selected.year,
      selected.month,
      (types.toList()..sort()).join(','),
      status,
    );
    if (key != _key) {
      _key = key;
      _groups = monthActivities(items, selected, types, status, now);
      _sortedDays.clear();
    }
    final entries = _groups[selected.day];
    if (entries != null &&
        entries.length > 1 &&
        _sortedDays.add(selected.day)) {
      final times = {
        for (final entry in entries) entry: entry.deadline ?? selected,
      };
      entries.sort((a, b) => times[a]!.compareTo(times[b]!));
    }
    return _groups;
  }
}
