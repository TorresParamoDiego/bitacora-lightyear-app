import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../models/activity_item.dart';
import '../models/recording_item.dart';
import '../services/activities_api_service.dart';
import 'activity_detail_screen.dart';

class TranscriptionDetailScreen extends StatefulWidget {
  final RecordingItem recording;

  const TranscriptionDetailScreen({super.key, required this.recording});

  @override
  State<TranscriptionDetailScreen> createState() =>
      _TranscriptionDetailScreenState();
}

class _TranscriptionDetailScreenState extends State<TranscriptionDetailScreen> {
  final ActivitiesApiService _apiService = ActivitiesApiService();
  final AudioPlayer _player = AudioPlayer();
  late Future<List<ActivityItem>> _futureActivities;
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
    unawaited(_player.dispose());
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
    await _player.pause();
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

  @override
  Widget build(BuildContext context) {
    final transcript = widget.recording.transcript?.trim() ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Nota de voz')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _buildPlaybackControl(),
          const SizedBox(height: 20),
          Text('Transcripción', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          SelectableText(transcript.isEmpty ? 'Sin transcripción.' : transcript),
          const Divider(height: 32),
          Text(
            'Actividades generadas',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          FutureBuilder<List<ActivityItem>>(
            future: _futureActivities,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () =>
                      setState(() => _futureActivities = _loadActivities()),
                  child: const Text('No se pudieron cargar las actividades. Reintentar'),
                );
              }
              final items = snapshot.data ?? [];
              if (items.isEmpty) {
                return const Text('No hay actividades de esta grabación.');
              }
              return Column(
                children: [
                  for (final item in items)
                    ListTile(
                      leading: Icon(
                        item.status == 'completed'
                            ? Icons.check_circle
                            : Icons.task_alt,
                      ),
                      title: Text(item.title),
                      subtitle: Text(item.type.toUpperCase()),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openActivity(item),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
