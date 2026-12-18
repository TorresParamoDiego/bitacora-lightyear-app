import 'package:flutter/material.dart';

import '../models/extracted_item.dart';
import '../models/activity_series.dart';
import '../widgets/activity_series_editor.dart';
import '../models/notification_preferences.dart';
import '../services/analysis_api_service.dart';
import '../services/notification_schedule_service.dart';
import '../services/reminder_notification_service.dart';
import 'home_screen.dart';
import '../widgets/activity_edit_dialog.dart';
import '../widgets/lightyear_orbit.dart';

/// Pantalla de revisión de resultados tras el análisis automático de transcripciones.
/// Presenta los elementos en bloques visuales diferenciados (Tareas, Recordatorios, Eventos),
/// permite editarlos, eliminarlos, personalizar sus avisos y guardarlos.
class AnalysisReviewScreen extends StatefulWidget {
  const AnalysisReviewScreen({
    super.key,
    required this.initialItems,
    this.initialSeries = const [],
    this.rawTranscription,
    this.writtenNote,
    this.audioPath,
    this.durationSeconds,
    this.apiService,
  });

  final List<ExtractedItem> initialItems;
  final List<ActivitySeries> initialSeries;
  final String? rawTranscription;
  final String? writtenNote;
  final int? durationSeconds;
  final String? audioPath;
  final AnalysisApiService? apiService;

  @override
  State<AnalysisReviewScreen> createState() => _AnalysisReviewScreenState();
}

class _AnalysisReviewScreenState extends State<AnalysisReviewScreen> {
  late List<ExtractedItem> _items;
  late final List<ActivitySeries> _series;
  final Set<int> _includedSeries = {};

  List<ActivitySeries> get _selectedSeries => [
    for (var i = 0; i < _series.length; i++)
      if (_includedSeries.contains(i)) _series[i],
  ];

  int get _totalToSave =>
      _items.length +
      _selectedSeries.fold<int>(
        0,
        (total, series) =>
            total + series.count + (series.continuationReminder ? 1 : 0),
      );
  late final AnalysisApiService _apiService;
  final Map<int, List<int>> _customOffsetsByIndex = {};
  TypeNotificationDefaults _typeDefaults = TypeNotificationDefaults();

  ColorScheme get _colors => Theme.of(context).colorScheme;

  bool _isSaving = false;
  bool _keepWrittenNote = true;
  String? _storageErrorMessage;
  String _selectedFilter = 'all'; // 'all', 'task', 'reminder', 'event'

  static const Color primaryPurple = Color(0xFF5C4EE5);
  static const Color secondaryGreen = Color(0xFF2ECC71);
  static const Color tertiaryBlue = Color(0xFF3498DB);
  static const Color reminderAmber = Color(0xFFE67E22);

  @override
  void initState() {
    super.initState();
    _items = List.from(widget.initialItems);
    _series = List.of(widget.initialSeries);
    _apiService = widget.apiService ?? AnalysisApiService();
    _loadTypeDefaults();
  }

  @override
  void dispose() {
    if (widget.apiService == null) _apiService.close();
    super.dispose();
  }

  Future<void> _loadTypeDefaults() async {
    final loaded = await NotificationScheduleService.instance
        .loadTypeDefaults();
    if (!mounted) return;
    setState(() {
      _typeDefaults = loaded;
    });
  }

  // Reasigna las claves de `_customOffsetsByIndex` al insertar o eliminar elementos.
  void _remapOffsetsAfterDelete(int removedIndex) {
    final updated = <int, List<int>>{};
    _customOffsetsByIndex.forEach((idx, offsets) {
      if (idx < removedIndex) {
        updated[idx] = offsets;
      } else if (idx > removedIndex) {
        updated[idx - 1] = offsets;
      }
    });
    _customOffsetsByIndex
      ..clear()
      ..addAll(updated);
  }

  void _remapOffsetsAfterInsert(int insertedIndex) {
    final updated = <int, List<int>>{};
    _customOffsetsByIndex.forEach((idx, offsets) {
      if (idx >= insertedIndex) {
        updated[idx + 1] = offsets;
      } else {
        updated[idx] = offsets;
      }
    });
    _customOffsetsByIndex
      ..clear()
      ..addAll(updated);
  }

  Future<void> _confirmDiscardAndExit() async {
    if (_isSaving) return;
    final shouldDiscard = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 420),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        titlePadding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        title: const Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Icon(Icons.cancel_outlined, color: Colors.red, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                '¿Salir de la revisión?',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: const Text(
          'Perderás los cambios que hiciste en esta revisión.',
          style: TextStyle(fontSize: 14, height: 1.5),
        ),
        actions: [
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Continuar editando'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text(
                  'Descartar y salir',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (shouldDiscard == true && mounted) {
      Navigator.of(context).pop();
    }
  }

  bool get _hasInferredOrBroadDate => _items.any(
    (item) =>
        item.description.toLowerCase().contains('fecha inferida') ||
        item.description.toLowerCase().contains('fecha aproximada'),
  );

  bool get _hasAudio => widget.audioPath?.isNotEmpty ?? false;
  bool get _hasWrittenNote => widget.writtenNote?.trim().isNotEmpty == true;

  Future<void> _promptSaveConfirmation() async {
    if (_isSaving) return;
    final series = _selectedSeries;
    final total = _totalToSave;
    final note = _keepWrittenNote ? widget.writtenNote : null;
    if (total == 0 && !_hasAudio && note == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agrega una actividad o elige una serie para guardar.'),
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Confirmar guardado'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              total == 0
                  ? (_hasAudio
                        ? 'Se guardará la nota de voz.'
                        : 'Se guardará el texto en el Historial.')
                  : total == 1
                  ? 'Se creará 1 actividad.'
                  : 'Se crearán $total actividades.',
            ),
            if (total > 0 && note != null) ...[
              const SizedBox(height: 8),
              const Text('El texto también se guardará en el Historial.'),
            ],
            if (series.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Individuales · ${_items.length}'),
              for (final entry in series)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '${entry.activity.title} · ${entry.count}'
                    '${entry.continuationReminder ? ' y 1 aviso para continuar' : ''}',
                  ),
                ),
            ],
            if (_series.length > series.length) ...[
              const SizedBox(height: 12),
              Text('Series omitidas · ${_series.length - series.length}'),
            ],
            if (_hasInferredOrBroadDate) ...[
              const SizedBox(height: 12),
              const Text(
                'Algunas fechas de actividades individuales son aproximadas.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Volver a revisar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar y guardar'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) await _executeSave(series, note);
  }

  Future<void> _executeSave(
    List<ActivitySeries> series,
    String? note, {
    bool omitAudio = false,
  }) async {
    if (_isSaving) return;
    setState(() {
      _isSaving = true;
      _storageErrorMessage = null;
    });

    try {
      final saved = await _apiService.saveConfirmedItems(
        _items,
        series: series,
        audioPath: omitAudio ? null : widget.audioPath,
        durationSeconds: omitAudio ? null : widget.durationSeconds,
        writtenNote: note,
        transcript: widget.rawTranscription,
        simulateError: false,
        customOffsetsByIndex: _customOffsetsByIndex,
      );
      final savedCount = saved.count;

      ReminderNotificationService.instance.syncReminders(
        saved.items,
        replaceAll: false,
        defaults: _typeDefaults,
        customOffsetsByItemId: {
          for (final item in saved.items)
            if (item.notificationOffsets != null)
              item.id: item.notificationOffsets!,
        },
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          icon: const LightyearEmblem(icon: Icons.check_rounded),
          title: Text(
            savedCount == 0
                ? (_hasAudio && !omitAudio
                      ? 'Nota de voz guardada'
                      : 'Nota escrita guardada')
                : savedCount == 1
                ? 'Actividad guardada'
                : 'Actividades guardadas',
            textAlign: TextAlign.center,
          ),
          content: savedCount == 0
              ? Text(
                  _hasAudio && !omitAudio
                      ? 'Ya puedes escucharla en tu historial.'
                      : 'Puedes abrirla y editarla desde el Historial.',
                  textAlign: TextAlign.center,
                )
              : note != null
              ? const Text(
                  'Tu nota escrita también está en el Historial.',
                  textAlign: TextAlign.center,
                )
              : null,
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute<void>(
                    builder: (_) => HomeScreen(
                      initialTab: savedCount == 0
                          ? HomeTab.history
                          : HomeTab.activities,
                    ),
                  ),
                  (route) => false,
                );
              },
              child: Text(
                savedCount == 0 ? 'Ir al historial' : 'Ver actividades',
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;

      final text = widget.rawTranscription?.trim() ?? '';
      if (!omitAudio &&
          _hasAudio &&
          e is AnalysisLimit &&
          e.storage &&
          (text.isNotEmpty || _items.isNotEmpty || series.isNotEmpty)) {
        final accept = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: const Text('¿Guardar sin el audio?'),
            content: Text(
              text.isEmpty
                  ? 'No queda espacio suficiente. Puedes guardar las actividades seleccionadas sin la grabación.'
                  : 'No queda espacio suficiente. Puedes guardar la transcripción como nota escrita junto con las actividades seleccionadas. El audio no se guardará.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Guardar sin audio'),
              ),
            ],
          ),
        );
        if (!mounted || accept != true) return;
        _isSaving = false;
        await _executeSave(series, text.isEmpty ? null : text, omitAudio: true);
        return;
      }
      final errorMsg = e is AnalysisLimit
          ? e.message
          : _hasAudio || note != null
          ? 'No pudimos confirmar el guardado. Revisa el historial antes de volver a intentarlo.'
          : 'No pudimos confirmar el guardado. Revisa tus actividades antes de volver a intentarlo.';
      setState(() {
        _storageErrorMessage = errorMsg;
      });

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorMsg)));
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  List<ExtractedItem> get _filteredItems {
    if (_selectedFilter == 'all') return _items;
    return _items.where((i) => i.type == _selectedFilter).toList();
  }

  int get _taskCount => _items.where((i) => i.type == 'task').length;
  int get _reminderCount => _items.where((i) => i.type == 'reminder').length;
  int get _eventCount => _items.where((i) => i.type == 'event').length;

  void _deleteItem(int indexInFiltered) {
    final itemToRemove = _filteredItems[indexInFiltered];
    final originalIndex = _items.indexOf(itemToRemove);
    final previousCustom = _customOffsetsByIndex[originalIndex];

    setState(() {
      _items.removeAt(originalIndex);
      _remapOffsetsAfterDelete(originalIndex);
    });

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Se eliminó "${itemToRemove.title}".'),
        action: SnackBarAction(
          label: 'Deshacer',
          textColor: Colors.amberAccent,
          onPressed: () {
            setState(() {
              _items.insert(originalIndex, itemToRemove);
              _remapOffsetsAfterInsert(originalIndex);
              if (previousCustom != null) {
                _customOffsetsByIndex[originalIndex] = previousCustom;
              }
            });
          },
        ),
      ),
    );
  }

  Future<void> _showEditDialog(ExtractedItem item, int originalIndex) async {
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
          date: item.date,
          time: item.time,
          status: item.status,
          notificationOffsets: _customOffsetsByIndex[originalIndex],
        ),
      ),
    );

    if (result != null) {
      setState(() {
        _items[originalIndex] = ExtractedItem(
          type: result['type'],
          title: result['title'],
          description: result['description'] ?? '',
          priority: result['priority'],
          date: result['date'],
          time: result['time'],
          status: result['status'],
        );
        if (result['notification_offsets'] is List) {
          _customOffsetsByIndex[originalIndex] = List<int>.from(
            result['notification_offsets'] as List,
          );
        }
      });
    }
  }

  Future<void> _addNewItem() async {
    final result = await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActivityEditDialog(
        primaryColor: primaryPurple,
        typeDefaults: _typeDefaults,
        item: ActivityDialogData.empty(defaultType: 'task'),
      ),
    );

    if (result != null) {
      final newIndex = _items.length;
      setState(() {
        _items.add(
          ExtractedItem(
            type: result['type'],
            title: result['title'],
            description: result['description'] ?? '',
            priority: result['priority'],
            date: result['date'],
            time: result['time'],
            status: result['status'],
          ),
        );
        if (result['notification_offsets'] is List) {
          _customOffsetsByIndex[newIndex] = List<int>.from(
            result['notification_offsets'] as List,
          );
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _confirmDiscardAndExit();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            tooltip: 'Cancelar y volver',
            onPressed: _confirmDiscardAndExit,
          ),
          title: const Text(
            'Revisar actividades',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
          ),
          backgroundColor: _colors.surface,
          elevation: 0.5,
          actions: [
            IconButton(
              icon: const Icon(Icons.add, color: primaryPurple),
              tooltip: 'Agregar actividad',
              onPressed: _addNewItem,
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                  final twoColumns = constraints.maxWidth >= 820 * scale;
                  final footerInScroll = constraints.maxHeight < 460 * scale;
                  final items = _filteredItems;

                  Widget cardAt(int index) {
                    final item = items[index];
                    return _buildItemCard(item, index, _items.indexOf(item));
                  }

                  final list = CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_storageErrorMessage != null)
                              _buildNotice(
                                icon: Icons.error_outline,
                                message: _storageErrorMessage!,
                                color: _colors.onErrorContainer,
                                background: _colors.errorContainer,
                                onDismiss: () =>
                                    setState(() => _storageErrorMessage = null),
                                dismissLabel: 'Cerrar error',
                              ),
                            if (_hasWrittenNote)
                              SwitchListTile(
                                title: const Text(
                                  'Guardar texto en el Historial',
                                ),
                                value: _keepWrittenNote,
                                onChanged: _isSaving
                                    ? null
                                    : (value) {
                                        setState(
                                          () => _keepWrittenNote = value,
                                        );
                                      },
                              ),
                            if (_series.isNotEmpty) _buildSeriesSection(),
                            if (_items.isNotEmpty) _buildSummaryAndFilters(),
                          ],
                        ),
                      ),
                      if (items.isEmpty &&
                          (_series.isEmpty || _items.isNotEmpty))
                        SliverToBoxAdapter(child: _buildEmptyState())
                      else if (items.isNotEmpty)
                        SliverPadding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          sliver: SliverList.builder(
                            itemCount: twoColumns
                                ? (items.length + 1) ~/ 2
                                : items.length,
                            itemBuilder: (context, index) {
                              if (!twoColumns) return cardAt(index);

                              final first = index * 2;
                              final second = first + 1;
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(child: cardAt(first)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: second < items.length
                                        ? cardAt(second)
                                        : const SizedBox.shrink(),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      if (footerInScroll)
                        SliverToBoxAdapter(child: _buildBottomBar()),
                    ],
                  );

                  if (footerInScroll) return list;

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: list),
                      _buildBottomBar(),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNotice({
    required IconData icon,
    required String message,
    required Color color,
    required Color background,
    required VoidCallback onDismiss,
    required String dismissLabel,
  }) {
    return ColoredBox(
      color: background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: TextStyle(fontSize: 12, color: color),
              ),
            ),
            IconButton(
              icon: Icon(Icons.close, color: color),
              tooltip: dismissLabel,
              onPressed: onDismiss,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _configureSeries(int index) async {
    final edited = await editActivitySeries(context, _series[index]);
    if (!mounted || edited == null) return;
    setState(() => _series[index] = edited);
  }

  Widget _buildSeriesSection() {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Series propuestas', style: text.titleLarge),
          const SizedBox(height: 4),
          const Text(
            'Selecciona las series que quieres guardar. Cada una puede crear hasta 16 actividades.',
          ),
          for (var index = 0; index < _series.length; index++)
            _buildSeriesCard(index),
        ],
      ),
    );
  }

  Widget _buildSeriesCard(int index) {
    final series = _series[index];
    final included = _includedSeries.contains(index);
    final canInclude =
        series.isReady &&
        (included || _includedSeries.length < maxSelectedSeries);
    final text = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LightyearEmblem(icon: Icons.repeat_rounded),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(series.activity.typeLabel, style: text.labelLarge),
                      Text(series.activity.title, style: text.titleMedium),
                    ],
                  ),
                ),
              ],
            ),
            if (series.activity.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(series.activity.description, style: text.bodySmall),
            ],
            const SizedBox(height: 8),
            ActivitySeriesPreview(series: series),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: OutlinedButton.icon(
                onPressed: _isSaving ? null : () => _configureSeries(index),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Configurar serie'),
              ),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Incluir esta serie'),
              subtitle: series.isReady && !canInclude
                  ? const Text('Puedes guardar hasta 8 series por revisión.')
                  : null,
              value: included,
              onChanged: _isSaving || !canInclude
                  ? null
                  : (value) {
                      setState(() {
                        if (value == true) {
                          _includedSeries.add(index);
                        } else {
                          _includedSeries.remove(index);
                        }
                      });
                    },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSummaryAndFilters() {
    return Container(
      color: _colors.surfaceContainerLow,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: _colors.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _items.length == 1
                      ? '1 actividad por revisar'
                      : '${_items.length} actividades por revisar',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              _buildFilterChip(
                'Todos (${_items.length})',
                'all',
                _colors.onSurface,
              ),
              _buildFilterChip('Tareas ($_taskCount)', 'task', primaryPurple),
              _buildFilterChip(
                'Recordatorios ($_reminderCount)',
                'reminder',
                reminderAmber,
              ),
              _buildFilterChip('Eventos ($_eventCount)', 'event', tertiaryBlue),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, String type, Color activeColor) {
    final isSelected = _selectedFilter == type;
    final accent = _readableAccent(activeColor);
    return ChoiceChip(
      label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
      selected: isSelected,
      selectedColor: accent.withValues(alpha: 0.15),
      labelStyle: TextStyle(
        color: isSelected ? accent : _colors.onSurface,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        fontSize: 12,
      ),
      side: BorderSide(color: isSelected ? accent : _colors.outlineVariant),
      onSelected: (_) => setState(() => _selectedFilter = type),
    );
  }

  Widget _buildItemCard(
    ExtractedItem item,
    int filteredIndex,
    int originalIndex,
  ) {
    Color typeColor;
    IconData typeIcon;
    if (item.isTask) {
      typeColor = primaryPurple;
      typeIcon = Icons.check_circle_outline;
    } else if (item.isReminder) {
      typeColor = reminderAmber;
      typeIcon = Icons.notifications_none;
    } else {
      typeColor = tertiaryBlue;
      typeIcon = Icons.event_outlined;
    }

    final effectiveOffsets = _typeDefaults.resolveOffsetsForItem(
      itemType: item.type,
      customItemOffsets: _customOffsetsByIndex[originalIndex],
    );

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: typeColor.withValues(alpha: 0.25), width: 1.2),
      ),
      color: _colors.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _buildDataBadge(
                      icon: typeIcon,
                      label: item.typeLabel.toUpperCase(),
                      color: typeColor,
                    ),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'Editar',
                  onPressed: () => _showEditDialog(item, originalIndex),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.redAccent,
                  ),
                  tooltip: 'Eliminar',
                  onPressed: () => _deleteItem(filteredIndex),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              item.title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            if (item.description.isNotEmpty &&
                item.description != item.title) ...[
              const SizedBox(height: 6),
              Text(
                item.description,
                style: const TextStyle(fontSize: 13, height: 1.3),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (item.isTask &&
                    item.priority != null &&
                    item.priority!.isNotEmpty)
                  _buildDataBadge(
                    icon: Icons.flag_outlined,
                    label: 'Prioridad ${item.priorityLabel ?? item.priority}',
                    color: item.priority == 'high'
                        ? Colors.red.shade700
                        : (item.priority == 'medium'
                              ? Colors.orange.shade800
                              : Colors.teal),
                  ),
                if (item.date != null && item.date!.isNotEmpty)
                  _buildDataBadge(
                    icon: Icons.calendar_today_outlined,
                    label: item.formattedDate ?? item.date!,
                    color: Colors.indigo.shade700,
                  ),
                if (item.time != null && item.time!.isNotEmpty)
                  _buildDataBadge(
                    icon: Icons.access_time,
                    label: item.time!,
                    color: Colors.blueGrey.shade800,
                  ),
                _buildDataBadge(
                  icon: Icons.notifications_active_outlined,
                  label: effectiveOffsets.isEmpty
                      ? 'Sin avisos'
                      : 'Avisos: ${effectiveOffsets.map((m) => NotificationOffset(m).formatLabel()).join(', ')}',
                  color: typeColor,
                ),
                _buildDataBadge(
                  icon: item.status == 'completed'
                      ? Icons.check_circle_outline
                      : (item.status == 'cancelled'
                            ? Icons.cancel_outlined
                            : Icons.pending_outlined),
                  label: item.statusLabel,
                  color: item.status == 'completed'
                      ? secondaryGreen
                      : (item.status == 'cancelled'
                            ? Colors.red
                            : Colors.grey.shade700),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDataBadge({
    required IconData icon,
    required String label,
    required Color color,
  }) {
    final accent = _readableAccent(color);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: accent.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: accent,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _readableAccent(Color color) {
    return _colors.brightness == Brightness.dark
        ? Color.lerp(color, _colors.onSurface, 0.38)!
        : color;
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LightyearEmblem(
              icon: _items.isEmpty
                  ? Icons.rocket_launch_rounded
                  : Icons.search_rounded,
            ),
            const SizedBox(height: 12),
            Text(
              _items.isEmpty
                  ? 'Aún no hay actividades'
                  : 'Sin actividades en este filtro',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_items.isEmpty && (_hasAudio || _hasWrittenNote)) ...[
              const SizedBox(height: 8),
              Text(
                _hasAudio
                    ? 'Puedes guardar la nota de voz o agregar una actividad.'
                    : 'Puedes guardar solo el texto o agregar una actividad.',
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 16),
            if (_items.isEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Agregar actividad'),
                onPressed: _addNewItem,
              )
            else
              OutlinedButton(
                onPressed: () => setState(() => _selectedFilter = 'all'),
                child: const Text('Ver todas'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _colors.surfaceContainerLow,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final cancel = OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              side: BorderSide(color: Colors.grey.shade400),
            ),
            onPressed: _isSaving ? null : _confirmDiscardAndExit,
            child: const Text('Cancelar', textAlign: TextAlign.center),
          );
          final save = ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryPurple,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _isSaving ? null : _promptSaveConfirmation,
            icon: _isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload_outlined),
            label: Text(
              _isSaving
                  ? 'Guardando…'
                  : _totalToSave == 0 && _hasAudio
                  ? 'Guardar nota de voz'
                  : _totalToSave == 0 && _hasWrittenNote && _keepWrittenNote
                  ? 'Guardar texto'
                  : 'Confirmar y guardar (${_totalToSave})',
              textAlign: TextAlign.center,
            ),
          );

          if (constraints.maxWidth < 360 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [save, const SizedBox(height: 8), cancel],
            );
          }

          return Row(
            children: [
              Expanded(child: cancel),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: save),
            ],
          );
        },
      ),
    );
  }
}
