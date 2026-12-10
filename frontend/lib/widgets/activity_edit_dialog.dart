import 'package:flutter/material.dart';
import '../models/notification_preferences.dart';
import 'lightyear_orbit.dart';

/// Datos mostrados y editados en el diálogo de creación o edición de actividad.
class ActivityDialogData {
  final String title;
  final String? description;
  final String type;
  final String? priority;
  final String? date;
  final String? time;
  final String status;
  final List<int>? notificationOffsets;
  final bool isNew;

  ActivityDialogData({
    required this.title,
    this.description,
    required this.type,
    this.priority,
    this.date,
    this.time,
    required this.status,
    this.notificationOffsets,
    this.isNew = false,
  });

  factory ActivityDialogData.empty({
    String defaultType = 'task',
    List<int>? defaultOffsets,
  }) {
    return ActivityDialogData(
      title: '',
      description: '',
      type: defaultType,
      priority: null,
      date: null,
      time: null,
      status: 'pending',
      notificationOffsets: defaultOffsets,
      isNew: true,
    );
  }
}

class ActivityEditDialog extends StatefulWidget {
  final ActivityDialogData item;
  final Color primaryColor;
  final TypeNotificationDefaults? typeDefaults;

  const ActivityEditDialog({
    super.key,
    required this.item,
    this.primaryColor = const Color(0xFF5C4EE5),
    this.typeDefaults,
  });

  @override
  State<ActivityEditDialog> createState() => _ActivityEditDialogState();
}

class _ActivityEditDialogState extends State<ActivityEditDialog> {
  final _formKey = GlobalKey<FormState>();
  final _titleFieldKey = GlobalKey<FormFieldState<String>>();
  bool _offsetsEdited = false;
  String? _offsetError;

  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  late final TextEditingController _customAmountController;

  late String _selectedType;
  late String? _selectedPriority;
  late String? _selectedDate;
  late String? _selectedTime;
  late String _selectedStatus;
  late List<int> _selectedOffsets;
  NotificationUnit _selectedUnit = NotificationUnit.minutes;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.item.title);
    _descController = TextEditingController(text: widget.item.description ?? '');
    _customAmountController = TextEditingController(text: '30');

    _selectedType = widget.item.type;
    _selectedPriority = widget.item.priority;
    _selectedDate = widget.item.date;
    _selectedTime = widget.item.time;
    _selectedStatus = widget.item.status;

    // Carga offsets propios del ítem o toma los del tipo de actividad si no vienen definidos.
    final defaults = widget.typeDefaults ?? TypeNotificationDefaults();
    final initialOffsets = widget.item.notificationOffsets ??
        defaults.offsetsForType(_selectedType);
    _selectedOffsets = List<int>.from(initialOffsets)..sort((a, b) => b.compareTo(a));
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _customAmountController.dispose();
    super.dispose();
  }

  IconData _getTypeIcon() {
    switch (_selectedType) {
      case 'task':
        return Icons.task_alt;
      case 'reminder':
        return Icons.alarm;
      case 'event':
      default:
        return Icons.event;
    }
  }

  void _addOffsetMinutes(int minutes) {
    if (minutes < 0) return;
    if (_selectedOffsets.contains(minutes)) return;
    setState(() {
      _offsetsEdited = true;
      _offsetError = null;
      _selectedOffsets.add(minutes);
      _selectedOffsets.sort((a, b) => b.compareTo(a));
    });
  }

  void _addCustomOffset() {
    final raw = int.tryParse(_customAmountController.text.trim());
    if (raw == null ||
        raw < 0 ||
        raw > 2147483647 ~/ _selectedUnit.minutesMultiplier) {
      setState(() => _offsetError = 'Escribe un número entero válido, desde cero.');
      return;
    }
    final offset = NotificationOffset.fromValue(raw, _selectedUnit);
    if (_selectedOffsets.contains(offset.minutes)) {
      setState(() => _offsetError = 'Ya agregaste un aviso con esa anticipación.');
      return;
    }
    _addOffsetMinutes(offset.minutes);
  }

  void _removeOffset(int minutes) {
    setState(() {
      _offsetsEdited = true;
      _selectedOffsets.remove(minutes);
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    DateTime initial = now;
    if (_selectedDate != null && _selectedDate!.isNotEmpty) {
      final parsed = DateTime.tryParse(_selectedDate!);
      if (parsed != null) initial = parsed;
    }

    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: initial.year < 2020 ? DateTime(initial.year) : DateTime(2020),
      lastDate: initial.year >= 2035
          ? DateTime(initial.year, 12, 31)
          : DateTime(2035, 12, 31),
    );

    if (picked != null && mounted) {
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() {
        _selectedDate = '${picked.year}-$m-$d';
      });
    }
  }

  Future<void> _pickTime() async {
    TimeOfDay initial = TimeOfDay.now();
    final parts = _selectedTime?.split(':');
    if (parts != null && parts.length >= 2) {
      final hour = int.tryParse(parts[0]);
      final minute = int.tryParse(parts[1]);
      if (hour != null && hour >= 0 && hour < 24 &&
          minute != null && minute >= 0 && minute < 60) {
        initial = TimeOfDay(hour: hour, minute: minute);
      }
    }

    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );

    if (picked != null && mounted) {
      final h = picked.hour.toString().padLeft(2, '0');
      final m = picked.minute.toString().padLeft(2, '0');
      setState(() {
        _selectedTime = '$h:$m';
      });
    }
  }

  void _save() {
    if (!_formKey.currentState!.validate()) {
      final field = _titleFieldKey.currentContext;
      if (field != null) {
        Scrollable.ensureVisible(field, alignment: 0.15);
      }
      return;
    }

    final newTitle = _titleController.text.trim();
    if (newTitle.isEmpty) return;

    Navigator.of(context).pop({
      'title': newTitle,
      'description': _descController.text.trim().isEmpty
          ? null
          : _descController.text.trim(),
      'type': _selectedType,
      'priority': _selectedType == 'task' ? _selectedPriority : null,
      'date': _selectedDate,
      'time': _selectedTime,
      'status': _selectedStatus,
      'notification_offsets': List<int>.from(_selectedOffsets),
    });
  }

  InputDecoration _field(String label) => InputDecoration(
    labelText: label,
    border: const OutlineInputBorder(),
  );

  Widget _section(String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }

  Widget _activityFields() {
    return _section('Datos de la actividad', [
      TextFormField(
        key: _titleFieldKey,
        controller: _titleController,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: _field('Título'),
        validator: (value) => value == null || value.trim().isEmpty
            ? 'Escribe un título'
            : null,
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        value: _selectedType,
        isExpanded: true,
        decoration: _field('Tipo de actividad'),
        items: const [
          DropdownMenuItem(value: 'task', child: Text('Tarea')),
          DropdownMenuItem(value: 'reminder', child: Text('Recordatorio')),
          DropdownMenuItem(value: 'event', child: Text('Evento')),
        ],
        onChanged: (type) {
          if (type == null || type == _selectedType) return;
          setState(() {
            _selectedType = type;
            if (type != 'task') _selectedPriority = null;
            if (!_offsetsEdited && widget.item.notificationOffsets == null) {
              final defaults = widget.typeDefaults ?? TypeNotificationDefaults();
              _selectedOffsets = [...defaults.offsetsForType(type)]
                ..sort((a, b) => b.compareTo(a));
            }
          });
        },
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: _descController,
        textCapitalization: TextCapitalization.sentences,
        minLines: 2,
        maxLines: 5,
        decoration: _field('Descripción (opcional)'),
      ),
      if (_selectedType == 'task') ...[
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: const ['high', 'medium', 'low'].contains(_selectedPriority)
              ? _selectedPriority
              : 'none',
          isExpanded: true,
          decoration: _field('Prioridad'),
          items: const [
            DropdownMenuItem(value: 'none', child: Text('Sin prioridad')),
            DropdownMenuItem(value: 'high', child: Text('Alta')),
            DropdownMenuItem(value: 'medium', child: Text('Media')),
            DropdownMenuItem(value: 'low', child: Text('Baja')),
          ],
          onChanged: (value) => setState(() {
            _selectedPriority = value == 'none' ? null : value;
          }),
        ),
      ],
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        value: _selectedStatus,
        isExpanded: true,
        decoration: _field('Estado'),
        items: const [
          DropdownMenuItem(value: 'pending', child: Text('Pendiente')),
          DropdownMenuItem(value: 'completed', child: Text('Completada')),
          DropdownMenuItem(value: 'cancelled', child: Text('Cancelada')),
        ],
        onChanged: (value) {
          if (value != null) setState(() => _selectedStatus = value);
        },
      ),
    ]);
  }

  Widget _scheduleControl({
    required IconData icon,
    required String label,
    required VoidCallback onPick,
    VoidCallback? onClear,
    String? clearLabel,
  }) {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: onPick,
            icon: Icon(icon),
            label: Text(label, textAlign: TextAlign.center),
          ),
        ),
        if (onClear != null)
          IconButton(
            tooltip: clearLabel,
            onPressed: onClear,
            icon: const Icon(Icons.close),
          ),
      ],
    );
  }

  Widget _scheduleFields() {
    final time = _selectedTime;
    final timeLabel = time == null
        ? 'Elegir hora'
        : RegExp(r'^\d{2}:\d{2}').stringMatch(time) ?? time;
    return _section('Agenda', [
      _scheduleControl(
        icon: Icons.calendar_today_outlined,
        label: _selectedDate ?? 'Elegir fecha',
        onPick: _pickDate,
        onClear: _selectedDate == null ? null : () => setState(() => _selectedDate = null),
        clearLabel: 'Quitar fecha',
      ),
      const SizedBox(height: 6),
      _scheduleControl(
        icon: Icons.schedule_rounded,
        label: timeLabel,
        onPick: _pickTime,
        onClear: time == null ? null : () => setState(() => _selectedTime = null),
        clearLabel: 'Quitar hora',
      ),
    ]);
  }

  Widget _customOffsetFields() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final amount = TextField(
          controller: _customAmountController,
          keyboardType: TextInputType.number,
          onChanged: (_) {
            if (_offsetError != null) setState(() => _offsetError = null);
          },
          decoration: _field('Cantidad'),
        );
        final unit = DropdownButtonFormField<NotificationUnit>(
          value: _selectedUnit,
          isExpanded: true,
          decoration: _field('Unidad'),
          items: [
            for (final unit in NotificationUnit.values)
              DropdownMenuItem(
                value: unit,
                child: Text(unit.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (unit) {
            if (unit == null) return;
            setState(() {
              _selectedUnit = unit;
              _offsetError = null;
            });
          },
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (constraints.maxWidth >= 270 * scale)
              Row(
                children: [
                  Expanded(child: amount),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: unit),
                ],
              )
            else ...[
              amount,
              const SizedBox(height: 8),
              unit,
            ],
            if (_offsetError case final error?) ...[
              const SizedBox(height: 8),
              Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _addCustomOffset,
                icon: const Icon(Icons.add),
                label: const Text('Añadir aviso'),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _notificationFields() {
    const shortcuts = <int, String>{
      0: 'Al momento',
      30: '30 min',
      60: '1 hora',
      1440: '1 día',
      2880: '2 días',
      10080: '1 semana',
    };
    return _section('Avisos', [
      if (_selectedDate == null)
        const Text('Elige una fecha para que se puedan enviar los avisos.')
      else if (_selectedTime == null)
        const Text('Si dejas la hora vacía, los avisos toman las 09:00 como referencia.'),
      if (_selectedOffsets.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text('Sin avisos seleccionados'),
        )
      else
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final minutes in _selectedOffsets)
                Chip(
                  label: Text(NotificationOffset(minutes).formatLabel()),
                  deleteButtonTooltipMessage: 'Quitar aviso',
                  onDeleted: () => _removeOffset(minutes),
                ),
            ],
          ),
        ),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final entry in shortcuts.entries)
            ActionChip(
              avatar: const Icon(Icons.add, size: 16),
              label: Text(entry.value),
              onPressed: _selectedOffsets.contains(entry.key)
                  ? null
                  : () => _addOffsetMinutes(entry.key),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _customOffsetFields(),
    ]);
  }

  Widget _actions(Color? accent) {
    return OverflowBar(
      alignment: MainAxisAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _save,
          style: accent == null
              ? null
              : FilledButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
          child: Text(widget.item.isNew ? 'Agregar actividad' : 'Guardar cambios'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = theme.brightness == Brightness.light ? widget.primaryColor : null;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 880),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final wide = constraints.maxWidth >= 690 * scale;
            final pinActions = constraints.maxHeight >= 450 * scale;
            final actions = _actions(accent);
            final details = _activityFields();
            final agenda = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _scheduleFields(),
                const SizedBox(height: 12),
                _notificationFields(),
              ],
            );
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              LightyearEmblem(icon: _getTypeIcon()),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  widget.item.isNew ? 'Nueva actividad' : 'Editar actividad',
                                  style: theme.textTheme.titleLarge,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (wide)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: details),
                                const SizedBox(width: 12),
                                Expanded(child: agenda),
                              ],
                            )
                          else ...[
                            details,
                            const SizedBox(height: 12),
                            agenda,
                          ],
                          if (!pinActions) ...[
                            const SizedBox(height: 16),
                            actions,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (pinActions)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                    child: SizedBox(width: double.infinity, child: actions),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
