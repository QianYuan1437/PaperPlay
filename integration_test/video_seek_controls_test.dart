import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/ui/volume_control.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';
import 'package:paperplay/ui/playback_timeline.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('only the bottom bar controls playback in all display modes', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final playback = PlaybackController();
    final temp = await Directory.systemTemp.createTemp('paperplay-seek-');
    final store = LibraryStore(File('${temp.path}/library.json'));
    final app = AppState(store, playback);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await playback.shutdown();
      await store.flush();
      app.dispose();
      await temp.delete(recursive: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(child: PlayerView(playback: playback, fill: true)),
              PlaybackBar(app: app, openPlayer: () {}),
            ],
          ),
        ),
      ),
    );
    await (playback.player.platform as NativePlayer).setProperty('ao', 'null');
    await playback.play([
      MediaEntry(
        path: File('docs/media/tide.mp4').absolute.path,
        title: 'Drag regression',
        source: MediaSource.local,
      ),
    ]);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await playback.toggle();
    await tester.pumpAndSettle();
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(Video)));
    await tester.pumpAndSettle();
    void checkControls() {
      final view = find.byType(PlayerView);
      final bar = find.byType(PlaybackBar);
      for (final finder in [
        find.byType(PlaybackTimeline),
        find.byType(VolumeControl),
        find.byTooltip('上一首'),
        find.byTooltip('下一首'),
        find.byTooltip('播放'),
      ]) {
        expect(find.descendant(of: view, matching: finder), findsNothing);
        expect(find.descendant(of: bar, matching: finder), findsOneWidget);
      }
      expect(
        find.descendant(of: view, matching: find.byType(Slider)),
        findsNothing,
      );
      expect(
        find.descendant(of: view, matching: find.byType(TextButton)),
        findsNWidgets(3),
      );
      final frame = tester.getRect(view);
      final selector = tester.getRect(find.text('全屏'));
      expect(frame.right - selector.right, inInclusiveRange(10, 40));
      expect(frame.bottom - selector.bottom, inInclusiveRange(10, 40));
    }

    checkControls();
    final videoState = tester.state<VideoState>(find.byType(Video));
    expect(tester.widget<Video>(find.byType(Video)).fit, BoxFit.cover);
    await tester.tap(find.text('适配'));
    await tester.pumpAndSettle();
    expect(tester.widget<Video>(find.byType(Video)).fit, BoxFit.contain);
    checkControls();
    await tester.tap(find.text('全屏'));
    await tester.pumpAndSettle();
    checkControls();
    expect(videoState.isFullscreen(), isFalse);
    expect(tester.widget<Video>(find.byType(Video)).fit, BoxFit.fill);
    await mouse.moveTo(tester.getCenter(find.byType(Video)));
    await tester.pumpAndSettle();
    final slider = find.descendant(
      of: find.byType(PlaybackTimeline),
      matching: find.byType(Slider),
    );
    final rect = tester.getRect(slider);
    final before = playback.player.state.position;
    await mouse.moveTo(Offset(rect.left + rect.width * 0.2, rect.center.dy));
    await mouse.down(Offset(rect.left + rect.width * 0.2, rect.center.dy));
    // Finish around 58%. The next drag plays for >3.4 s, so leave enough
    // headroom on the 12 s fixture for frame scheduling and pointer events.
    // Crossing EOF would replace the track and invalidate the seek gesture.
    for (var move = 0; move < 12; move++) {
      await mouse.moveTo(
        Offset(rect.left + rect.width * (0.25 + move * 0.03), rect.center.dy),
      );
      await tester.pump();
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    expect(
      (playback.player.state.position - before).abs(),
      lessThan(const Duration(milliseconds: 150)),
      reason: 'Pointer movement must not queue expensive precise decoder seeks',
    );
    // A bottom-bar drag must still seek once after the in-frame selector hides.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3400)),
    );
    await tester.pumpAndSettle();
    expect(
      slider,
      findsOneWidget,
      reason: 'The seek control must stay mounted while dragging',
    );
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      0,
    );
    await mouse.up();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    expect(
      playback.player.state.position,
      greaterThan(const Duration(seconds: 5)),
    );
    expect(
      playback.playing,
      isFalse,
      reason: 'Seeking a paused video must keep it paused',
    );
    final completed = <bool>[];
    final completion = playback.player.stream.completed
        .where((done) => done)
        .listen(completed.add);
    addTearDown(completion.cancel);
    // Seek backwards while playing, including a vertical deviation of the
    // mouse; a parent volume pan gesture must not steal the timeline drag.
    await playback.toggle();
    await mouse.moveTo(Offset(rect.left + rect.width * 0.7, rect.center.dy));
    await mouse.down(Offset(rect.left + rect.width * 0.7, rect.center.dy));
    await mouse.moveTo(
      Offset(rect.left + rect.width * 0.2, rect.center.dy - 12),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3400)),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      0,
    );
    await mouse.up();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    expect(
      playback.player.state.position,
      lessThan(const Duration(seconds: 5)),
    );
    expect(
      completed,
      isEmpty,
      reason: 'The drag must not trigger an EOF restart',
    );
    expect(playback.playing, isTrue);
    await playback.toggle();
    final fullscreenSlider = find.descendant(
      of: find.byType(PlaybackTimeline),
      matching: find.byType(Slider),
    );
    expect(fullscreenSlider, findsOneWidget);
    final fullscreenRect = tester.getRect(fullscreenSlider);
    await mouse.moveTo(fullscreenRect.center);
    await mouse.down(fullscreenRect.center);
    await mouse.moveTo(
      Offset(
        fullscreenRect.left + fullscreenRect.width * 0.75,
        fullscreenRect.center.dy,
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 3400)),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AnimatedOpacity>(
            find.byKey(const ValueKey('video-controls-opacity')),
          )
          .opacity,
      0,
    );
    await mouse.up();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 700)),
    );
    expect(
      playback.player.state.position,
      greaterThan(const Duration(seconds: 7)),
    );
    await mouse.moveTo(tester.getCenter(find.byType(Video)));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<Video>(find.byType(Video)).fit, BoxFit.contain);
    checkControls();
    await tester.pumpAndSettle();
    await mouse.removePointer();
  });
}
