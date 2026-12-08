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
