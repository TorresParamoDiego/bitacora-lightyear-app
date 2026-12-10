import 'dart:async';
import 'package:flutter/material.dart';
import '../services/audio_recorder_service.dart';
import '../widgets/slide_controls.dart';
import '../services/transcription_api_service.dart';
import '../widgets/transcription_panel.dart';
import 'transcription_tester_screen.dart';
import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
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
        _isPlaying = state.playing;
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

    if (_state == RecorderState.success) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text('¿Salir de la grabación?'),
          content: const Text(
            'El audio todavía no se ha procesado. '
            'Si sales, se perderá de esta pantalla.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Quedarme'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salir'),
            ),
          ],
        ),
      );

      if (leave != true || !mounted) return;

      await _player.stop();
    }

    if (!mounted) return;

    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      _resetState();
    }
  }

  Future<void> _startRecording() async {
    try {
      await _audioService.startRecording();
      setState(() {
        _state = RecorderState.recording;
        _secondsElapsed = 0;
      });
      _startTimer();
    } catch (e) {
      debugPrint('Error starting recording: $e');
      final msg = e.toString().contains('Permiso')
          ? 'Error: Permiso de micrófono denegado'
          : 'Error al iniciar grabación: $e';
      _showSnackBar(msg);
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
      _showSnackBar('La grabación es demasiado corta.');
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
            backgroundColor: Colors.white,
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
              'Se alcanzó el tiempo máximo de grabación (3:00 min).\nLa captura se detuvo automáticamente para optimizar el análisis.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black87),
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
                  'Entendido, procesar audio',
                      textAlign: TextAlign.center,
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
          backgroundColor: Colors.white,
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
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Si cancelas ahora, el audio no se guardará y no se creará ningún registro en tu bitácora.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.black87, fontSize: 16),
              ),
              const SizedBox(height: 24),
              // Botones
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.mic, color: Colors.white),
                label: const Text(
                  'Continuar grabando',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF5C4EE5),
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(
                  Icons.cancel_presentation,
                  color: Colors.white,
                ),
                label: const Text(
                  'Cancelar grabación',
                  style: TextStyle(color: Colors.white, fontSize: 16),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  minimumSize: const Size(double.infinity, 56),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              // Caja de información de seguridad
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F9FA),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      color: Color(0xFF5C4EE5),
                      size: 24,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Confirmación de seguridad',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'La interrupción forzada requiere verificación para evitar pérdidas accidentales durante operaciones de campo.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black54,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
    const primaryPurple = Color(0xFF5C4EE5);
    const primaryGreen = Color(0xFF2ECC71);

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios,
            color: Colors.black87,
            size: 20,
          ),
          onPressed: _handleBack,
        ),
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Grabar Nota De Voz',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.black87,
                fontWeight: FontWeight.bold,
                fontSize: 18,
              ),
            ),
            Text(
              'Bitácora Lightyear',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.auto_awesome, color: primaryPurple),
            tooltip: 'Probar análisis de transcripciones',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => const TranscriptionTesterScreen(),
                ),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: InkWell(
              borderRadius: BorderRadius.circular(50),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const UserProfileScreen()),
                );
              },
              child: const CircleAvatar(
                backgroundColor: primaryPurple,
                radius: 18,
                child: Icon(Icons.person, color: Colors.white, size: 20),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final padding = constraints.maxWidth < 400 ? 12.0 : 24.0;
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: padding, vertical: 12),
                  child: SizedBox.expand(
                    child: _state == RecorderState.idle
                        ? _buildIdleView(primaryPurple)
                        : _state == RecorderState.recording
                            ? _buildRecordingView(primaryPurple)
                            : _recordedFilePath != null
                                ? _buildSuccessView(primaryPurple, primaryGreen)
                                : const SizedBox.shrink(),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // --- VISTAS POR ESTADO ---

  Widget _buildIdleView(Color primaryColor) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
          // Tarjeta de instrucciones
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: Text(
                      'Nueva nota de voz',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    ),
                    SizedBox(width: 8),
                    Icon(Icons.auto_awesome, color: Color(0xFF5C4EE5)),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Habla con claridad describiendo tus tareas, eventos o compromisos. El sistema detectará fechas y prioridades automáticamente.',
                  style: TextStyle(color: Colors.black54, height: 1.5),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEEECFC),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        size: 16,
                        color: Color(0xFF5C4EE5),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Duración máxima: 3:00 min',
                        style: TextStyle(
                          color: Color(0xFF5C4EE5),
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          // Botón central con aros concéntricos
          GestureDetector(
            onTap: _startRecording,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Container(
              width: 220,
              height: 220,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: primaryColor.withOpacity(0.05),
              ),
              child: Center(
                child: Container(
                  width: 170,
                  height: 170,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: primaryColor.withOpacity(0.15),
                  ),
                  child: Center(
                    child: Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: primaryColor,
                        boxShadow: [
                          BoxShadow(
                            color: primaryColor.withOpacity(0.4),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: const Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.mic, color: Colors.white, size: 40),
                          SizedBox(height: 4),
                          Text(
                            'TOCA PARA INICIAR',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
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
          ),
          const SizedBox(height: 24),
          const Text(
            'Micrófono listo • Reducción de ruido activa',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecordingView(Color primaryColor) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.red.withOpacity(0.1),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 10, color: Colors.red),
                SizedBox(width: 8),
                Text(
                  'GRABANDO...',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            _formatTime(_secondsElapsed),
            style: const TextStyle(
              fontSize: 72,
              fontWeight: FontWeight.w900,
              color: Colors.black87,
            ),
          ),
          const Text(
            '/ 03:00',
            style: TextStyle(
              fontSize: 18,
              color: Colors.grey,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 32),

          // Placeholder visual de las ondas de audio
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(15, (index) {
              return Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: 6,
                height: (index % 2 == 0) ? 20.0 : 40.0,
                decoration: BoxDecoration(
                  color: primaryColor.withOpacity(0.5),
                  borderRadius: BorderRadius.circular(10),
                ),
              );
            }),
          ),

          ),
          const SizedBox(height: 24),
          const Text(
            '<- Desliza para Cancelar  |  Desliza para Guardar ->',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey, fontSize: 12),
          ),
          const SizedBox(height: 16),
          SlideControls(
            onCancel: _requestCancel,
            onStopAndSave: () => _stopRecordingAndSave(autoStopped: false),
          ),
          const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }

Widget _buildSuccessView(Color primaryPurple, Color primaryGreen) {
  return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text(
                        'Grabación finalizada',
                        style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                      ),
                      ),
                      const SizedBox(width: 8),
                      Icon(Icons.check_circle, color: primaryGreen, size: 28),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'El audio se almacenará en Supabase cuando guardes las actividades.',
                    style: TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 24),

                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: primaryPurple.withOpacity(0.1),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(Icons.mic, color: primaryPurple),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _recordedFilePath!.startsWith('blob:')
                                    ? 'Grabación de audio'
                                    : _recordedFilePath!
                                        .split(RegExp(r'[/\\]'))
                                        .last,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Listo para guardar con tus actividades',
                                style: TextStyle(
                                  color: Colors.grey,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 20),

                  // Reproductor del audio recién grabado
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEECFC),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton(
                              onPressed: _togglePlayback,
                              icon: Icon(
                                _isPlaying
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_fill,
                                size: 48,
                                color: primaryPurple,
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'Escuchar grabación',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        Slider(
                          value: _audioPosition.inSeconds.toDouble().clamp(
                            0.0,
                            _audioDuration.inSeconds.toDouble().clamp(
                              0.0,
                              double.infinity,
                            ),
                          ),
                          max: _audioDuration.inSeconds > 0
                              ? _audioDuration.inSeconds.toDouble()
                              : 1.0,
                          activeColor: primaryPurple,
                          onChanged: _audioDuration.inSeconds > 0
                              ? (value) => _seekAudio(value)
                              : null,
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatDuration(_audioPosition),
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                            Text(
                              _formatDuration(_audioDuration),
                              style: const TextStyle(
                                color: Colors.black54,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 16),
                  const SizedBox(height: 24),

                  ElevatedButton(
                    onPressed: () {
                      final path = _recordedFilePath;
                      if (path == null) return;
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => Scaffold(
                            appBar: AppBar(title: const Text('Transcripción')),
                            body: Padding(
                              padding: const EdgeInsets.all(16),
                              child: TranscriptionPanel(
                                audioPath: path,
                                apiService: TranscriptionApiService(),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryPurple,
                      minimumSize: const Size(double.infinity, 56),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text(
                      'Continuar con transcripción',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: _resetState,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(double.infinity, 56),
                      backgroundColor: Colors.red.withOpacity(0.1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text(
                      'Descartar y volver a grabar',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.red,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                ],
              ),
          ),
        );
      },
  );
}
}