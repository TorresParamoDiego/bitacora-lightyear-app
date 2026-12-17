import 'dart:async';
import 'package:flutter/material.dart';
import '../widgets/lightyear_orbit.dart';
import '../services/audio_recorder_service.dart';
import '../widgets/slide_controls.dart';
import '../services/transcription_api_service.dart';
import '../widgets/transcription_panel.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'text_capture_screen.dart';
import 'user_profile_screen.dart';

/// Pantalla principal que gestiona el módulo de notas de voz de Bitácora Lightyear.
///
/// Implementa una máquina de estados finita ([RecorderState]) para controlar
/// el flujo del usuario: inactivo, grabando, procesando, éxito y error.
/// Coordina el temporizador estricto de 3 minutos, la invocación de servicios
/// de audio/API y muestra los cuadros de diálogo de seguridad para cancelar.
enum RecorderState { idle, recording, success }

class VoiceRecorderScreen extends StatefulWidget {
  const VoiceRecorderScreen({super.key});

  @override
  State<VoiceRecorderScreen> createState() => _VoiceRecorderScreenState();
}

class _VoiceRecorderScreenState extends State<VoiceRecorderScreen> {
  final AudioRecorderService _audioService = AudioRecorderService();

  final AudioPlayer _player = AudioPlayer();
  bool _isPlaying = false;
  Duration _audioDuration = Duration.zero;
  Duration _audioPosition = Duration.zero;
  RecorderState _state = RecorderState.idle;
  Timer? _timer;
  int _secondsElapsed = 0;
  final int _maxSeconds = 180;

  String? _recordedFilePath;
  @override
  void initState() {
    super.initState();

    _player.playerStateStream.listen((state) {
      if (!mounted) return;
      setState(() {
        _isPlaying = state.playing && state.processingState != ProcessingState.completed;
      });
    });

    _player.durationStream.listen((duration) {
      if (!mounted) return;
      setState(() {
        _audioDuration = duration ?? Duration.zero;
      });
    });

    _player.positionStream.listen((position) {
      if (!mounted) return;
      setState(() {
        _audioPosition = position;
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _player.dispose();
    _audioService.dispose();
    super.dispose();
  }

  Future<void> _handleBack() async {
    if (_state == RecorderState.recording) {
      await _requestCancel();
      return;
    }

    if (_state == RecorderState.success && !await _confirmDiscard()) return;
    if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('¿Descartar esta nota?'),
        content: const Text('La grabación aún no está guardada en tu historial.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Conservar')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Descartar')),
        ],
      ),
    );
    if (!mounted || discard != true) return false;
    await _resetState();
    return true;
  }

  bool _starting = false;

  Future<void> _startRecording() async {
    if (_starting) return;
    setState(() => _starting = true);
    try {
      await _audioService.startRecording();
      if (!mounted) return;
      setState(() {
        _state = RecorderState.recording;
        _secondsElapsed = 0;
      });
      _startTimer();
    } catch (e) {
      debugPrint('Error starting recording: $e');
      final msg = e.toString().contains('Permiso')
          ? kIsWeb ? 'Permite el micrófono en los ajustes de este sitio y vuelve a grabar.' : 'Permite el uso del micrófono en los ajustes de la app y vuelve a grabar.'
          : 'No pudimos iniciar la grabación. Comprueba que el micrófono esté disponible y vuelve a intentarlo.';
      if (mounted) _showSnackBar(msg);
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _startTimer() {
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _secondsElapsed++;
      });
      if (_secondsElapsed >= _maxSeconds) {
        _stopRecordingAndSave(autoStopped: true);
      }
    });
  }

  Future<void> _stopRecordingAndSave({bool autoStopped = false}) async {
    _timer?.cancel();
    final path = await _audioService.stopRecording();

    if (_secondsElapsed < 2) {
      _cancelRecording();
      _showSnackBar('Graba al menos dos segundos antes de terminar.');
      return;
    }
    if (path == null || path.isEmpty) {
      _resetState();
      _showSnackBar('No fue posible conservar el archivo de audio.');
      return;
    }
    if (autoStopped) {
      if (!mounted) return;
      await showDialog(
        context: context,
        barrierDismissible: false, // Obliga a interactuar con el botón
        builder: (BuildContext context) {
          return AlertDialog(
            scrollable: true,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            icon: const Icon(
              Icons.timer_off_outlined,
              size: 48,
              color: Colors.orange,
            ),
            title: const Text(
              'Límite alcanzado',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            content: const Text(
              'Tu nota llegó a los tres minutos. Ya puedes escucharla y elegir cómo guardarla.',
              textAlign: TextAlign.center,
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF5C4EE5),
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: () => Navigator.of(context).pop(),
                child: const Text(
                  'Revisar grabación',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          );
        },
      );
    }
    // --------------------------------------------------

    setState(() {
      _state = RecorderState.success;
      _recordedFilePath = path;
    });
  }

  Future<void> _cancelRecording() async {
    _timer?.cancel();
    await _audioService.cancelRecording();
    _resetState();
  }

  Future<void> _resetState() async {
    await _player.stop();

    if (!mounted) return;

    setState(() {
      _state = RecorderState.idle;
      _secondsElapsed = 0;
      _recordedFilePath = null;
    });
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatTime(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _requestCancel() async {
    // 1. Pausamos el tiempo y el audio real del micrófono
    _timer?.cancel();
    await _audioService.pauseRecording();

    // 2. Mostramos el cuadro de confirmación
    if (!mounted) return;
    final bool? shouldCancel = await showDialog<bool>(
      context: context,
      barrierDismissible: false, // Obliga al usuario a tocar un botón
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          icon: const Icon(
            Icons.warning_amber_rounded,
            size: 48,
            color: Colors.redAccent,
          ),
          title: const Text(
            '¿Cancelar grabación?',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
          ),
          content: const Text('Si la descartas, tendrás que grabarla de nuevo.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Descartar')),
            FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Seguir grabando')),
          ],
        );
      },
    );

    // 3. Procesamos la decisión
    if (shouldCancel == true) {
      await _cancelRecording(); // Se destruye el audio
    } else {
      await _audioService.resumeRecording(); // Se reanuda el audio
      _startTimer(); // Se reanuda el cronómetro
    }
  }

  Future<void> _togglePlayback() async {
    final path = _recordedFilePath;
    if (path == null) return;

    try {
      if (_isPlaying) {
        await _player.pause();
        return;
      }

      if (_player.processingState == ProcessingState.idle) {
        if (kIsWeb || path.startsWith('blob:')) {
          await _player.setUrl(path);
        } else {
          await _player.setFilePath(path);
        }
      }

      if (_player.processingState == ProcessingState.completed) {
        await _player.seek(Duration.zero);
      }

      await _player.play();
    } catch (e) {
      debugPrint('Error al reproducir audio: $e');

      if (mounted) {
        _showSnackBar('No fue posible reproducir el audio.');
      }
    }
  }

  Future<void> _seekAudio(double seconds) async {
    await _player.seek(Duration(seconds: seconds.round()));
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes.toString().padLeft(2, '0');
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');

    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: Navigator.of(context).canPop()
            ? BackButton(onPressed: _handleBack)
            : null,
        title: const Text(
          'Nota de voz',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          LightyearProfileButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => const UserProfileScreen()),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                  final wide = constraints.maxWidth >= 740 * scale;
                  return switch (_state) {
                    RecorderState.idle => _buildIdleView(wide),
                    RecorderState.recording => _buildRecordingView(),
                    RecorderState.success => _buildSuccessView(wide),
                  };
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _surface(Widget child, {Color? color}) {
    return Card(
      margin: EdgeInsets.zero,
      color: color,
      elevation: 0,
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    );
  }

  Widget _pair(Widget first, Widget second, bool wide) {
    if (wide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 16),
          Expanded(child: second),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [first, const SizedBox(height: 16), second],
    );
  }

  Widget _buildIdleView(bool wide) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final recorder = _surface(
      SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final orbitSize = constraints.maxWidth.clamp(0.0, 280.0).toDouble();
                final buttonSize = orbitSize * .55;
                final inlineLabel = buttonSize >= 144 &&
                    MediaQuery.textScalerOf(context).scale(12) <= 14;
                return Column(
                  children: [
                    LightyearOrbit(
                      size: orbitSize,
                      child: SizedBox.square(
                        dimension: buttonSize,
                        child: FilledButton(
                          onPressed: _starting ? null : _startRecording,
                          style: FilledButton.styleFrom(
                            backgroundColor: lightyearViolet,
                            foregroundColor: Colors.white,
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          child: Semantics(
                            label: 'Iniciar grabación',
                            excludeSemantics: true,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.mic_rounded, size: buttonSize * .29),
                                if (inlineLabel) ...[
                                  const SizedBox(height: 5),
                                  const Text('Toca para iniciar', textAlign: TextAlign.center),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!inlineLabel && !_starting)
                      Text('Toca para iniciar',
                          textAlign: TextAlign.center, style: theme.textTheme.titleMedium),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Text(
              _starting ? 'Abriendo el micrófono…' : 'Hasta 3 minutos por nota',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
              semanticsLabel: _starting ? 'Abriendo el micrófono' : null,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _starting
                  ? null
                  : () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const TextCaptureScreen()),
                      ),
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('Escribir o pegar texto'),
            ),
          ],
        ),
      ),
      color: colors.surfaceContainerLow,
    );
    final example = _surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LightyearEmblem(icon: Icons.rocket_launch_rounded),
          const SizedBox(height: 8),
          Text('Prueba con un dictado', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(
            '«Mañana tengo que enviar el reporte a las diez de la mañana».',
            style: theme.textTheme.bodyLarge,
          ),
          const SizedBox(height: 12),
          Text(
            'Puedes corregir el texto y revisar las actividades antes de guardar.',
            style: TextStyle(color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
    return _pair(recorder, example, wide);
  }

  Widget _buildRecordingView() {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: _surface(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.9, end: 1.0),
                duration: MediaQuery.of(context).disableAnimations
                    ? Duration.zero : const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                builder: (_, scale, child) => Transform.scale(scale: scale, child: child),
                child: Icon(Icons.mic_rounded, color: colors.error, size: 64),
              ),
              Text(
                'Grabando',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(color: colors.error),
              ),
              const SizedBox(height: 20),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  _formatTime(_secondsElapsed),
                  style: theme.textTheme.displayMedium,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Límite: ${_formatTime(_maxSeconds)}',
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 18),
              LinearProgressIndicator(
                value: (_secondsElapsed / _maxSeconds).clamp(0.0, 1.0).toDouble(),
              ),
              const SizedBox(height: 22),
              SlideControls(
                onCancel: _requestCancel,
                onStopAndSave: () => _stopRecordingAndSave(autoStopped: false),
              ),
              const SizedBox(height: 8),
              Text(
                'Toca o desliza hacia Cancelar o Terminar.',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSuccessView(bool wide) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final duration = _audioDuration.inMilliseconds;
    final player = _surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Grabación lista', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              onPressed: _togglePlayback,
              icon: Icon(_isPlaying ? Icons.pause : Icons.play_arrow),
              label: Text(_isPlaying ? 'Pausar' : 'Escuchar grabación'),
            ),
          ),
          const SizedBox(height: 8),
          Slider(
            value: _audioPosition.inMilliseconds.clamp(0, duration).toDouble(),
            max: duration > 0 ? duration.toDouble() : 1.0,
            onChanged: duration > 0 ? (position) => _seekAudio(position / 1000) : null,
          ),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(_formatDuration(_audioPosition)),
              Text(_formatDuration(_audioDuration)),
            ],
          ),
        ],
      ),
      color: colors.surfaceContainerHigh,
    );
    final next = _surface(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Revisar y guardar', style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Puedes corregir la transcripción o guardar solamente el audio.'),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _openTranscription,
            icon: const Icon(Icons.notes),
            label: const Text('Continuar con transcripción'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _confirmDiscard,
            style: TextButton.styleFrom(foregroundColor: colors.error),
            child: const Text('Descartar y volver a grabar'),
          ),
        ],
      ),
    );
    return _pair(player, next, wide);
  }

  Future<void> _openTranscription() async {
    final path = _recordedFilePath;
    if (path == null) return;
    await _player.pause();
    if (!mounted || _recordedFilePath != path) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _TranscriptionPage(
        audioPath: path,
        durationSeconds: _secondsElapsed,
      )),
    );
  }
}

class _TranscriptionPage extends StatefulWidget {
  const _TranscriptionPage({required this.audioPath, required this.durationSeconds});

  final int durationSeconds;

  final String audioPath;

  @override
  State<_TranscriptionPage> createState() => _TranscriptionPageState();
}

class _TranscriptionPageState extends State<_TranscriptionPage> {
  final _apiService = TranscriptionApiService();

  @override
  void dispose() {
    _apiService.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transcripción')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
              child: TranscriptionPanel(
                audioPath: widget.audioPath,
                durationSeconds: widget.durationSeconds,
                apiService: _apiService,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
