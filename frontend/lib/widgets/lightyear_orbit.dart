import 'package:flutter/material.dart';

const lightyearViolet = Color(0xFF4D37CF);

/// Motivo decorativo compartido entre la grabadora y las demás vistas.
class LightyearOrbit extends StatelessWidget {
  const LightyearOrbit({super.key, required this.child, this.size = 68});

  final Widget child;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _OrbitPainter(dark ? colors.primary : lightyearViolet),
        child: Center(child: child),
      ),
    );
  }
}

class LightyearEmblem extends StatelessWidget {
  const LightyearEmblem({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: LightyearOrbit(
        child: Icon(icon, size: 28, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}

class LightyearProfileButton extends StatelessWidget {
  const LightyearProfileButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: IconButton(
        tooltip: 'Mi perfil',
        onPressed: onPressed,
        icon: const CircleAvatar(
          radius: 17,
          backgroundColor: lightyearViolet,
          foregroundColor: Colors.white,
          child: Icon(Icons.person_outline_rounded, size: 20),
        ),
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  const _OrbitPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    final paint = Paint();
    canvas.drawCircle(center, radius * .96, paint..color = color.withOpacity(.07));
    canvas.drawCircle(center, radius * .77, paint..color = color.withOpacity(.10));
    canvas.drawCircle(center, radius * .61, paint..color = color.withOpacity(.15));

    paint.color = color.withOpacity(.55);
    for (final point in const [Offset(.80, .20), Offset(.17, .72), Offset(.87, .64)]) {
      canvas.drawCircle(
        Offset(size.width * point.dx, size.height * point.dy),
        radius * .024,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => oldDelegate.color != color;
}
