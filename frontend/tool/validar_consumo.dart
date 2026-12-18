import '../lib/models/monthly_usage.dart';

void check(bool ok) {
  if (!ok) throw StateError('Resultado inesperado');
}

void main() {
  final sample = <String, dynamic>{
    for (final key in MonthlyUsage.fields) key: 0,
    'mes': '2026-12-01',
    'minutos_audio': 0.695,
    'audios_procesados': 2,
    'analisis_ia': 2,
    'bytes_actuales': (2.349 * 1048576).round(),
    'bytes_guardados_mes': (1.938 * 1048576).round(),
    'tokens_entrada': 1639,
    'tokens_salida': 617,
  };
  final usage = MonthlyUsage.parse(sample);
  check(spaceLabel(usage['bytes_actuales']) == '2.349 MiB');
  check(spaceLabel(usage['bytes_guardados_mes']) == '1.938 MiB');
  check(audioLabel(usage.minutes) == '42 s');
  check(audioLabel(60.5) == '1 h 30 s');
  check(audioLabel(0) == '0 s');
  check(monthTitle(usage.month) == 'Diciembre 2026');
  check(monthKey(DateTime.utc(2027, 0)) == '2026-12');
  check(monthTitle(DateTime.utc(2026, 13)) == 'Enero 2027');
  for (final row in [
    <String, dynamic>{},
    {...sample, 'mes': '2026-11-01'},
    {...sample, 'minutos_audio': -1},
    {...sample, 'analisis_ia': null},
  ]) {
    try {
      MonthlyUsage.parse(row, requested: usage.month);
      throw StateError('Aceptó una respuesta inválida');
    } on FormatException {
      continue;
    }
  }
  print('OK: formatos, cambio de año y respuestas incompletas o de otro mes');
}
