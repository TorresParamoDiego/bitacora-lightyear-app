import '../services/account_cache.dart';

import 'package:flutter/material.dart';

import '../models/activity_item.dart';
import '../models/activity_schedule.dart';
import '../services/activities_api_service.dart';
import '../widgets/activity_edit_dialog.dart';
import '../widgets/lightyear_orbit.dart';
import '../models/notification_preferences.dart';
import '../services/notification_schedule_service.dart';

enum _DetailAction { refresh, delete }

class ActivityDetailScreen extends StatefulWidget {
  final String itemId;
  const ActivityDetailScreen({super.key, required this.itemId});

  @override
  State<ActivityDetailScreen> createState() => _ActivityDetailScreenState();
}

class _ActivityDetailScreenState extends State<ActivityDetailScreen> {
  final ActivitiesApiService _apiService = ActivitiesApiService();
  late Future<List<ActivityItem>> _futureActivities;
  late Future<List<ActivityItem>?> _local;
  bool _busy = false;
  TypeNotificationDefaults _typeDefaults = TypeNotificationDefaults();

  @override
  void initState() {
    super.initState();
    _loadData();
    _loadNotificationDefaults();
  }

  void _loadData() {
    setState(() {
      _local = AccountCache().activities();
      _futureActivities = _apiService.getActivities();
    });
  }

  Future<void> _loadNotificationDefaults() async {
    try {
      final defaults = await NotificationScheduleService.instance
          .loadTypeDefaults();

      if (!mounted) return;

      setState(() {
        _typeDefaults = defaults;
      });
    } catch (e) {
      debugPrint('Error cargando defaults de notificaciones: $e');
    }
  }

  Future<void> _toggleStatus(ActivityItem item) async {
    if (_busy) return;
    final status = item.status?.toLowerCase();
    final newStatus = status == 'completed' || status == 'cancelled'
        ? 'pending'
        : 'completed';
    setState(() => _busy = true);
    try {
      await _apiService.updateStatus(item, newStatus);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            newStatus == 'completed'
                ? 'Actividad marcada como completada'
                : 'Actividad marcada como pendiente',
          ),
        ),
      );
      _loadData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'No pudimos confirmar el estado. Actualiza el detalle para comprobarlo.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(ActivityItem item) async {
    if (_busy) return;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityEditDialog(
        typeDefaults: _typeDefaults,
        item: ActivityDialogData(
          title: item.title,
          description: item.description,
          type: item.type,
          priority: item.priority,
          date: item.itemDate,
          time: item.itemTime,
          status: item.status ?? 'pending',
          notificationOffsets: item.notificationOffsets,
        ),
      ),
    );

    if (result != null && mounted && !_busy) {
      setState(() => _busy = true);
      try {
        final customOffsets = result['notification_offsets'] is List
            ? List<int>.from(result['notification_offsets'] as List)
            : null;

        await _apiService.updateItem(
          item,
          result,
          customOffsets: customOffsets,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Actividad modificada correctamente')),
        );
        _loadData();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No pudimos confirmar los cambios. Actualiza el detalle para comprobarlos.',
              ),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  Future<void> _delete(ActivityItem item) async {
    if (_busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Eliminar actividad'),
        content: Text(
          '¿Seguro que deseas eliminar "${item.title}"? Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted && !_busy) {
      setState(() => _busy = true);
      try {
        await _apiService.deleteItem(item);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Actividad eliminada')));
        Navigator.pop(context);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'No pudimos confirmar que se eliminó. Actualiza el detalle para comprobarlo.',
              ),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }
  }

  IconData _typeIcon(String type) => switch (type.toLowerCase()) {
    'task' => Icons.task_alt_rounded,
    'reminder' => Icons.notifications_outlined,
    'event' => Icons.event_outlined,
    _ => Icons.rocket_launch_rounded,
  };

  String _typeLabel(String type) => switch (type.toLowerCase()) {
    'task' => 'Tarea',
    'reminder' => 'Recordatorio',
    'event' => 'Evento',
    _ => 'Actividad',
  };

  String _priorityLabel(String? p) => switch (p?.toLowerCase()) {
    'high' => 'Prioridad alta',
    'medium' => 'Prioridad media',
    'low' => 'Prioridad baja',
    _ => 'Sin prioridad',
  };

  String _dateLabel(String? date) {
    final value = date?.trim() ?? '';
    if (value.isEmpty) return 'Sin fecha';
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return value;
    return '${parsed.day}/${parsed.month}/${parsed.year}';
  }

  String _timeLabel(ActivityItem item) {
    final value = item.itemTime?.trim() ?? '';
    if (value.isEmpty) {
      return item.itemDate?.trim().isNotEmpty == true
          ? 'Vence al terminar el día. Los avisos toman las 09:00 como referencia.'
          : 'Sin hora asignada';
    }
    return RegExp(r'^\d{2}:\d{2}').stringMatch(value) ?? value;
  }

  Widget _card(Widget child, {Color? color}) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: color,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    );
  }

  Widget _badge(String label, Color background, Color foreground) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Text(label, style: TextStyle(color: foreground)),
      ),
    );
  }

  Widget _header(ActivityItem item) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = item.status?.toLowerCase();
    final state = item.scheduleStatus(agendaNow());
    final overdue = state == 'overdue';
    final mayReopen = status == 'completed' || status == 'cancelled';
    final statusLabel = switch (status) {
      'completed' => 'Completada',
      'cancelled' => 'Cancelada',
      _ =>
        overdue
            ? 'Vencida'
            : state == 'undated'
            ? 'Sin fecha'
            : 'Pendiente',
    };
    final priority = item.priority?.trim() ?? '';

    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LightyearEmblem(icon: _typeIcon(item.type)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _typeLabel(item.type),
                      style: theme.textTheme.labelLarge,
                    ),
                    const SizedBox(height: 4),
                    Text(item.title, style: theme.textTheme.headlineSmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _badge(
                statusLabel,
                overdue ? colors.errorContainer : colors.primaryContainer,
                overdue ? colors.onErrorContainer : colors.onPrimaryContainer,
              ),
              if (priority.isNotEmpty)
                _badge(
                  _priorityLabel(priority),
                  colors.secondaryContainer,
                  colors.onSecondaryContainer,
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : () => _toggleStatus(item),
                icon: Icon(
                  mayReopen ? Icons.undo_rounded : Icons.check_rounded,
                ),
                label: Text(
                  mayReopen
                      ? 'Marcar como pendiente'
                      : 'Marcar como completada',
                ),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _edit(item),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Editar'),
              ),
            ],
          ),
        ],
      ),
      color: colors.surfaceContainerLow,
    );
  }

  Widget _informationRow(IconData icon, String label, Widget value) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              value,
            ],
          ),
        ),
      ],
    );
  }

  Widget _schedule(ActivityItem item) {
    final theme = Theme.of(context);
    final offsets = _typeDefaults.resolveOffsetsForItem(
      itemType: item.type,
      customItemOffsets: item.notificationOffsets,
    );
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Agenda y avisos', style: theme.textTheme.titleLarge),
          const SizedBox(height: 16),
          _informationRow(
            Icons.calendar_today_outlined,
            'Fecha',
            Text(_dateLabel(item.itemDate)),
          ),
          const SizedBox(height: 12),
          _informationRow(
            Icons.schedule_outlined,
            'Hora',
            Text(_timeLabel(item)),
          ),
          const SizedBox(height: 12),
          _informationRow(
            Icons.notifications_outlined,
            'Avisos',
            offsets.isEmpty
                ? const Text('Sin avisos configurados')
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final minutes in offsets)
                        _badge(
                          NotificationOffset(minutes).formatLabel(),
                          theme.colorScheme.primaryContainer,
                          theme.colorScheme.onPrimaryContainer,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _textSection(String title, String value, {IconData? icon}) {
    final theme = Theme.of(context);
    return _card(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (icon == null)
            Text(title, style: theme.textTheme.titleLarge)
          else
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
              ],
            ),
          const SizedBox(height: 8),
          SelectableText(value),
        ],
      ),
    );
  }

  Widget _detail(ActivityItem item) {
    final description = item.description?.trim() ?? '';
    final excerpt = item.sourceExcerpt?.trim() ?? '';
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final useColumns = constraints.maxWidth >= 830 * scale;
        final schedule = _schedule(item);
        final notes = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _textSection(
              'Descripción',
              description.isEmpty ? 'Sin descripción adicional.' : description,
            ),
            if (excerpt.isNotEmpty) ...[
              const SizedBox(height: 12),
              _textSection(
                'Fragmento del dictado',
                excerpt,
                icon: Icons.graphic_eq_rounded,
              ),
            ],
          ],
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_busy)
                    const LinearProgressIndicator(
                      semanticsLabel: 'Aplicando cambios',
                    ),
                  _header(item),
                  const SizedBox(height: 12),
                  if (useColumns)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 3, child: notes),
                        const SizedBox(width: 12),
                        Expanded(flex: 2, child: schedule),
                      ],
                    )
                  else ...[
                    schedule,
                    const SizedBox(height: 12),
                    notes,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _unavailable({required bool canRetry}) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: _card(
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LightyearEmblem(
                  icon: canRetry
                      ? Icons.cloud_off_outlined
                      : Icons.search_rounded,
                ),
                const SizedBox(height: 8),
                Text(
                  canRetry
                      ? 'No pudimos cargar la actividad.'
                      : 'Esta actividad ya no está disponible.',
                  textAlign: TextAlign.center,
                ),
                if (canRetry) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _loadData,
                    child: const Text('Reintentar'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ActivityItem>>(
      key: ObjectKey(_futureActivities),
      future: _futureActivities,
      builder: (context, snapshot) => FutureBuilder<List<ActivityItem>?>(
        future: _local,
        builder: (context, local) {
          final waiting = snapshot.connectionState == ConnectionState.waiting;
          final rows = snapshot.data ?? local.data;
          final loading =
              rows == null &&
              (waiting || local.connectionState == ConnectionState.waiting);
          ActivityItem? match;
          if (rows != null) {
            for (final item in rows) {
              if (item.id == widget.itemId) {
                match = item;
                break;
              }
            }
          }
          final item = match;
          return Scaffold(
            appBar: AppBar(
              title: const Text(
                'Detalle de actividad',
                overflow: TextOverflow.ellipsis,
              ),
              actions: [
                if (item != null)
                  PopupMenuButton<_DetailAction>(
                    tooltip: 'Opciones de la actividad',
                    enabled: !_busy,
                    onSelected: (action) {
                      if (action == _DetailAction.delete) {
                        _delete(item);
                      } else {
                        _loadData();
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: _DetailAction.refresh,
                        child: Text('Actualizar detalle'),
                      ),
                      PopupMenuItem(
                        value: _DetailAction.delete,
                        child: Text('Eliminar actividad'),
                      ),
                    ],
                  ),
              ],
            ),
            body: SafeArea(
              child: loading || (waiting && item == null)
                  ? const Center(
                      child: CircularProgressIndicator(
                        semanticsLabel: 'Cargando actividad',
                      ),
                    )
                  : item == null
                  ? _unavailable(canRetry: snapshot.hasError)
                  : Column(
                      children: [
                        if (waiting) const LinearProgressIndicator(),
                        if (snapshot.hasError)
                          TextButton(
                            onPressed: _loadData,
                            child: const Text(
                              'Copia local · Reintentar actualización',
                            ),
                          ),
                        Expanded(
                          child: IgnorePointer(
                            ignoring: waiting,
                            child: _detail(item),
                          ),
                        ),
                      ],
                    ),
            ),
          );
        },
      ),
    );
  }
}
