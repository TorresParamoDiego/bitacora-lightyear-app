import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/monthly_usage.dart';
import '../services/usage_api_service.dart';
import '../widgets/lightyear_orbit.dart';

class UsageScreen extends StatefulWidget {
  const UsageScreen({super.key});
  @override
  State<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends State<UsageScreen> {
  final api = UsageApiService();
  final auth = Supabase.instance.client.auth;
  late final String? owner;
  late final StreamSubscription<AuthState> subscription;
  DateTime? current, selected;
  MonthlyUsage? data;
  String? error;
  bool loading = false;
  int generation = 0;
  static const sessionMessage =
      'Tu sesión cambió. Vuelve a entrar desde tu perfil.';

  @override
  void initState() {
    super.initState();
    owner = auth.currentUser?.id;
    subscription = auth.onAuthStateChange.listen((event) {
      if (mounted && auth.currentUser?.id != owner) {
        generation++;
        setState(() {
          data = null;
          loading = false;
          error = sessionMessage;
        });
      }
    }, onError: (Object _) {});
    load(null);
  }

  @override
  void dispose() {
    subscription.cancel();
    api.close();
    super.dispose();
  }

  // La primera respuesta define el mes de CDMX aunque el dispositivo esté de viaje.
  Future<void> load(DateTime? target) async {
    final id = ++generation;
    final live = target == null || target == current;
    setState(() {
      selected = live ? current : target;
      if (data?.month != selected) data = null;
      loading = true;
      error = null;
    });
    try {
      final result = await api.fetch(live ? null : target, owner);
      if (!mounted || generation != id) return;
      setState(() {
        if (live) current = result.month;
        selected = result.month;
        data = result;
        loading = false;
      });
    } catch (e) {
      if (!mounted || generation != id) return;
      setState(() {
        loading = false;
        if (e is UsageSessionError) {
          data = null;
          error = sessionMessage;
        } else {
          error = data == null
              ? 'No pudimos consultar el consumo. Revisa tu conexión e inténtalo de nuevo.'
              : 'No pudimos actualizar el resumen. Sigues viendo la última consulta.';
        }
      });
    }
  }

  Future<void> choose() async {
    final max = current!;
    int year = selected!.year;
    final picked = await showDialog<DateTime>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          scrollable: true,
          title: const Text('Elige un mes'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Año anterior',
                    onPressed: year > 1 ? () => update(() => year--) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '$year',
                      textAlign: TextAlign.center,
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Año siguiente',
                    onPressed: year < max.year
                        ? () => update(() => year++)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (int m = 1; m <= 12; m++)
                    ChoiceChip(
                      showCheckmark: false,
                      label: Text(usageMonths[m - 1]),
                      selected: selected == DateTime.utc(year, m),
                      onSelected: DateTime.utc(year, m).isAfter(max)
                          ? null
                          : (_) => Navigator.pop(ctx, DateTime.utc(year, m)),
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
    if (mounted && picked != null && picked != selected) await load(picked);
  }

  @override
  Widget build(BuildContext context) {
    final d = selected;
    final info = data;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mi consumo'),
        actions: [
          IconButton(
            tooltip: 'Actualizar',
            onPressed: loading ? null : () => load(selected),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            if (!loading) await load(selected);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 860),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (d != null) ...[
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Mes anterior',
                              onPressed: loading || d == DateTime.utc(1)
                                  ? null
                                  : () =>
                                        load(DateTime.utc(d.year, d.month - 1)),
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Expanded(
                              child: TextButton(
                                onPressed: loading ? null : choose,
                                child: Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.center,
                                  spacing: 6,
                                  children: [
                                    Text(
                                      monthTitle(d),
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.titleLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                    const Icon(Icons.expand_more_rounded),
                                  ],
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Mes siguiente',
                              onPressed: loading || d == current
                                  ? null
                                  : () =>
                                        load(DateTime.utc(d.year, d.month + 1)),
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                        if (d != current)
                          Center(
                            child: TextButton(
                              onPressed: loading ? null : () => load(null),
                              child: const Text('Volver al mes actual'),
                            ),
                          ),
                      ],
                      if (loading)
                        const LinearProgressIndicator(
                          semanticsLabel: 'Consultando consumo',
                        ),
                      if (error != null)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(18),
                            child: Column(
                              children: [
                                const LightyearEmblem(
                                  icon: Icons.cloud_off_rounded,
                                ),
                                Text(error!, textAlign: TextAlign.center),
                                TextButton(
                                  onPressed: () => load(selected),
                                  child: const Text('Reintentar'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (info != null) ...[
                        const SizedBox(height: 12),
                        UsageReport(info, info.month == current),
                        const SizedBox(height: 18),
                        Text(
                          'Los meses siguen la hora de Ciudad de México. El audio y los análisis se cuentan desde que se activó la medición. Los meses anteriores pueden tener datos parciales.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UsageReport extends StatelessWidget {
  const UsageReport(this.data, this.live, {super.key});
  final MonthlyUsage data;
  final bool live;

  Widget metric(
    BuildContext context,
    IconData icon,
    String title,
    String value,
    String note,
  ) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: t.colorScheme.primary),
            const SizedBox(height: 10),
            Text(title, style: t.textTheme.titleMedium),
            Text(
              value,
              style: t.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: t.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note,
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget line(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 3,
      children: [
        Text(label),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final count = data['audios_procesados'];
    final size = data[live ? 'bytes_actuales' : 'bytes_vinculados_al_corte'];
    final missing = data[live ? 'rutas_sin_tamano' : 'sin_tamano_al_corte'] > 0;
    final voice = metric(
      context,
      Icons.graphic_eq_rounded,
      'Audio procesado',
      audioLabel(data.minutes),
      count == 1 ? '1 grabación' : '$count grabaciones',
    );
    final ai = metric(
      context,
      Icons.auto_awesome_rounded,
      'Análisis con IA',
      "${data['analisis_ia']}",
      'Incluye notas de voz y texto.',
    );
    final empty =
        data.minutes == 0 &&
        data['analisis_ia'] == 0 &&
        data['analisis_completados'] == 0 &&
        data['bytes_guardados_mes'] == 0 &&
        data['guardados_sin_tamano'] == 0 &&
        count == 0 &&
        data['solicitudes_fallidas'] == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              colors: [
                const Color(0xff241858),
                t.brightness == Brightness.dark
                    ? const Color(0xff423199)
                    : lightyearViolet,
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(22),
            child: LayoutBuilder(
              builder: (ctx, box) {
                final heading = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      live
                          ? 'Espacio ocupado hoy'
                          : 'Espacio al cierre del mes',
                      style: t.textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      spaceLabel(size),
                      style: t.textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (missing)
                      const Text(
                        'Faltan tamaños de algunos archivos.',
                        style: TextStyle(color: Colors.white),
                      ),
                  ],
                );
                const rocket = ExcludeSemantics(
                  child: LightyearOrbit(
                    size: 86,
                    child: CircleAvatar(
                      radius: 25,
                      backgroundColor: Colors.white,
                      child: Icon(
                        Icons.rocket_launch_rounded,
                        color: lightyearViolet,
                        size: 27,
                      ),
                    ),
                  ),
                );
                final art = Theme(
                  data: ThemeData.dark().copyWith(
                    colorScheme: const ColorScheme.dark(
                      primary: Color(0xffbfc1ff),
                    ),
                  ),
                  child: rocket,
                );
                return box.maxWidth < 264 ||
                        MediaQuery.textScalerOf(ctx).scale(16) > 22
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [art, heading],
                      )
                    : Row(
                        children: [
                          Expanded(child: heading),
                          art,
                        ],
                      );
              },
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (empty)
          const Padding(
            padding: EdgeInsets.only(bottom: 14),
            child: Text('No hay consumo registrado durante este mes.'),
          ),
        LayoutBuilder(
          builder: (ctx, box) =>
              box.maxWidth >= 510 &&
                  MediaQuery.textScalerOf(ctx).scale(16) <= 22
              ? IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: voice),
                      const SizedBox(width: 14),
                      Expanded(child: ai),
                    ],
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [voice, const SizedBox(height: 14), ai],
                ),
        ),
        const SizedBox(height: 14),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Grabaciones', style: t.textTheme.titleMedium),
                line(
                  'Guardado durante el mes',
                  spaceLabel(data['bytes_guardados_mes']),
                ),
                if (data['guardados_sin_tamano'] > 0)
                  const Text('El total guardado está incompleto.'),
                if (!live) ...[
                  line(
                    'Espacio ocupado hoy',
                    spaceLabel(data['bytes_actuales']),
                  ),
                  if (data['rutas_sin_tamano'] > 0)
                    const Text('Faltan tamaños en el total actual.'),
                ],
                const Divider(),
                const Text(
                  'Borrar una grabación libera espacio. El tiempo procesado y el total guardado durante el mes se conservan.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            title: const Text('Detalles del procesamiento'),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              line('Análisis completados', "${data['analisis_completados']}"),
              line(
                'Completados sin respuesta de IA',
                "${data['analisis_sin_respuesta_ia']}",
              ),
              line('Respuestas de IA', "${data['respuestas_ia']}"),
              line('Solicitudes fallidas', "${data['solicitudes_fallidas']}"),
              line('Tokens de entrada', "${data['tokens_entrada']}"),
              line('Tokens de salida', "${data['tokens_salida']}"),
              const Text(
                'Un mismo análisis puede recibir varias respuestas. Los tokens son las unidades de texto que la IA lee y genera.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}
