import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:velora_desktop/theme/velora.dart';
import 'package:velora_desktop/utils/format.dart';
import 'package:velora_desktop/widgets/velora_widgets.dart';

void main() {
  test('format helpers handle real values', () {
    expect(formatTime(0), '00:00');
    expect(formatTime(65.4), '01:05');
    expect(formatTime(3725), '01:02:05');
    expect(humanBytes(512), '512 B');
    expect(humanBytes(63 * 1024 * 1024), '63.0 MB');
    expect(toDouble('1.5'), 1.5);
    expect(toDouble(null, 2.0), 2.0);
    expect(asMap({'a': 1})['a'], 1);
    expect(asMap('nope'), isEmpty);
    expect(asMapList([{'x': 1}, 'bad']).length, 2);
    expect(formatDate('2026-01-02T03:04:05Z').length, 16);
    expect(formatDate(null), '--');
  });

  testWidgets('VeloraBadge and VeloraButton render labels', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildVeloraTheme(),
        home: Scaffold(
          body: Column(
            children: [
              VeloraBadge.accent('Ready'),
              VeloraButton(label: 'Generate', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
    expect(find.text('Ready'), findsOneWidget);
    expect(find.text('Generate'), findsOneWidget);
  });
}
