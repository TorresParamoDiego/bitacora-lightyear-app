import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/screens/usage_screen.dart';
import '../lib/models/monthly_usage.dart';

void main() {
  for (final width in [320.0, 768.0, 1280.0]) {
    testWidgets('Consumo y cierre mensual a $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final sample = MonthlyUsage.parse(<String, dynamic>{
        for (final key in MonthlyUsage.fields) key: 0,
        'mes': '2026-12-01',
        'minutos_audio': 0.695,
        'audios_procesados': 2,
        'analisis_ia': 2,
        'bytes_actuales': (2.349 * 1048576).round(),
        'bytes_vinculados_al_corte': 1048576,
      });
      for (final live in [true, false]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: live ? ThemeData.light() : ThemeData.dark(),
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 850),
                  textScaler: TextScaler.linear(width == 320 ? 1.6 : 1),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: UsageReport(sample, live),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('42 s'), findsOneWidget);
        expect(find.text('2.349 MiB'), findsOneWidget);
        expect(find.text('1.000 MiB'), live ? findsNothing : findsOneWidget);
      }
    });
  }
}
