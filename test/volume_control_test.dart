import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/ui/volume_control.dart';

void main() {
  test('volume levels clamp and snap to five percent', () {
    expect(
      [volumeStep(-2), volumeStep(12), volumeStep(13), volumeStep(103)],
      [0, 10, 15, 100],
    );
  });
  testWidgets('100% fits on one line with wide scaled desktop fonts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: VolumeControl(value: 100, onChanged: (_) {}),
          ),
        ),
      ),
    );
    final label = find.text('100%');
    expect(tester.widget<Text>(label).maxLines, 1);
    expect(tester.widget<Text>(label).softWrap, isFalse);
    final rect = tester.getRect(find.byType(VolumeControl));
    expect(tester.getTopRight(label).dx, lessThanOrEqualTo(rect.right + 0.01));
    expect(
      tester.getTopLeft(label).dx,
      greaterThanOrEqualTo(rect.right - 48.01),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('slider and mute expose the current percentage', (tester) async {
    var value = 70.0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => VolumeControl(
              value: value,
              onChanged: (next) => setState(() => value = next),
            ),
          ),
        ),
      ),
    );
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.divisions, 20);
    slider.onChanged!(53);
    await tester.pump();
    expect(value, 55);
    expect(find.text('55%'), findsOneWidget);
    await tester.tap(find.byType(IconButton));
    await tester.pump();
    expect(value, 0);
    expect(find.text('0%'), findsOneWidget);
  });
}
