import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'audio idle releases video without stopping audio and restores the current frame',
    (tester) async {
      MediaKit.ensureInitialized();
      final playback = PlaybackController(
        audioWarmDuration: const Duration(seconds: 1),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await playback.shutdown();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlayerView(playback: playback)),
        ),
      );
      final native = playback.player.platform as NativePlayer;
      await native.setProperty('ao', 'null');
      await playback.play([
        MediaEntry(
          path: File('test/fixtures/tray-audio.mp4').absolute.path,
          title: 'idle',
          source: MediaSource.local,
        ),
      ]);
      Future<void> wait(Duration duration) async {
        await tester.runAsync(() => Future<void>.delayed(duration));
        await tester.pump();
      }

      await wait(const Duration(milliseconds: 500));
      await playback.setAudioOnly(true);
      expect(playback.videoDisabled, false);
      final before = playback.player.state.position;
      await wait(const Duration(seconds: 2));
      expect(await native.getProperty('vid'), 'no');
      expect(playback.playing, true);
      expect(
        playback.player.state.position,
        greaterThan(before + const Duration(seconds: 1)),
      );
      final resume = playback.player.state.position;
      await playback.setAudioOnly(false);
      for (var i = 0; !playback.videoReady && i < 100; i++) {
        await wait(const Duration(milliseconds: 30));
      }
      expect(playback.videoReady, true);
      expect(playback.player.state.position, greaterThanOrEqualTo(resume));
      await playback.setAudioOnly(true);
      await wait(const Duration(milliseconds: 200));
      await playback.setAudioOnly(false);
      await wait(const Duration(seconds: 2));
      expect(
        playback.videoDisabled,
        false,
        reason: 'A cancelled idle timer must not turn off visible video',
      );
    },
  );
}
