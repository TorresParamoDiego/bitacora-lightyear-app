const usageMonths = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];

String monthKey(DateTime d) =>
    "${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}";
String monthTitle(DateTime d) => '${usageMonths[d.month - 1]} ${d.year}';
String spaceLabel(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  if (bytes < 1073741824) return '${(bytes / 1048576).toStringAsFixed(3)} MiB';
  return '${(bytes / 1073741824).toStringAsFixed(3)} GiB';
}

String audioLabel(num minutes) {
  final s = (minutes * 60).round();
  if (s == 0 && minutes > 0) return '< 1 s';
  if (s < 60) return '$s s';
  return [
    if (s >= 3600) '${s ~/ 3600} h',
    if (s ~/ 60 % 60 != 0) '${s ~/ 60 % 60} min',
    if (s % 60 != 0) '${s % 60} s',
  ].join(' ');
}

class MonthlyUsage {
  MonthlyUsage._(this.month, this.minutes, this._values);
  final DateTime month;
  final num minutes;
  final Map<String, int> _values;
  int operator [](String key) => _values[key]!;
  static const fields = [
    'bytes_actuales',
    'bytes_guardados_mes',
    'bytes_vinculados_al_corte',
    'audios_procesados',
    'analisis_ia',
    'analisis_completados',
    'respuestas_ia',
    'tokens_entrada',
    'tokens_salida',
    'solicitudes_fallidas',
    'rutas_sin_tamano',
    'sin_tamano_al_corte',
    'guardados_sin_tamano',
    'analisis_sin_respuesta_ia',
  ];
  factory MonthlyUsage.parse(Object? json, {DateTime? requested}) {
    if (json is! Map<String, dynamic>) throw const FormatException();
    final raw = json['mes'];
    final date = raw is String ? DateTime.tryParse(raw) : null;
    if (date == null ||
        raw != '${monthKey(date)}-01' ||
        (requested != null && monthKey(date) != monthKey(requested)))
      throw const FormatException();
    final minutes = json['minutos_audio'];
    if (minutes is! num || !minutes.isFinite || minutes < 0)
      throw const FormatException();
    final values = <String, int>{};
    for (final key in fields) {
      final n = json[key];
      if (n is! num || !n.isFinite || n < 0 || n != n.toInt())
        throw const FormatException();
      values[key] = n.toInt();
    }
    return MonthlyUsage._(DateTime.utc(date.year, date.month), minutes, values);
  }
}
