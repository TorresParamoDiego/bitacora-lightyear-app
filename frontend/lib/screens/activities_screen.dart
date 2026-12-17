import '../services/account_cache.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../widgets/lightyear_orbit.dart';
import 'user_profile_screen.dart';
import '../models/activity_item.dart';
import '../models/activity_schedule.dart';
import '../widgets/activity_calendar.dart';
import '../models/notification_preferences.dart';
import '../models/recording_item.dart';
import 'transcriptions_screen.dart';
import '../services/activities_api_service.dart';
import '../services/notification_schedule_service.dart';
import '../widgets/activity_edit_dialog.dart';
import 'activity_detail_screen.dart';

class ActivitiesScreen extends StatefulWidget {
  final int refreshVersion;
  final bool calendarMode;
  final bool active;
  final String? initialItemId;
  final VoidCallback? onInitialItemHandled;

  const ActivitiesScreen({
    super.key,
    this.initialItemId,
    this.refreshVersion = 0,
    this.calendarMode = false,
    this.active = true,
    this.onInitialItemHandled,
  });

  @override
  State<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends State<ActivitiesScreen>
    with WidgetsBindingObserver {
  DateTime _day = dayKey(agendaNow());
  Set<String> _calendarTypes = {'task', 'event', 'reminder'};
  String _calendarStatus = 'all';
  Timer? _timer;
  final _monthAgenda = MonthAgenda();
  bool _foreground = true;

  void _scheduleTick() {
    _monthAgenda.invalidate();
    _filterKey = null;
    _timer?.cancel();
    if (!widget.active || !_foreground) return;
    final now = agendaNow();
    var next = DateTime(now.year, now.month, now.day + 1);
    for (final item in _allActivities) {
      if (item.status == 'completed' || item.status == 'cancelled') continue;
      final due = item.deadline;
      if (due != null && due.isAfter(now) && due.isBefore(next)) next = due;
    }
    _timer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleTick();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && widget.active) setState(() {});
    _scheduleTick();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  final _api = ActivitiesApiService();

  bool _loading = true;
  bool _keepListVisible = false;

  int _loadVersion = 0;
  bool _stale = false;
  final _age = Stopwatch();
  int _revision = -1;
  bool get _recent =>
      _age.isRunning &&
      _age.elapsed < const Duration(seconds: 30) &&
      _revision == AccountCache.agendaRevision &&
      !_stale &&
      _error == null;

  String? _error;

  List<ActivityItem> _allActivities = [];
  String? _selectedNoteLabel;
  TypeNotificationDefaults _typeDefaults = TypeNotificationDefaults();
  Map<String, List<int>> _customOffsetsByItemId = {};

  String? _selectedRecordingId;
  String _selectedType = 'all';
  String _selectedStatus = 'all';
  String _sortBy = 'date_asc';

  String? _lastHandledInitialItemId;

  ColorScheme get _colors => Theme.of(context).colorScheme;

  static const Color primaryPurple = Color(0xFF5C4EE5);
  static const Color secondaryGreen = Color(0xFF2ECC71);
  static const Color tertiaryBlue = Color(0xFF3498DB);
  static const Color reminderAmber = Color(0xFFE67E22);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadData();
  }

  @override
  void didUpdateWidget(covariant ActivitiesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      if (widget.active) {
        _scheduleTick();
      } else {
        _timer?.cancel();
      }
    }
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      if (!_loading && !_recent) {
        unawaited(_loadData(keepListVisible: true));
      }
    }
    if (widget.initialItemId != null &&
        widget.initialItemId != oldWidget.initialItemId) {
      _lastHandledInitialItemId = null;
      _openInitialItemIfNeeded();
    }
  }

  String _recordingLabel(RecordingItem rec) {
    final text = rec.transcript?.trim();
    if (text != null && text.isNotEmpty) {
      return text.length > 42 ? '${text.substring(0, 42)}…' : text;
    }
    return 'Grabación ${rec.id.substring(0, rec.id.length > 8 ? 8 : rec.id.length)}';
  }

  String _typeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'task':
        return 'Tarea';
      case 'reminder':
        return 'Recordatorio';
      case 'event':
        return 'Evento';
      default:
        return type;
    }
  }

  String? _priorityLabel(String? priority) {
    switch (priority?.toLowerCase()) {
      case 'high':
        return 'Alta';
      case 'medium':
        return 'Media';
      case 'low':
        return 'Baja';
      default:
        return priority;
    }
  }

  String _statusLabel(String? status) {
    switch ((status ?? 'pending').toLowerCase()) {
      case 'completed':
        return 'Completado';
      case 'cancelled':
        return 'Cancelado';
      case 'pending':
      default:
        return 'Pendiente';
    }
  }

  Future<T> _measureLoad<T>(String step, Future<T> Function() load) async {
    final watch = Stopwatch()..start();
    try {
      return await load();
    } finally {
      if (kDebugMode) {
        debugPrint('Actividades | $step | ${watch.elapsedMilliseconds} ms');
      }
    }
  }

  Future<Map<String, List<int>>> _loadLegacyOffsets(
    List<ActivityItem> activities,
  ) {
    return NotificationScheduleService.instance.loadCustomOffsetsByItemIds([
      for (final item in activities)
        if (item.notificationOffsets == null) item.id,
    ]);
  }

  Future<void> _loadData({bool keepListVisible = false}) async {
    if (!mounted) return;
    final version = ++_loadVersion;
    _age.stop();
    _revision = AccountCache.agendaRevision;
    final cache = AccountCache();
    bool current() => mounted && version == _loadVersion && cache.active;
    setState(() {
      _loading = true;
      _stale = false;
      _keepListVisible = keepListVisible && _allActivities.isNotEmpty;
      _error = null;
    });
    final local = await _measureLoad('caché local', cache.activities);
    if (!current()) return;
    if (local != null) {
      setState(() {
        _allActivities = local;
        _keepListVisible = true;
      });
      _scheduleTick();
    } else if (keepListVisible) {
      setState(() => _keepListVisible = false);
    }

    unawaited(_loadDefaults(version));
    try {
      final activities = await _measureLoad(
        'lista',
        () => _api.getActivities(),
      );
      if (!current()) return;
      setState(() {
        _age
          ..reset()
          ..start();
        _allActivities = activities;
        _loading = false;
      });
      _scheduleTick();
      _openInitialItemIfNeeded();
      final offsets = await _measureLoad(
        'avisos de actividades anteriores',
        () => _loadLegacyOffsets(activities),
      ).catchError((_) => <String, List<int>>{});
      if (current()) setState(() => _customOffsetsByItemId = offsets);
    } catch (_) {
      if (!current()) return;
      setState(() {
        _stale = local != null;
        if (!_stale)
          _error = 'No pudimos cargar tus actividades. Vuelve a intentarlo.';
        _loading = false;
      });
    }
  }

  Future<void> _loadDefaults(int version) async {
    try {
      final defaults = await _measureLoad(
        'avisos habituales',
        () => NotificationScheduleService.instance.loadTypeDefaults(
          preview: true,
          onCached: (cached) {
            if (mounted && version == _loadVersion)
              setState(() => _typeDefaults = cached);
          },
        ),
      );
      if (mounted && version == _loadVersion)
        setState(() => _typeDefaults = defaults);
    } catch (_) {
      if (kDebugMode)
        debugPrint('Actividades | Avisos habituales no disponibles');
    }
  }

  void _openInitialItemIfNeeded() {
    final targetId = widget.initialItemId;
    if (targetId == null ||
        targetId.isEmpty ||
        targetId == _lastHandledInitialItemId) {
      return;
    }
    final index = _allActivities.indexWhere((item) => item.id == targetId);
    if (index == -1) return;

    _lastHandledInitialItemId = targetId;
    widget.onInitialItemHandled?.call();

    final targetItem = _allActivities[index];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openEditDialog(targetItem);
    });
  }

  Future<void> _pickNote() async {
    final note = await Navigator.of(context).push<RecordingItem>(
      MaterialPageRoute(
        builder: (_) => const TranscriptionsScreen(picker: true),
      ),
    );
    if (!mounted || note == null) return;
    setState(() {
      _selectedRecordingId = note.id;
      _selectedNoteLabel = _recordingLabel(note);
    });
  }

  void _clearNote() {
    setState(() {
      _selectedRecordingId = null;
      _selectedNoteLabel = null;
    });
  }

  (String?, String, String, String)? _filterKey;
  List<ActivityItem> _shown = const [];

  List<ActivityItem> get _filteredActivities {
    final key = (_selectedRecordingId, _selectedType, _selectedStatus, _sortBy);
    if (_filterKey == key) return _shown;
    final now = agendaNow();
    final list = _allActivities.where((item) {
      if (_selectedRecordingId != null &&
          item.recordingId != _selectedRecordingId)
        return false;
      if (_selectedType != 'all' && item.type != _selectedType) return false;
      return _selectedStatus == 'all' ||
          item.scheduleStatus(now) == _selectedStatus;
    }).toList();

    list.sort((a, b) {
      if (_sortBy == 'priority_desc') {
        int rank(String? p) {
          if (p == 'high') return 3;
          if (p == 'medium') return 2;
          if (p == 'low') return 1;
          return 0;
        }

        return rank(b.priority).compareTo(rank(a.priority));
      } else {
        final dateA = '${a.itemDate ?? "9999-12-31"} ${a.itemTime ?? "23:59"}';
        final dateB = '${b.itemDate ?? "9999-12-31"} ${b.itemTime ?? "23:59"}';
        return _sortBy == 'date_asc'
            ? dateA.compareTo(dateB)
            : dateB.compareTo(dateA);
      }
    });

    _filterKey = key;
    _shown = list;
    return list;
  }

  Future<void> _toggleStatus(ActivityItem item) async {
    final currentStatus = item.status ?? 'pending';
    final nextStatus = currentStatus == 'completed' ? 'pending' : 'completed';

    setState(() {
      final idx = _allActivities.indexWhere((a) => a.id == item.id);
      if (idx != -1) {
        _allActivities[idx] = item.copyWith(status: nextStatus);
      }
    });

    _scheduleTick();
    try {
      await _api.updateStatus(item, nextStatus);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final idx = _allActivities.indexWhere((a) => a.id == item.id);
        if (idx != -1) {
          _allActivities[idx] = item.copyWith(status: currentStatus);
        }
      });
      _scheduleTick();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'No pudimos actualizar el estado. Actualiza la lista para comprobarlo.',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _openCreateDialog() async {
    final result = await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityEditDialog(
        primaryColor: primaryPurple,
        typeDefaults: _typeDefaults,
        item: widget.calendarMode
            ? ActivityDialogData(
                title: '',
                type: _calendarTypes.length == 1
                    ? _calendarTypes.single
                    : 'task',
                date: _day.toIso8601String().split('T').first,
                status: 'pending',
                isNew: true,
              )
            : ActivityDialogData.empty(defaultType: 'task'),
      ),
    );

    if (result != null && mounted) {
      setState(() => _loading = true);
      try {
        final customOffsets = result['notification_offsets'] is List
            ? List<int>.from(result['notification_offsets'] as List)
            : null;
        await _api.createItem(result, customOffsets: customOffsets);
        if (!mounted) return;
        if (widget.calendarMode) {
          final date = DateTime.tryParse(result['date']?.toString() ?? '');
          if (date != null) _day = dayKey(date);
          _calendarTypes.add(result['type'] as String);
          _calendarStatus = 'all';
        }
        await _loadData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Elemento creado correctamente.'),
              backgroundColor: secondaryGreen,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No pudimos crear la actividad. Actualiza la lista para comprobarlo.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _openDetailScreen(ActivityItem item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ActivityDetailScreen(itemId: item.id)),
    );

    if (mounted) {
      await _loadData();
    }
  }

  Future<void> _openEditDialog(ActivityItem item) async {
    final currentOffsets =
        item.notificationOffsets ?? _customOffsetsByItemId[item.id];
    if (!mounted) return;

    final result = await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityEditDialog(
        primaryColor: primaryPurple,
        typeDefaults: _typeDefaults,
        item: ActivityDialogData(
          title: item.title,
          description: item.description,
          type: item.type,
          priority: item.priority,
          date: item.itemDate,
          time: item.itemTime,
          status: item.status ?? 'pending',
          notificationOffsets: currentOffsets,
        ),
      ),
    );

    if (result != null && mounted) {
      setState(() => _loading = true);
      try {
        final customOffsets = result['notification_offsets'] is List
            ? List<int>.from(result['notification_offsets'] as List)
            : null;
        await _api.updateItem(item, result, customOffsets: customOffsets);
        await _loadData();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Cambios guardados.'),
              backgroundColor: secondaryGreen,
            ),
          );
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No pudimos guardar los cambios. Actualiza la lista para comprobarlo.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _deleteActivity(ActivityItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_outline, color: Colors.red),
            SizedBox(width: 8),
            Text(
              'Eliminar elemento',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Text(
          '¿Seguro que deseas eliminar "${item.title}"? Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text(
              'Eliminar',
              style: TextStyle(color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      setState(() => _loading = true);
      try {
        await _api.deleteItem(item);
        await _loadData();
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Elemento eliminado.')));
        }
      } catch (e) {
        if (!mounted) return;
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'No pudimos eliminar la actividad. Actualiza la lista para comprobarlo.',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.calendarMode
        ? const <ActivityItem>[]
        : _filteredActivities;
    final showMonth =
        widget.calendarMode &&
        _error == null &&
        (!_loading || _keepListVisible);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.calendarMode ? 'Calendario' : 'Actividades',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        bottom: _stale
            ? const PreferredSize(
                preferredSize: Size.fromHeight(32),
                child: Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text('Copia local · Actualiza para ver cambios'),
                ),
              )
            : null,
        backgroundColor: _colors.surface,
        elevation: 0.5,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar lista',
            onPressed: _loading ? null : _loadData,
          ),
          LightyearProfileButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const UserProfileScreen()),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryPurple,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text(
          'Nuevo',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        onPressed: _loading ? null : _openCreateDialog,
      ),
      body: showMonth
          ? ActivityCalendar(
              items: _allActivities,
              agenda: _monthAgenda,
              selected: _day,
              now: agendaNow(),
              onSelect: (day) => setState(() => _day = day),
              types: _calendarTypes,
              onTypes: (types) => setState(() => _calendarTypes = types),
              status: _calendarStatus,
              onStatus: (status) => setState(() => _calendarStatus = status),
              card: _buildActivityCard,
              loading: _loading,
              refresh: () async {
                if (!_loading) await _loadData(keepListVisible: true);
              },
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: RefreshIndicator(
                  onRefresh: () async {
                    if (!_loading) await _loadData();
                  },
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      if (!widget.calendarMode)
                        SliverToBoxAdapter(child: _buildFiltersPanel()),
                      if (_loading && _keepListVisible && filtered.isNotEmpty)
                        const SliverToBoxAdapter(
                          child: LinearProgressIndicator(
                            semanticsLabel: 'Actualizando actividades',
                          ),
                        ),
                      if ((_loading && !_keepListVisible) ||
                          _error != null ||
                          filtered.isEmpty)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: _loading
                              ? const Center(child: CircularProgressIndicator())
                              : _error != null
                              ? _buildErrorState()
                              : _buildEmptyState(),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) => IgnorePointer(
                                ignoring: _loading,
                                child: _buildActivityCard(filtered[index]),
                              ),
                              childCount: filtered.length,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildFiltersPanel() {
    return Container(
      color: _colors.surface,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: _pickNote,
                  child: Row(
                    children: [
                      const Icon(Icons.notes_rounded, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedNoteLabel ?? 'Todas las notas',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded),
                    ],
                  ),
                ),
              ),
              if (_selectedRecordingId != null)
                IconButton(
                  tooltip: 'Quitar filtro de nota',
                  onPressed: _clearNote,
                  icon: const Icon(Icons.close_rounded),
                ),
              PopupMenuButton<String>(
                tooltip: 'Ordenar por',
                icon: const Icon(Icons.sort, size: 20),
                onSelected: (val) => setState(() => _sortBy = val),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: 'date_asc',
                    checked: _sortBy == 'date_asc',
                    child: const Text('Fecha más próxima'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'date_desc',
                    checked: _sortBy == 'date_desc',
                    child: const Text('Fecha más lejana'),
                  ),
                  CheckedPopupMenuItem(
                    value: 'priority_desc',
                    checked: _sortBy == 'priority_desc',
                    child: const Text('Prioridad (Alta a Baja)'),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _buildFilterChip(
                'Todos',
                'all',
                _selectedType == 'all',
                (v) => setState(() => _selectedType = v),
                _colors.onSurface,
              ),
              _buildFilterChip(
                'Tareas',
                'task',
                _selectedType == 'task',
                (v) => setState(() => _selectedType = v),
                primaryPurple,
              ),
              _buildFilterChip(
                'Recordatorios',
                'reminder',
                _selectedType == 'reminder',
                (v) => setState(() => _selectedType = v),
                reminderAmber,
              ),
              _buildFilterChip(
                'Eventos',
                'event',
                _selectedType == 'event',
                (v) => setState(() => _selectedType = v),
                tertiaryBlue,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _buildFilterChip(
                'Cualquier estado',
                'all',
                _selectedStatus == 'all',
                (v) => setState(() => _selectedStatus = v),
                Colors.blueGrey,
              ),
              _buildFilterChip(
                'Pendientes',
                'pending',
                _selectedStatus == 'pending',
                (v) => setState(() => _selectedStatus = v),
                Colors.orange.shade800,
              ),
              _buildFilterChip(
                'Vencidas',
                'overdue',
                _selectedStatus == 'overdue',
                (v) => setState(() => _selectedStatus = v),
                _colors.error,
              ),
              _buildFilterChip(
                'Sin fecha',
                'undated',
                _selectedStatus == 'undated',
                (v) => setState(() => _selectedStatus = v),
                _colors.primary,
              ),
              _buildFilterChip(
                'Completadas',
                'completed',
                _selectedStatus == 'completed',
                (v) => setState(() => _selectedStatus = v),
                secondaryGreen,
              ),
              _buildFilterChip(
                'Canceladas',
                'cancelled',
                _selectedStatus == 'cancelled',
                (v) => setState(() => _selectedStatus = v),
                Colors.red,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    String value,
    bool isSelected,
    ValueChanged<String> onSelected,
    Color activeColor,
  ) {
    final accent = _colors.brightness == Brightness.dark
        ? Color.lerp(activeColor, _colors.onSurface, 0.55)!
        : activeColor;
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      selectedColor: accent.withValues(alpha: 0.15),
      labelStyle: TextStyle(
        color: isSelected ? accent : _colors.onSurface,
        fontWeight: FontWeight.w600,
        fontSize: 11.5,
      ),
      side: BorderSide(
        color: isSelected ? activeColor : _colors.outlineVariant,
      ),
      onSelected: (_) => onSelected(value),
    );
  }

  Widget _buildActivityCard(ActivityItem item) {
    final normalizedType = item.type.trim().toLowerCase();
    final isTask = normalizedType == 'task';
    final isReminder = normalizedType == 'reminder';
    final isCompleted = item.status == 'completed';
    final isCancelled = item.status == 'cancelled';
    final state = item.scheduleStatus(agendaNow());
    final isOverdue = state == 'overdue';
    Color typeColor;
    IconData typeIcon;
    if (isTask) {
      typeColor = primaryPurple;
      typeIcon = Icons.task_alt;
    } else if (isReminder) {
      typeColor = reminderAmber;
      typeIcon = Icons.notifications_none;
    } else {
      typeColor = tertiaryBlue;
      typeIcon = Icons.event_outlined;
    }

    final effectiveOffsets = _typeDefaults.resolveOffsetsForItem(
      itemType: item.type,
      customItemOffsets:
          item.notificationOffsets ?? _customOffsetsByItemId[item.id],
    );
    final prioLabel = _priorityLabel(item.priority);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isOverdue
              ? Colors.red.shade400
              : isCompleted
              ? Colors.grey.shade300
              : typeColor.withValues(alpha: 0.25),
          width: isOverdue ? 1.5 : 1,
        ),
      ),
      color: isOverdue
          ? _colors.errorContainer
          : isCompleted
          ? _colors.surfaceContainerLow
          : _colors.surfaceContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => _toggleStatus(item),
                child: Icon(
                  isCompleted
                      ? Icons.check_circle
                      : (isCancelled
                            ? Icons.cancel
                            : Icons.radio_button_unchecked),
                  color: isCompleted
                      ? secondaryGreen
                      : (isCancelled ? Colors.red : typeColor),
                  size: 26,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                onTap: () => _openDetailScreen(item),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: typeColor.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Icon(typeIcon, size: 11, color: typeColor),
                              const SizedBox(width: 4),
                              Text(
                                _typeLabel(item.type).toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: typeColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isTask && prioLabel != null && prioLabel.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  (item.priority == 'high'
                                          ? Colors.red
                                          : (item.priority == 'medium'
                                                ? Colors.orange
                                                : Colors.teal))
                                      .withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              prioLabel,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: item.priority == 'high'
                                    ? Colors.red.shade700
                                    : (item.priority == 'medium'
                                          ? Colors.orange.shade800
                                          : Colors.teal),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: isCompleted
                            ? _colors.onSurfaceVariant
                            : isOverdue
                            ? _colors.onErrorContainer
                            : _colors.onSurface,
                        decoration: isCompleted
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    if (item.description != null &&
                        item.description!.isNotEmpty &&
                        item.description != item.title) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.description!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (item.itemDate != null && item.itemDate!.isNotEmpty)
                          _buildMiniTag(
                            Icons.calendar_today_outlined,
                            item.itemDate!,
                            _colors.primary,
                          ),
                        if (item.itemTime != null && item.itemTime!.isNotEmpty)
                          _buildMiniTag(
                            Icons.access_time,
                            item.itemTime!,
                            _colors.onSurfaceVariant,
                          ),
                        if (!isCompleted &&
                            !isCancelled &&
                            item.itemDate != null &&
                            item.itemDate!.isNotEmpty)
                          _buildMiniTag(
                            Icons.notifications_active_outlined,
                            effectiveOffsets.isEmpty
                                ? 'Sin avisos'
                                : effectiveOffsets
                                      .map(
                                        (m) =>
                                            NotificationOffset(m).formatLabel(),
                                      )
                                      .join(', '),
                            typeColor,
                          ),
                        _buildMiniTag(
                          Icons.info_outline,
                          isOverdue
                              ? 'Vencida'
                              : state == 'undated'
                              ? 'Sin fecha'
                              : _statusLabel(item.status),
                          isCompleted
                              ? secondaryGreen
                              : (isCancelled
                                    ? Colors.red
                                    : _colors.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.more_vert, size: 20, color: Colors.grey),
              onSelected: (val) {
                if (val == 'edit') _openEditDialog(item);
                if (val == 'delete') _deleteActivity(item);
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('Editar')),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar', style: TextStyle(color: Colors.red)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMiniTag(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 3),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final hasFilters =
        _selectedRecordingId != null ||
        _selectedType != 'all' ||
        _selectedStatus != 'all';
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 84),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  LightyearEmblem(
                    icon: hasFilters
                        ? Icons.search_rounded
                        : Icons.rocket_launch_rounded,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    hasFilters ? 'Sin resultados' : 'Aún no hay actividades',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    hasFilters
                        ? 'No hay actividades que coincidan con los filtros.'
                        : 'Crea una actividad aquí o dicta una nota de voz.',
                    textAlign: TextAlign.center,
                  ),
                  if (hasFilters) ...[
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _selectedType = 'all';
                          _selectedStatus = 'all';
                        });
                        if (_selectedRecordingId != null) _clearNote();
                      },
                      child: const Text('Limpiar filtros'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off, size: 54, color: Colors.redAccent),
            const SizedBox(height: 12),
            Text(
              _error ?? 'Error al cargar datos',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadData,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
          ],
        ),
      ),
    );
  }
}
