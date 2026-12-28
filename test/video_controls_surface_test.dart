import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/ui/video_controls_surface.dart';

void main() {
  testWidgets('selector stays visible during a press and hides after leaving', (
    tester,
  ) async {
    var selections = 0;
    var fullscreen = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              height: 300,
              child: VideoControlsSurface(
                shortcuts: const {},
                onFullscreen: () => fullscreen++,
                child: TextButton(
                  onPressed: () => selections++,
                  child: const Text('填充'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final surface = find.byType(VideoControlsSurface);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(surface));
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byType(TextButton));
    final frame = tester.getRect(surface);
    expect(frame.right - rect.right, 15);
    expect(frame.bottom - rect.bottom, 15);
    await mouse.moveTo(rect.center);
    await mouse.down(rect.center);
    await tester.pump(const Duration(seconds: 5));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      1,
    );
    expect(selections, 0);
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selections, 1);
    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(find.text('填充').hitTestable(), findsNothing);
    expect(fullscreen, 0);
    await mouse.moveTo(tester.getCenter(surface));
    await tester.pump();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      1,
    );
    await tester.pump(const Duration(seconds: 4));
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      0,
    );
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
