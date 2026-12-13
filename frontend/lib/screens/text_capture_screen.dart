import 'package:flutter/material.dart';

import '../services/analysis_api_service.dart';
import '../widgets/lightyear_orbit.dart';
import 'analysis_review_screen.dart';

class TextCaptureScreen extends StatefulWidget {
  const TextCaptureScreen({super.key});

  @override
  State<TextCaptureScreen> createState() => _TextCaptureScreenState();
}

class _TextCaptureScreenState extends State<TextCaptureScreen> {
  final _text = TextEditingController();
  final _analysis = AnalysisApiService();
  bool _analyzing = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    _analysis.close();
    super.dispose();
  }

  Future<void> _analyze() async {
    final text = _text.text.trim();
    if (_analyzing || text.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _analyzing = true;
      _error = null;
    });

    try {
      final result = await _analysis.analyzeTranscription(text);
      if (!mounted) return;
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AnalysisReviewScreen(
            initialItems: result.items,
            initialSeries: result.series,
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'No pudimos analizar tu texto. Sigue aquí para que puedas volver a intentarlo.';
      });
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Escribir o pegar texto', overflow: TextOverflow.ellipsis),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Center(
                        child: LightyearEmblem(icon: Icons.edit_note_rounded),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _text,
                        readOnly: _analyzing,
                        minLines: 4,
                        maxLines: 10,
                        keyboardType: TextInputType.multiline,
                        textInputAction: TextInputAction.newline,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'Texto para analizar',
                          hintText: 'Mañana debo enviar el reporte. Recuérdame regar las plantas cada dos días durante dos semanas.',
                          alignLabelWithHint: true,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) {
                          if (_error != null) setState(() => _error = null);
                        },
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _text,
                        builder: (context, value, _) => FilledButton.icon(
                          onPressed: _analyzing || value.text.trim().isEmpty
                              ? null
                              : _analyze,
                          icon: _analyzing
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.auto_awesome_outlined),
                          label: Text(_analyzing ? 'Analizando…' : 'Analizar texto'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
