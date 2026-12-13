import 'extracted_item.dart';

const maxSeriesOccurrences = 16;
const maxSelectedSeries = 8;
const maxSeriesMinutes = 5256000;
const maxRequestedOccurrences = 1000000;

/// Propuesta editable de una serie. UTC se usa como referencia de calendario
/// para conservar la hora de Ciudad de México sin depender del reloj del equipo.
class ActivitySeries {
  const ActivitySeries({
    required this.activity,
    this.intervalMinutes,
    this.durationMinutes,
    this.occurrences,
    this.continuationReminder = false,
  });

  final ExtractedItem activity;
  final int? intervalMinutes;
  final int? durationMinutes;
  final int? occurrences;
  final bool continuationReminder;

  factory ActivitySeries.fromJson(Map<String, dynamic> json) => ActivitySeries(
    activity: ExtractedItem.fromJson(json['activity'] as Map<String, dynamic>),
    intervalMinutes: json['interval_minutes'] as int?,
    durationMinutes: json['duration_minutes'] as int?,
    occurrences: json['occurrences'] as int?,
  );

  DateTime? get start {
    final date = activity.date;
    final time = activity.time;
    if (date == null || time == null) return null;
    return DateTime.tryParse('${date}T${time}:00Z');
  }

  bool get isReady {
    final interval = intervalMinutes;
    final duration = durationMinutes;
    final count = occurrences;
    return start != null &&
        activity.title.trim().isNotEmpty &&
        interval != null && interval > 0 && interval <= maxSeriesMinutes &&
        ((duration != null && duration > 0 && duration <= maxSeriesMinutes && count == null) ||
         (count != null && count > 0 && count <= maxRequestedOccurrences && duration == null));
  }

  int get requestedCount => !isReady
      ? 0
      : occurrences ?? ((durationMinutes! - 1) ~/ intervalMinutes!) + 1;

  int get count => requestedCount > maxSeriesOccurrences
      ? maxSeriesOccurrences
      : requestedCount;

  DateTime at(int index) => start!.add(Duration(minutes: index * intervalMinutes!));

  Map<String, dynamic> toJson() => {
    'activity': activity.toJson(),
    'interval_minutes': intervalMinutes,
    'duration_minutes': durationMinutes,
    'occurrences': occurrences,
    'continuation_reminder': continuationReminder,
  };
}

String seriesDate(DateTime date) => date.toIso8601String().split('T').first;

String seriesTime(DateTime date) =>
    '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';

String seriesMoment(DateTime date) => '${date.day}/${date.month}/${date.year} · ${seriesTime(date)}';

String seriesIntervalLabel(int minutes) {
  if (minutes % 1440 == 0) {
    final days = minutes ~/ 1440;
    return days == 1 ? '1 día' : '$days días';
  }
  if (minutes % 60 == 0) {
    final hours = minutes ~/ 60;
    return hours == 1 ? '1 hora' : '$hours horas';
  }
  return minutes == 1 ? '1 minuto' : '$minutes minutos';
}
