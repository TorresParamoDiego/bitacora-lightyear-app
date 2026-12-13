import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../models/activity_item.dart';
import '../models/recording_item.dart';
import '../services/activities_api_service.dart';
import '../widgets/lightyear_orbit.dart';
import 'activity_detail_screen.dart';

class TranscriptionDetailScreen extends StatefulWidget {
  final RecordingItem recording;

  const TranscriptionDetailScreen({
    super.key,
    required this.recording,
    this.onTranscriptSaved,
  });

  final VoidCallback? onTranscriptSaved;

  @override
  State<TranscriptionDetailScreen> createState() =>
      _TranscriptionDetailScreenState();
}

class _TranscriptionDetailScreenState extends State<TranscriptionDetailScreen> {
  final ActivitiesApiService _apiService = ActivitiesApiService();
  late final AudioPlayer _player = AudioPlayer();
  late Future<List<ActivityItem>> _futureActivities;
  late String _transcript = widget.recording.transcript ?? '';
  bool _loadingAudio = false;
  bool _sourceLoaded = false;
  String? _audioError;

  @override
  void initState() {
    super.initState();
    _futureActivities = _loadActivities();
  }

  @override
  void dispose() {
    if (!widget.recording.isTextNote) unawaited(_player.dispose());
    super.dispose();
  }

  Future<List<ActivityItem>> _loadActivities() =>
      _apiService.getActivities(recordingId: widget.recording.id);

  Future<void> _togglePlayback() async {
    if (_loadingAudio) return;
    setState(() {
      _loadingAudio = true;
      _audioError = null;
    });

    try {
      final completed = _player.processingState == ProcessingState.completed;
      if (_player.playing && !completed) {
        await _player.pause();
        return;
      }

      if (!_sourceLoaded || completed) {
        final url = await _apiService.getRecordingAudioUrl(widget.recording.id);
        if (!mounted) return;
        await _player.setUrl(url);
        _sourceLoaded = true;
      }

      if (mounted) unawaited(_play());
    } catch (_) {
      _showAudioError();
    } finally {
      if (mounted) setState(() => _loadingAudio = false);
    }
  }

  Future<void> _play() async {
    try {
      await _player.play();
    } catch (_) {
      _showAudioError();
    }
  }

  void _showAudioError() {
    if (!mounted) return;
    setState(() {
      _sourceLoaded = false;
      _audioError = 'No se pudo reproducir el audio. Intenta de nuevo.';
    });
  }

  Future<void> _openActivity(ActivityItem item) async {
    if (!widget.recording.isTextNote) await _player.pause();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivityDetailScreen(itemId: item.id),
      ),
    );
    if (mounted) setState(() => _futureActivities = _loadActivities());
  }

  Widget _buildPlaybackControl() {
    return StreamBuilder<PlayerState>(
      stream: _player.playerStateStream,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state?.playing == true &&
            state?.processingState != ProcessingState.completed;
        final label = _loadingAudio
            ? 'Cargando audio…'
            : playing
                ? 'Pausar'
                : 'Reproducir audio';

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: _loadingAudio ? null : _togglePlayback,
              icon: Icon(playing ? Icons.pause : Icons.play_arrow),
              label: Text(label),
            ),
            if (_audioError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_audioError!),
              ),
          ],
        );
      },
    );
  }

  Future<void> _editTranscript() async {
    final updated = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TranscriptEditDialog(
        transcript: _transcript,
        isTextNote: widget.recording.isTextNote,
        save: (text) => _apiService.updateRecordingTranscript(widget.recording.id, text),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() => _transcript = updated);
    widget.onTranscriptSaved?.call();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(widget.recording.isTextNote
          ? 'Texto guardado'
          : 'Transcripción guardada')),
    );
  }

  Widget _section({
    required IconData icon,
    required String title,
    required Widget child,
  }) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LightyearEmblem(icon: icon),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(title, style: Theme.of(context).textTheme.titleLarge),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }

  Widget _linkedActivities() {
    return FutureBuilder<List<ActivityItem>>(
      future: _futureActivities,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator(
            semanticsLabel: 'Cargando actividades',
          );
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('No pudimos cargar las actividades de esta nota.'),
              TextButton(
                onPressed: () => setState(() => _futureActivities = _loadActivities()),
                child: const Text('Reintentar'),
              ),
            ],
          );
        }

        final items = snapshot.data ?? [];
        if (items.isEmpty) {
          return const Text('Esta nota no tiene actividades vinculadas.');
        }
        return Column(
          children: [
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  item.status == 'completed' ? Icons.check_circle : Icons.task_alt,
                ),
                title: Text(item.title),
                subtitle: Text(switch (item.type.toLowerCase()) {
                  'task' => 'Tarea',
                  'event' => 'Evento',
                  'reminder' => 'Recordatorio',
                  _ => 'Actividad',
                }),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _openActivity(item),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final transcript = _transcript.trim();
    final isText = widget.recording.isTextNote;
    final note = _section(
      icon: isText ? Icons.notes_rounded : Icons.graphic_eq_rounded,
      title: isText ? 'Texto de la nota' : 'Grabación',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isText) ...[
            _buildPlaybackControl(),
            const Divider(height: 32),
            Text('Transcripción', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
          ],
          if (transcript.isEmpty)
            const Text('Esta nota se guardó sin texto.')
          else
            SelectableText(transcript),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _editTranscript,
            icon: const Icon(Icons.edit_outlined),
            label: Text(isText
                ? 'Editar texto'
                : transcript.isEmpty ? 'Agregar transcripción' : 'Editar transcripción'),
          ),
        ],
      ),
    );
    final activities = _section(
      icon: Icons.rocket_launch_rounded,
      title: 'Actividades de esta nota',
      child: _linkedActivities(),
    );
    return Scaffold(
      appBar: AppBar(title: Text(isText ? 'Nota escrita' : 'Nota de voz')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final wide = constraints.maxWidth >= 820 * scale;
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1080),
                  child: wide
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 3, child: note),
                            const SizedBox(width: 16),
                            Expanded(flex: 2, child: activities),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [note, const SizedBox(height: 16), activities],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TranscriptEditDialog extends StatefulWidget {
  const _TranscriptEditDialog({required this.transcript, required this.save, required this.isTextNote});

  final String transcript;
  final bool isTextNote;
  final Future<String> Function(String) save;

  @override
  State<_TranscriptEditDialog> createState() => _TranscriptEditDialogState();
}

class _TranscriptEditDialogState extends State<_TranscriptEditDialog> {
  late final _controller = TextEditingController(text: widget.transcript);
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final text = _controller.text.trim();
    if (text == widget.transcript.trim()) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await widget.save(text);
      if (mounted) Navigator.of(context).pop(saved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No pudimos confirmar el guardado. Tu edición sigue aquí.';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        scrollable: true,
        constraints: const BoxConstraints(maxWidth: 660),
        title: Text(widget.isTextNote ? 'Editar texto' : 'Editar transcripción'),
        content: SizedBox(
          width: 570,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Los cambios se guardan solo en el texto de esta nota.'),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _controller,
                  readOnly: _saving,
                  textCapitalization: TextCapitalization.sentences,
                  minLines: 3,
                  maxLines: 8,
                  maxLength: 50000,
                  decoration: InputDecoration(
                    labelText: widget.isTextNote ? 'Texto de la nota' : 'Transcripción',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (text) {
                    final value = text?.trim() ?? '';
                    if (value.isEmpty) return 'Escribe el texto de la nota';
                    if (value.runes.length > 50000) return 'Acorta el texto a 50,000 caracteres';
                    return null;
                  },
                ),
                if (_error != null)
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Guardando…' : 'Guardar texto'),
          ),
        ],
      ),
    );
  }
}
