import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('video switching never flashes restored-play or audio placeholders', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final playback = PlaybackController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await playback.shutdown();
    });
    final media = ['docs/media/tide.mp4', 'test/fixtures/sample.mp4']
        .map(
          (path) => MediaEntry(
            path: File(path).absolute.path,
            title: path,
            source: MediaSource.local,
          ),
        )
        .toList();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlayerView(playback: playback)),
      ),
    );
    await (playback.player.platform as NativePlayer).setProperty('ao', 'null');
    await playback.play(media);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pumpAndSettle();
    final surface = tester.state(find.byType(Video));
    var restoredFrames = 0, audioFrames = 0;
    final sequence = <String>[];
    for (var round = 0; round < 6; round++) {
      final operation = round.isEven ? playback.next() : playback.previous();
      for (var frame = 0; frame < 35; frame++) {
        await tester.pump();
        final restored = find
            .byKey(const ValueKey('load-restored-video'))
            .evaluate()
            .isNotEmpty;
        final audio =
            tester
                .widget<AnimatedOpacity>(
                  find.byKey(const ValueKey('audio-mode-cover')),
                )
                .opacity >
            0;
        if (restored) restoredFrames++;
        if (audio) audioFrames++;
        final state =
            '${playback.opening}/${playback.mediaLoaded}/$restored/$audio';
        if (sequence.isEmpty || sequence.last != state) sequence.add(state);
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
      }
      await operation;
      expect(identical(tester.state(find.byType(Video)), surface), isTrue);
    }
    // ignore: avoid_print
    print(
      'Switch surface states: $sequence; restored frames=$restoredFrames audio frames=$audioFrames',
    );
    expect(
      restoredFrames,
      0,
      reason:
          'Switching an already playing video must not flash the startup cover/button',
    );
    expect(
      audioFrames,
      0,
      reason: 'A decoder reset must not flash the audio-only gradient',
    );
    expect(tester.takeException(), isNull);
  });
}
