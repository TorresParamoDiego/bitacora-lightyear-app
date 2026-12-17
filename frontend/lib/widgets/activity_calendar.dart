import 'package:flutter/material.dart';

import '../models/activity_item.dart';
import '../models/activity_schedule.dart';

const _months = [
  'Enero',
  'Febrero',
  'Marzo',
  'Abril',
  'Mayo',
  'Junio',
  'Julio',
  'Agosto',
  'Septiembre',
  'Octubre',
  'Noviembre',
  'Diciembre',
];
const _week = [
  'Lunes',
  'Martes',
  'Miércoles',
  'Jueves',
  'Viernes',
  'Sábado',
  'Domingo',
];
const _types = {
  'task': 'Tareas',
  'event': 'Eventos',
  'reminder': 'Recordatorios',
};
const _states = {
  'all': 'Todos los estados',
  'pending': 'Pendientes',
  'overdue': 'Vencidas',
  'completed': 'Completadas',
  'cancelled': 'Canceladas',
};

class ActivityCalendar extends StatelessWidget {
  final List<ActivityItem> items;
  final MonthAgenda? agenda;
  final DateTime selected;
  final DateTime now;
  final ValueChanged<DateTime> onSelect;
  final Set<String> types;
  final ValueChanged<Set<String>> onTypes;
  final String status;
  final ValueChanged<String> onStatus;
  final Widget Function(ActivityItem) card;
  final Future<void> Function() refresh;
  final bool loading;

  const ActivityCalendar({
    super.key,
    required this.items,
    this.agenda,
    required this.selected,
    required this.now,
    required this.onSelect,
    required this.types,
    required this.onTypes,
    required this.status,
    required this.onStatus,
    required this.card,
    required this.refresh,
    required this.loading,
  });

  void _move(int delta) => onSelect(shiftMonth(selected, delta));

  @override
  Widget build(BuildContext context) {
    final groups = (agenda ?? MonthAgenda()).forDay(
      items,
      selected,
      types,
      status,
      now,
    );
    final entries = groups[selected.day] ?? const <ActivityItem>[];
    final month = _month(context, groups);
    final daySlivers = [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
          child: Text(
            '${_week[selected.weekday - 1]} ${selected.day} de ${_months[selected.month - 1].toLowerCase()}',
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
        ),
      ),
      if (entries.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (types.length != _types.length || status != 'all') ...[
                  const Text('Sin coincidencias para este día.'),
                  TextButton(
                    onPressed: () {
                      onTypes(_types.keys.toSet());
                      onStatus('all');
                    },
                    child: const Text('Limpiar filtros'),
                  ),
                ] else
                  const Text(
                    'Día libre. Usa «Nuevo» para agregar una actividad.',
                  ),
              ],
            ),
          ),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
          sliver: SliverList.builder(
            itemCount: entries.length,
            itemBuilder: (_, i) =>
                IgnorePointer(ignoring: loading, child: card(entries[i])),
          ),
        ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1180),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 840;
            final list = RefreshIndicator(
              onRefresh: refresh,
              child: CustomScrollView(
                key: wide
                    ? ValueKey(selected)
                    : const ValueKey('calendar-month'),
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (loading)
                    const SliverToBoxAdapter(child: LinearProgressIndicator()),
                  if (!wide)
                    SliverToBoxAdapter(child: RepaintBoundary(child: month)),
                  ...daySlivers,
                ],
              ),
            );
            if (!wide) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: SingleChildScrollView(primary: false, child: month),
                ),
                Expanded(child: list),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _month(BuildContext context, Map<int, List<ActivityItem>> groups) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final accents = {
      'task': dark ? const Color(0xffb8a9ff) : const Color(0xff6047de),
      'event': dark ? const Color(0xff75caff) : const Color(0xff0077b8),
      'reminder': dark ? const Color(0xffffba68) : const Color(0xffc55908),
    };
    final offset = DateTime.utc(selected.year, selected.month).weekday - 1;
    final count = DateTime.utc(selected.year, selected.month + 1, 0).day;
    final rows = ((offset + count) / 7).ceil();
    final today = dayKey(now);
    Widget cell(int n) {
      if (n < 1 || n > count) return const Expanded(child: SizedBox.shrink());
      final day = DateTime.utc(selected.year, selected.month, n);
      final active = day == selected;
      final entries = groups[n] ?? const <ActivityItem>[];
      final dots = entries.map((item) => item.type).toSet();
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          onTap: () => onSelect(day),
          label:
              '$n de ${_months[day.month - 1]} de ${day.year}, ${entries.length} actividades',
          child: ExcludeSemantics(
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () => onSelect(day),
              child: Container(
                constraints: const BoxConstraints(minHeight: 44),
                margin: const EdgeInsets.all(1),
                padding: const EdgeInsets.symmetric(vertical: 5),
                decoration: BoxDecoration(
                  color: active ? colors.primaryContainer : null,
                  borderRadius: BorderRadius.circular(14),
                  border: day == today
                      ? Border.all(color: colors.primary, width: 1.5)
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 24,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$n',
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: active || day == today
                                ? FontWeight.bold
                                : FontWeight.w500,
                            color: active
                                ? colors.onPrimaryContainer
                                : colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 5,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final type in _types.keys)
                              if (dots.contains(type))
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 1.5,
                                  ),
                                  child: SizedBox.square(
                                    dimension: 5,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: accents[type],
                                      ),
                                    ),
                                  ),
                                ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      margin: const EdgeInsets.fromLTRB(10, 10, 10, 0),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 12),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Mes anterior',
                  onPressed: () => _move(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Text(
                    '${_months[selected.month - 1]} ${selected.year}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Mes siguiente',
                  onPressed: () => _move(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: () => onSelect(today),
                  icon: const Icon(Icons.today_rounded, size: 17),
                  label: const Text('Hoy'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Filtrar por estado',
                  initialValue: status,
                  onSelected: onStatus,
                  itemBuilder: (_) => [
                    for (final entry in _states.entries)
                      CheckedPopupMenuItem(
                        value: entry.key,
                        checked: status == entry.key,
                        child: Text(entry.value),
                      ),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _states[status]!,
                          style: TextStyle(
                            color: colors.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Icon(Icons.expand_more_rounded, size: 20),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 5,
              runSpacing: 3,
              alignment: WrapAlignment.center,
              children: [
                for (final entry in _types.entries)
                  FilterChip(
                    selected: types.contains(entry.key),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 3),
                    label: Text(
                      entry.value,
                      style: const TextStyle(fontSize: 12),
                    ),
                    avatar: Icon(
                      types.contains(entry.key)
                          ? Icons.circle
                          : Icons.circle_outlined,
                      color: accents[entry.key],
                      size: 12,
                    ),
                    selectedColor: accents[entry.key]!.withValues(alpha: .14),
                    onSelected: (checked) {
                      final next = {...types};
                      if (checked) {
                        next.add(entry.key);
                      } else {
                        next.remove(entry.key);
                      }
                      onTypes(next);
                    },
                  ),
              ],
            ),
            const Divider(height: 20),
            Row(
              children: [
                for (final name in _week)
                  Expanded(
                    child: Text(
                      name.substring(0, 2),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (int week = 0; week < rows; week++)
              Row(
                children: [
                  for (int col = 0; col < 7; col++)
                    cell(week * 7 + col - offset + 1),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
