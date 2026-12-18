import 'package:flutter/material.dart';

import 'lightyear_orbit.dart';
import '../models/extracted_item.dart';
import '../models/activity_series.dart';
import '../models/transcription_result.dart';
import '../services/transcription_api_service.dart';
import '../services/analysis_api_service.dart';
import '../screens/analysis_review_screen.dart';

/// Widget reutilizable. Pásale la ruta del audio ya grabado por tu pantalla actual.
class TranscriptionPanel extends StatefulWidget {
  const TranscriptionPanel({
    super.key,
    required this.audioPath,
    this.durationSeconds,
    required this.apiService,
    this.onTranscriptReady,
  });

  final int? durationSeconds;
  final String audioPath;
  final TranscriptionApiService apiService;
  final ValueChanged<String>? onTranscriptReady;

  @override
  State<TranscriptionPanel> createState() => _TranscriptionPanelState();
}

class _TranscriptionPanelState extends State<TranscriptionPanel> {
  bool _loading = false;
  String? _error;
  TranscriptionResult? _result;
  final TextEditingController _textController = TextEditingController();
  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  Future<void> _transcribe() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.apiService.transcribeAudio(widget.audioPath);
      if (!mounted) return;
      setState(() {
        _result = result;
        if (result.completada) _textController.text = result.transcripcion;
      });
      if (result.completada)
        widget.onTranscriptReady?.call(result.transcripcion);
    } catch (e) {
      debugPrint('Transcripción: ${e.runtimeType}');
      if (mounted)
        setState(
          () => _error = e is TranscriptionLimit ? e.message : 'No pudimos transcribir la nota. Puedes reintentar o guardar solo el audio.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _transcribe();
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final wide = constraints.maxWidth >= 740 * scale;
        final transcript = _buildTranscript();
        final actions = _buildActions();
        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 3, child: transcript),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: actions),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [transcript, const SizedBox(height: 12), actions],
        );
      },
    );
  }

  Widget _buildTranscript() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasTranscript = _result?.completada == true && _error == null;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LightyearEmblem(icon: Icons.notes_rounded),
            const SizedBox(height: 8),
            Text('Texto de la nota', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            if (_loading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 12),
              const Text('Transcribiendo nota de voz…'),
            ] else if (hasTranscript)
              TextField(
                controller: _textController,
                minLines: 4,
                maxLines: 12,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  labelText: 'Transcripción',
                ),
                style: theme.textTheme.bodyLarge,
              )
            else ...[
              Text(
                _error ??
                    (_result == null
                        ? 'Preparando la transcripción…'
                        : _result!.estado == 'sin_voz'
                        ? 'No distinguimos palabras. Puedes conservar el audio.'
                        : 'No pudimos obtener el texto de la nota.'),
                style: TextStyle(
                  color: _error == null ? colors.onSurface : colors.error,
                ),
              ),
              if (_error != null || _result != null)
                TextButton.icon(
                  onPressed: _transcribe,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Reintentar'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActions() {
    final theme = Theme.of(context);
    final canAnalyze =
        !_loading && _error == null && _result?.completada == true;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Revisar y guardar', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Revisa las actividades sugeridas o conserva la grabación como nota de voz.',
            ),
            if (canAnalyze) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _isAnalyzing ? null : _analyzeContent,
                icon: _isAnalyzing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome),
                label: Text(
                  _isAnalyzing ? 'Analizando…' : 'Analizar actividades',
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _isAnalyzing ? null : () => _openReview(const []),
              icon: const Icon(Icons.save_outlined),
              label: const Text('Guardar solo la nota de voz'),
            ),
            if (_analysisError != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _analysisError!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool _isAnalyzing = false;
  String? _analysisError;

  Future<void> _analyzeContent() async {
    final transcript = _textController.text.trim();
    if (_isAnalyzing) return;
    if (transcript.isEmpty) {
      setState(
        () => _analysisError =
            'Escribe lo que quieres recordar o guarda solo el audio.',
      );
      return;
    }

    setState(() {
      _isAnalyzing = true;
      _analysisError = null;
    });

    final analysisService = AnalysisApiService();
    try {
      final result = await analysisService.analyzeTranscription(transcript);
      if (mounted) {
        _openReview(
          result.items,
          series: result.series,
          transcript: transcript,
        );
      }
    } catch (e) {
      if (mounted)
        setState(
          () => _analysisError = e is AnalysisLimit ? e.message : 'No pudimos buscar actividades. Puedes volver a intentarlo o guardar la nota de voz.',
        );
    } finally {
      analysisService.close();
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  void _openReview(
    List<ExtractedItem> items, {
    List<ActivitySeries> series = const [],
    String? transcript,
  }) {
    final noteText = transcript ?? _textController.text.trim();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AnalysisReviewScreen(
          initialItems: items,
          initialSeries: series,
          rawTranscription: noteText,
          audioPath: widget.audioPath,
          durationSeconds: widget.durationSeconds,
        ),
      ),
    );
  }
}
