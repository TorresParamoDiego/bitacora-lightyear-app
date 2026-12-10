import 'package:flutter/material.dart';

import 'lightyear_orbit.dart';

/// Marco de acceso compartido por el inicio de sesión y el registro.
class LightyearAuthLayout extends StatelessWidget {
  const LightyearAuthLayout({
    super.key,
    required this.title,
    required this.child,
    this.busy = false,
    this.onBack,
  });

  final String title;
  final Widget child;
  final bool busy;
  final VoidCallback? onBack;

  Widget _branding(
    BuildContext context, {
    required bool wide,
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final size = wide ? 208.0 : compact ? 68.0 : 104.0;
    final colors = theme.colorScheme;
    final content = Column(
      children: [
        ExcludeSemantics(
          child: LightyearOrbit(
            size: size,
            child: CircleAvatar(
              radius: size * .26,
              backgroundColor: lightyearViolet,
              foregroundColor: Colors.white,
              child: Icon(Icons.rocket_launch_rounded, size: size * .23),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Bitácora Lightyear',
          textAlign: TextAlign.center,
          style: wide ? theme.textTheme.headlineMedium : theme.textTheme.titleLarge,
        ),
        if (wide) ...[
          const SizedBox(height: 12),
          Text(
            'Graba una nota de voz y conviértela en tareas, eventos o recordatorios.',
            style: theme.textTheme.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
    return wide
        ? Card(
            margin: EdgeInsets.zero,
            elevation: 0,
            color: colors.surfaceContainerLow,
            child: Padding(padding: const EdgeInsets.all(28), child: content),
          )
        : content;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: onBack == null
            ? null
            : AppBar(
                automaticallyImplyLeading: false,
                leading: IconButton(
                  tooltip: 'Volver',
                  icon: const BackButtonIcon(),
                  onPressed: busy ? null : onBack,
                ),
              ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              final wide = constraints.maxWidth >= 810 * scale;
              final branding = _branding(
                context,
                wide: wide,
                compact: constraints.maxHeight < 560 * scale,
              );
              final form = Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: EdgeInsets.all(wide ? 26 : 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(title, style: theme.textTheme.headlineSmall),
                      ),
                      const SizedBox(height: 18),
                      child,
                    ],
                  ),
                ),
              );

              return Center(
                child: SingleChildScrollView(
                  keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: wide ? 960 : 480),
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: branding),
                              const SizedBox(width: 24),
                              Expanded(flex: 2, child: form),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              branding,
                              const SizedBox(height: 16),
                              form,
                            ],
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class LightyearAuthError extends StatelessWidget {
  const LightyearAuthError(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.errorContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(message, style: TextStyle(color: colors.onErrorContainer)),
        ),
      ),
    );
  }
}
