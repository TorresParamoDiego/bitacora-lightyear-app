import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/models/activity_item.dart';
import '../lib/models/activity_schedule.dart';
import '../lib/widgets/activity_calendar.dart';

ActivityItem sample({
  String? date = '2028-02-29',
  String? time = '08:00:00',
  String? status = 'pending',
  String type = 'task',
}) => ActivityItem(
  id: type,
  type: type,
  title: type,
  itemDate: date,
  itemTime: time,
  status: status,
);

void main() {
  test('Pendientes, vencidas, sin fecha y cerradas son excluyentes', () {
    final now = DateTime(2028, 2, 29, 8);
    expect(sample(time: '08:01').scheduleStatus(now), 'pending');
    expect(sample().scheduleStatus(now), 'overdue');
    expect(sample(time: null).scheduleStatus(now), 'pending');
    expect(sample(time: null).scheduleStatus(DateTime(2028, 3, 1)), 'overdue');
    expect(sample(date: null).scheduleStatus(now), 'undated');
    for (final status in ['cancelled', 'completed']) {
      expect(sample(status: status).scheduleStatus(now), '$status');
    }
  });
  for (final width in [320, 768, 1250]) {
    testWidgets('Mes, filtros y agenda a $width px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 800);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var day = DateTime.utc(2028, 1, 31);
      var types = {'event', 'task', 'reminder'};
      var state = 'all';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => ActivityCalendar(
                items: [
                  sample(),
                  sample(type: 'event', time: '18:00'),
                  sample(type: 'reminder', time: '12:00'),
                ],
                selected: day,
                now: DateTime(2028, 2, 29, 11),
                onSelect: (value) => update(() => day = value),
                types: types,
                onTypes: (value) => update(() => types = value),
                status: state,
                onStatus: (value) => update(() => state = value),
                card: (item) => Text(item.title),
                refresh: () async {},
                loading: false,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Mes siguiente'));
      await tester.pumpAndSettle();
      expect(day, DateTime.utc(2028, 2, 29));
      expect(find.text('task'), findsOneWidget);
      await tester.tap(find.text('Eventos'));
      await tester.pumpAndSettle();
      expect(find.text('event'), findsNothing);
      await tester.tap(find.text('Todos los estados'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Pendientes'));
      await tester.pumpAndSettle();
      expect(find.text('task'), findsNothing);
      expect(find.text('reminder'), findsOneWidget);
      await tester.tap(find.text('12'));
      await tester.pumpAndSettle();
      expect(day.day, 12);
      await tester.tap(find.text('Hoy'));
      await tester.pumpAndSettle();
      expect(day.day, 29);
      expect(tester.takeException(), isNull);
    });
  }
}
