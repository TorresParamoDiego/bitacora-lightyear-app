import 'package:flutter/material.dart';
import 'package:vibration/vibration.dart';

/// Componente visual interactivo que permite confirmar o cancelar una grabación.
///
/// Utiliza un [GestureDetector] montado sobre un [Transform.translate] para calcular
/// matemáticamente el desplazamiento (Drag). Implementa una interpolación de color dinámico
/// (de morado a rojo o verde) y dispara retroalimentación háptica nativa (mediante
/// el paquete 'vibration') al cruzar el umbral del 75% del contenedor.
class SlideControls extends StatefulWidget {
  final VoidCallback onCancel;
  final VoidCallback onStopAndSave;

  const SlideControls({
    super.key,
    required this.onCancel,
    required this.onStopAndSave,
  });

  @override
  State<SlideControls> createState() => _SlideControlsState();
}

class _SlideControlsState extends State<SlideControls> {
  double _dragPosition = 0.0;
  final double _buttonWidth = 64.0;
  bool _hapticPlayed = false; // Bandera para no repetir la vibración

  void _onDragUpdate(DragUpdateDetails details, double maxDrag) {
    setState(() {
      _dragPosition += details.delta.dx;

      if (_dragPosition < -maxDrag) _dragPosition = -maxDrag;
      if (_dragPosition > maxDrag) _dragPosition = maxDrag;
    });

    final threshold = maxDrag * 0.75;

    // Disparar vibración justo cuando cruza el límite
    if (_dragPosition.abs() >= threshold) {
      if (!_hapticPlayed) {
        // Fuerza al hardware a vibrar durante 80 milisegundos
        Vibration.vibrate(duration: 80);
        _hapticPlayed = true;
      }
    } else {
      _hapticPlayed = false;
    }
  }

  void _onDragEnd(DragEndDetails details, double maxDrag) {
    final threshold = maxDrag * 0.75;

    if (_dragPosition < -threshold) {
      widget.onCancel();
    } else if (_dragPosition > threshold) {
      widget.onStopAndSave();
    }

    setState(() {
      _dragPosition = 0.0;
      _hapticPlayed = false; // Reiniciar para la siguiente grabación
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final primary = colors.primary;
    final cancel = colors.error;
    final confirm = colors.tertiary;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double maxWidth = constraints.maxWidth;
        if (maxWidth < 210) {
          return Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            children: [
              IconButton(
                tooltip: 'Cancelar',
                onPressed: widget.onCancel,
                icon: Icon(Icons.close, color: cancel),
              ),
              FilledButton.icon(
                onPressed: widget.onStopAndSave,
                icon: const Icon(Icons.check),
                label: const Text('Terminar'),
              ),
            ],
          );
        }
        final maxDrag = (maxWidth - _buttonWidth) / 2 - 6;
        final position = _dragPosition.clamp(-maxDrag, maxDrag).toDouble();
        final progress = (position.abs() / maxDrag).clamp(0.0, 1.0).toDouble();

        Color? buttonColor = primary;
        if (_dragPosition < 0) {
          buttonColor = Color.lerp(primary, cancel, progress);
        } else if (_dragPosition > 0) {
          buttonColor = Color.lerp(primary, confirm, progress);
        }

        return Container(
          height: 80,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(40),
            border: Border.all(color: colors.outlineVariant, width: 1),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // --- ÁREAS CLICKEABLES DE FONDO ---
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch, // Expande los botones a toda la altura (80px)
                children: [
                  IconButton(
                    tooltip: 'Cancelar',
                    onPressed: widget.onCancel,
                    icon: Icon(Icons.close, color: cancel, size: 28),
                  ),
                  IconButton(
                    tooltip: 'Terminar',
                    onPressed: widget.onStopAndSave,
                    icon: Icon(Icons.check, color: confirm, size: 28),
                  ),
                ],
              ),

              // --- BOTÓN DESLIZABLE CENTRAL ---
              Transform.translate(
                offset: Offset(position, 0),
                child: GestureDetector(
                  onHorizontalDragUpdate: (details) => _onDragUpdate(details, maxDrag),
                  onHorizontalDragEnd: (details) => _onDragEnd(details, maxDrag),
                  onHorizontalDragCancel: () => setState(() {
                    _dragPosition = 0;
                    _hapticPlayed = false;
                  }),
                  child: Container(
                    width: _buttonWidth,
                    height: _buttonWidth,
                    decoration: BoxDecoration(
                      color: buttonColor,
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: (buttonColor ?? Colors.black).withOpacity(0.4),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        )
                      ],
                    ),
                    child: const Icon(Icons.mic, color: Colors.white, size: 32),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
