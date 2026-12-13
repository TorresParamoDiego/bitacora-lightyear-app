import 'package:flutter/material.dart';
import '../widgets/lightyear_orbit.dart';
import '../models/recording_item.dart';
import '../services/activities_api_service.dart';
import 'transcription_detail_screen.dart';
import 'user_profile_screen.dart';

enum _RecordingAction { deleteNote, deleteAll }

class TranscriptionsScreen extends StatefulWidget {
  const TranscriptionsScreen({super.key, this.onRecord});

  final VoidCallback? onRecord;

  @override
  State<TranscriptionsScreen> createState() => _TranscriptionsScreenState();
}

class _TranscriptionsScreenState extends State<TranscriptionsScreen> {
  final ActivitiesApiService _apiService = ActivitiesApiService();
  late Future<List<RecordingItem>> _futureRecordings;
  String? _busyRecordingId;

  @override
  void initState() {
    super.initState();
    _loadRecordings();
  }

  void _loadRecordings() {
    setState(() {
      _futureRecordings = _apiService.getRecordings(includePending: true);
    });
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
            title: Text(counts == null ? '¿Eliminar esta nota?' : '¿Eliminar todo?'),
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
      final completed = await _apiService.deleteRecording(recording.id, deleteAll: counts);
      if (!mounted) return;
      _showDeletionMessage(completed
          ? 'Borrado completado.'
          : 'El audio quedó pendiente de borrar. Puedes reintentarlo desde el historial.');
    } on RecordingDeletionConflict {
      if (mounted) {
        _showDeletionMessage('Las cantidades cambiaron. Vuelve a elegir «Eliminar todo» para revisarlas.');
      }
    } catch (_) {
      if (mounted) {
        _showDeletionMessage(refresh
            ? 'No pudimos confirmar el borrado. Actualizamos el historial para comprobarlo.'
            : 'No pudimos consultar las cantidades. Intenta de nuevo.');
      }
    } finally {
      if (mounted) {
        setState(() => _busyRecordingId = null);
        if (refresh) _loadRecordings();
      }
    }
  }

  void _showDeletionMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _recordingMenu(RecordingItem recording) {
    if (_busyRecordingId == recording.id) {
      return const SizedBox.square(
        dimension: 24,
        child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Procesando borrado'),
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
          child: Text(recording.isTextNote ? 'Eliminar nota' : 'Eliminar nota y audio'),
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
        title: const Text('Historial de notas'),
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
      body: FutureBuilder<List<RecordingItem>>(
        future: _futureRecordings,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: _loadRecordings,
                child: const Text('No se pudo cargar el historial. Reintentar'),
              ),
            );
          }
          if ((snapshot.data ?? []).isEmpty) {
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

          final recordings = snapshot.data!;
          final colors = Theme.of(context).colorScheme;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: recordings.length,
                  itemBuilder: (context, index) {
                    final rec = recordings[index];
                    if (rec.deletionPending) {
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.hourglass_empty_rounded),
                          title: const Text('Borrado de audio pendiente'),
                          subtitle: Text(_busyRecordingId == rec.id
                              ? 'Eliminando audio…'
                              : 'Toca para reintentar'),
                          onTap: _busyRecordingId == null ? () => _deleteRecording(rec) : null,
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
                          child: Icon(rec.isTextNote ? Icons.notes_rounded : Icons.mic, color: colors.onPrimaryContainer),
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
                        trailing: _recordingMenu(rec),
                        onTap: _busyRecordingId != null ? null : () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  TranscriptionDetailScreen(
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
        },
      ),
    );
  }
}
