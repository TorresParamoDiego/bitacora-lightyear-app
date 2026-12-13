import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/activity_series.dart';
import 'lightyear_orbit.dart';

Future<ActivitySeries?> editActivitySeries(BuildContext context, ActivitySeries series) {
  return showDialog<ActivitySeries>(
    context: context,
    builder: (_) => _SeriesEditor(series: series),
  );
}

class _SeriesEditor extends StatefulWidget {
  const _SeriesEditor({required this.series});
  final ActivitySeries series;

  @override
  State<_SeriesEditor> createState() => _SeriesEditorState();
}

class _SeriesEditorState extends State<_SeriesEditor> {
  late final _title = TextEditingController(text: widget.series.activity.title);
  late final _interval = TextEditingController(text: _amount(widget.series.intervalMinutes));
  late final _duration = TextEditingController(text: _amount(widget.series.durationMinutes));
  late final _occurrences = TextEditingController(text: widget.series.occurrences?.toString());
  late int _intervalUnit = _unit(widget.series.intervalMinutes, fallback: 60);
  late int _durationUnit = _unit(widget.series.durationMinutes, fallback: 1440);
  late bool _byDuration = widget.series.occurrences == null;
  late bool _continuation = widget.series.continuationReminder;
  late DateTime? _date = DateTime.tryParse(widget.series.activity.date ?? '');
  late TimeOfDay? _time = _parseTime(widget.series.activity.time);

  static int _unit(int? minutes, {int fallback = 1}) {
    if (minutes == null) return fallback;
    if (minutes % 1440 == 0) return 1440;
    return minutes % 60 == 0 ? 60 : 1;
  }

  static String _amount(int? minutes) =>
      minutes == null ? '' : (minutes ~/ _unit(minutes)).toString();

  static TimeOfDay? _parseTime(String? text) {
    final value = DateTime.tryParse('2000-01-01T${text ?? ''}:00Z');
    return value == null ? null : TimeOfDay(hour: value.hour, minute: value.minute);
  }

  ActivitySeries get _draft {
    final date = _date;
    final time = _time;
    final interval = int.tryParse(_interval.text);
    final duration = int.tryParse(_duration.text);
    return ActivitySeries(
      activity: widget.series.activity.copyWith(
        title: _title.text.trim(),
        date: () => date == null ? null : seriesDate(date),
        time: () => time == null
            ? null
            : seriesTime(DateTime.utc(2000, 1, 1, time.hour, time.minute)),
      ),
      intervalMinutes: interval == null ? null : interval * _intervalUnit,
      durationMinutes: _byDuration && duration != null ? duration * _durationUnit : null,
      occurrences: _byDuration ? null : int.tryParse(_occurrences.text),
      continuationReminder: _continuation,
    );
  }

  @override
  void dispose() {
    _title.dispose();
    _interval.dispose();
    _duration.dispose();
    _occurrences.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final initial = _date ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(initial.year < 2020 ? initial.year : 2020),
      lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
    );
    if (mounted && picked != null) setState(() => _date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _time ?? TimeOfDay.now(),
    );
    if (mounted && picked != null) setState(() => _time = picked);
  }

  Widget _quantity(TextEditingController controller, String label) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(7),
    ],
    onChanged: (_) => setState(() {}),
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
  );

  Widget _units(int unit, ValueChanged<int> onChange) =>
      DropdownButtonFormField<int>(
        value: unit,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Unidad', border: OutlineInputBorder()),
        items: const [
          DropdownMenuItem(value: 1, child: Text('Minutos')),
          DropdownMenuItem(value: 60, child: Text('Horas')),
          DropdownMenuItem(value: 1440, child: Text('Días (24 h)')),
        ],
        onChanged: (value) {
          if (value != null) setState(() => onChange(value));
        },
      );

  Widget _quantityWithUnit(TextEditingController controller, String label, int unit, ValueChanged<int> onChange) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _quantity(controller, label),
        const SizedBox(height: 8),
        _units(unit, onChange),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = _draft;
    final date = _date;
    return AlertDialog(
      scrollable: true,
      constraints: const BoxConstraints(maxWidth: 540),
      icon: const LightyearEmblem(icon: Icons.repeat_rounded),
      title: const Text('Configurar serie'),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Título', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            const Text('Inicio · Ciudad de México'),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(onPressed: _pickDate, child: Text(date == null ? 'Elegir fecha' : seriesDate(date))),
                OutlinedButton(onPressed: _pickTime, child: Text(_time?.format(context) ?? 'Elegir hora')),
              ],
            ),
            const SizedBox(height: 12),
            _quantityWithUnit(_interval, 'Repetir cada', _intervalUnit, (v) => _intervalUnit = v),
            const SizedBox(height: 12),
            DropdownButtonFormField<bool>(
              value: _byDuration,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Fin de la serie', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: true, child: Text('Por duración')),
                DropdownMenuItem(value: false, child: Text('Por número de actividades')),
              ],
              onChanged: (v) {
                if (v != null) setState(() => _byDuration = v);
              },
            ),
            const SizedBox(height: 8),
            if (_byDuration)
              _quantityWithUnit(_duration, 'Duración desde el inicio', _durationUnit, (v) => _durationUnit = v)
            else
              _quantity(_occurrences, 'Número total de actividades'),
            const SizedBox(height: 12),
            const Text('La primera actividad se crea a la hora de inicio. El intervalo mínimo es 1 minuto.'),
            if (draft.isReady) ...[
              const SizedBox(height: 12),
              ActivitySeriesPreview(series: draft),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Recordarme si necesito continuar esta serie'),
                value: _continuation,
                onChanged: (value) => setState(() => _continuation = value ?? false),
              ),
            ] else
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Completa el inicio, el intervalo y el fin. El intervalo y la duración admiten hasta 3,650 días, o puedes indicar hasta 1,000,000 de actividades.'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: draft.isReady ? () => Navigator.pop(context, draft) : null,
          child: const Text('Aplicar a la serie'),
        ),
      ],
    );
  }
}

class ActivitySeriesPreview extends StatelessWidget {
  const ActivitySeriesPreview({super.key, required this.series});
  final ActivitySeries series;

  @override
  Widget build(BuildContext context) {
    if (!series.isReady) {
      return const Text('Configura la fecha y hora de inicio, el intervalo y el fin de la serie.');
    }
    final count = series.count;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$count actividades · cada ${seriesIntervalLabel(series.intervalMinutes!)}'),
        Text('Primera · ${seriesMoment(series.at(0))}'),
        if (count > 1) Text('Última · ${seriesMoment(series.at(count - 1))}'),
        if (series.requestedCount > count)
          Text('Se crearán las primeras $count de ${series.requestedCount}. Puedes añadir un aviso para continuar.'),
        if (series.continuationReminder)
          Text('Aviso para continuar · ${seriesMoment(series.at(count))}'),
        if (count > 2)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Ver todos los horarios'),
            children: [
              for (var index = 0; index < count; index++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text('${index + 1}. ${seriesMoment(series.at(index))}'),
                ),
            ],
          ),
      ],
    );
  }
}
