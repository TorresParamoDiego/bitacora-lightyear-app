import '../services/account_cache.dart';

import 'package:flutter/material.dart';

import '../widgets/lightyear_orbit.dart';
import '../models/recording_item.dart';
import '../services/activities_api_service.dart';
import 'transcription_detail_screen.dart';
import 'user_profile_screen.dart';

enum _RecordingAction { deleteNote, deleteAll }

class TranscriptionsScreen extends StatefulWidget {
  const TranscriptionsScreen({
    super.key,
    this.onRecord,
    this.picker = false,
    this.active = true,
  });
  final bool picker;
  final bool active;

  final VoidCallback? onRecord;

  @override
  State<TranscriptionsScreen> createState() => _TranscriptionsScreenState();
}

class _TranscriptionsScreenState extends State<TranscriptionsScreen> {
  final ActivitiesApiService _apiService = ActivitiesApiService();
  late Future<RecordingPage> _futureRecordings;
  final List<RecordingItem> _extra = [];
  String? _cursor;
  bool _moreBusy = false;
  bool _failed = false;
  int _version = 0;
  final _age = Stopwatch();
  int _revision = -1;
  bool _fetching = false;

  @override
  void didUpdateWidget(covariant TranscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active ||
        oldWidget.active ||
        _busyRecordingId != null ||
        _moreBusy)
      return;
    if (_revision != AccountCache.notesRevision ||
        (!_fetching &&
            (!_age.isRunning || _age.elapsed >= const Duration(seconds: 30)))) {
      _loadRecordings();
    }
  }

  late Future<List<RecordingItem>?> _local;
  String? _busyRecordingId;

  @override
  void initState() {
    super.initState();
    _loadRecordings();
  }

  void _loadRecordings() {
    setState(() {
      _local = AccountCache().notes();
      _cursor = null;
      _extra.clear();
      _moreBusy = false;
      _failed = false;
      _age.stop();
      _fetching = true;
      _revision = AccountCache.notesRevision;
      final version = ++_version;
      _futureRecordings = _apiService
          .recordingPage()
          .then((page) {
            if (mounted && version == _version) {
              _cursor = page.next;
              _age
                ..reset()
                ..start();
            }
            return page;
          })
          .whenComplete(() {
            if (version == _version) _fetching = false;
          });
    });
  }

  Future<void> _loadMore() async {
    final cursor = _cursor;
    if (cursor == null || _moreBusy || _busyRecordingId != null) return;
    final version = _version;
    setState(() => _moreBusy = true);
    try {
      final page = await _apiService.recordingPage(cursor: cursor);
      if (!mounted || version != _version) return;
      setState(() {
        _extra.addAll(page.notes);
        _cursor = page.next;
        _failed = false;
      });
    } catch (_) {
      if (mounted && version == _version) setState(() => _failed = true);
    } finally {
      if (mounted && version == _version) setState(() => _moreBusy = false);
    }
  }

  Future<void> _deleteRecording(
    RecordingItem recording, {
    bool deleteAll = false,
  }) async {
    if (_busyRecordingId != null) return;
    setState(() => _busyRecordingId = recording.id);
    var refresh = false;
    try {
      final counts = deleteAll
          ? await _apiService.previewRecordingDeletion(recording.id)
          : null;
      if (!mounted) return;

      if (!recording.deletionPending) {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            scrollable: true,
            title: Text(
              counts == null ? '¿Eliminar esta nota?' : '¿Eliminar todo?',
            ),
            content: Text(
              counts == null
                  ? (recording.isTextNote
                        ? 'Se eliminará el texto de la nota. Tus actividades y sus avisos seguirán disponibles.'
                        : 'Se eliminarán el audio y la transcripción. Tus actividades y sus avisos seguirán disponibles.')
                  : '${recording.isTextNote ? 'Se eliminará el texto de la nota' : 'Se eliminarán el audio y la transcripción'} y los siguientes elementos vinculados:\n\n'
                        '• Actividades: ${counts.activities}\n'
                        '• Avisos guardados: ${counts.notices}\n\n'
                        'El conteo incluye avisos ya enviados. El borrado es permanente.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  foregroundColor: Theme.of(dialogContext).colorScheme.onError,
                ),
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: Text(counts == null ? 'Eliminar nota' : 'Eliminar todo'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
      }

      refresh = true;
      final completed = await _apiService.deleteRecording(
        recording.id,
        deleteAll: counts,
      );
      if (!mounted) return;
      _showDeletionMessage(
        completed ? 'Borrado completado.' : 'El audio quedó pendiente de borrar. Puedes reintentarlo desde el historial.',
      );
    } on RecordingDeletionConflict {
      if (mounted) {
        _showDeletionMessage(
          'Las cantidades cambiaron. Vuelve a elegir «Eliminar todo» para revisarlas.',
        );
      }
    } catch (_) {
      if (mounted) {
        _showDeletionMessage(
          refresh
              ? 'No pudimos confirmar el borrado. Actualizamos el historial para comprobarlo.'
              : 'No pudimos consultar las cantidades. Intenta de nuevo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busyRecordingId = null);
        if (refresh) _loadRecordings();
      }
    }
  }

  void _showDeletionMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _recordingMenu(RecordingItem recording) {
    if (_busyRecordingId == recording.id) {
      return const SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          semanticsLabel: 'Procesando borrado',
        ),
      );
    }
    return PopupMenuButton<_RecordingAction>(
      enabled: _busyRecordingId == null,
      tooltip: 'Opciones de la nota',
      onSelected: (action) => _deleteRecording(
        recording,
        deleteAll: action == _RecordingAction.deleteAll,
      ),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: _RecordingAction.deleteNote,
          child: Text(
            recording.isTextNote ? 'Eliminar nota' : 'Eliminar nota y audio',
          ),
        ),
        PopupMenuItem(
          value: _RecordingAction.deleteAll,
          child: Text('Eliminar todo, incluidas las actividades'),
        ),
      ],
    );
  }

  String _formatDate(String? isoDate) {
    if (isoDate == null) return 'Fecha desconocida';
    try {
      final date = DateTime.parse(isoDate).toLocal();
      return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return isoDate;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.picker ? 'Filtrar por nota' : 'Historial de notas'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _busyRecordingId == null ? _loadRecordings : null,
          ),
          LightyearProfileButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const UserProfileScreen()),
            ),
          ),
        ],
      ),
      body: FutureBuilder<RecordingPage>(
        key: ObjectKey(_futureRecordings),
        future: _futureRecordings,
        builder: (context, snapshot) => FutureBuilder<List<RecordingItem>?>(
          future: _local,
          builder: (context, local) {
            final records = snapshot.data?.notes ?? local.data;
            if (records == null &&
                (snapshot.connectionState == ConnectionState.waiting ||
                    local.connectionState == ConnectionState.waiting)) {
              return const Center(child: CircularProgressIndicator());
            }
            if (records == null) {
              return Center(
                child: TextButton(
                  onPressed: _loadRecordings,
                  child: const Text(
                    'No se pudo cargar el historial. Reintentar',
                  ),
                ),
              );
            }
            return Column(
              children: [
                if (snapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator(),
                if (snapshot.hasError)
                  TextButton(
                    onPressed: _loadRecordings,
                    child: const Text('Copia local · Reintentar actualización'),
                  ),
                Expanded(
                  child: _history(
                    {
                      for (final note in [...records, ..._extra])
                        if (!widget.picker || !note.deletionPending)
                          note.id: note,
                    }.values.toList(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _history(List<RecordingItem> recordings) {
    if (recordings.isEmpty && _cursor == null) {
      final theme = Theme.of(context);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const LightyearEmblem(icon: Icons.graphic_eq_rounded),
                    const SizedBox(height: 12),
                    Text(
                      'Aún no hay notas',
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tus notas de voz y escritas aparecerán aquí.',
                      textAlign: TextAlign.center,
                    ),
                    if (widget.onRecord != null) ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: widget.onRecord,
                        icon: const Icon(Icons.mic),
                        label: const Text('Grabar una nota'),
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

    final colors = Theme.of(context).colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: recordings.length + (_cursor == null ? 0 : 1),
          itemBuilder: (context, index) {
            if (index == recordings.length) {
              return Padding(
                padding: const EdgeInsets.all(14),
                child: Center(
                  child: _moreBusy
                      ? const CircularProgressIndicator()
                      : OutlinedButton(
                          onPressed: _busyRecordingId == null
                              ? _loadMore
                              : null,
                          child: Text(
                            _failed ? 'Reintentar carga' : 'Cargar más notas',
                          ),
                        ),
                ),
              );
            }
            final rec = recordings[index];
            if (rec.deletionPending) {
              return Card(
                child: ListTile(
                  leading: const Icon(Icons.hourglass_empty_rounded),
                  title: const Text('Borrado de audio pendiente'),
                  subtitle: Text(
                    _busyRecordingId == rec.id
                        ? 'Eliminando audio…'
                        : 'Toca para reintentar',
                  ),
                  onTap: _busyRecordingId == null
                      ? () => _deleteRecording(rec)
                      : null,
                ),
              );
            }
            return Card(
              margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor: colors.primaryContainer,
                  child: Icon(
                    rec.isTextNote ? Icons.notes_rounded : Icons.mic,
                    color: colors.onPrimaryContainer,
                  ),
                ),
                title: Text(
                  rec.transcript?.isNotEmpty == true
                      ? rec.transcript!
                      : 'Audio sin transcribir',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: Text(
                  '${rec.isTextNote ? 'Nota escrita' : 'Nota de voz'} · ${_formatDate(rec.createdAt)}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: widget.picker
                    ? const Icon(Icons.chevron_right_rounded)
                    : _recordingMenu(rec),
                onTap: _busyRecordingId != null
                    ? null
                    : () {
                        if (widget.picker) {
                          Navigator.pop(context, rec);
                          return;
                        }
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => TranscriptionDetailScreen(
                              recording: rec,
                              onTranscriptSaved: _loadRecordings,
                            ),
                          ),
                        );
                      },
              ),
            );
          },
        ),
      ),
    );
  }
}
