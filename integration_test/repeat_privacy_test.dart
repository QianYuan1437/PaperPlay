import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/models/queue_order.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'native repeat stays playing; device change pauses; missing selection never substitutes',
    (tester) async {
      MediaKit.ensureInitialized();
      final playback = PlaybackController();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await playback.shutdown();
      });
      await (playback.player.platform as NativePlayer).setProperty(
        'ao',
        'null',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlayerView(playback: playback)),
        ),
      );
      final entry = MediaEntry(
        path: File('test/fixtures/tray-audio.mp4').absolute.path,
        title: 'Synthetic',
        source: MediaSource.local,
      );
      playback.setMode(PlayMode.repeatOne);
      await playback.play([entry]);
      Future<void> wait(int ms) async {
        await tester.runAsync(
          () => Future<void>.delayed(Duration(milliseconds: ms)),
        );
        await tester.pump();
      }

      await wait(600);
      var stopped = 0;
      final sub = playback.player.stream.playing.listen((playing) {
        if (!playing) stopped++;
      });
      for (var i = 0; i < 3; i++) {
        await playback.seek(
          playback.player.state.duration - const Duration(milliseconds: 300),
        );
        for (var attempt = 0; attempt < 80; attempt++) {
          await wait(100);
          if (playback.player.state.position < const Duration(seconds: 3)) {
            break;
          }
        }
        expect(
          playback.player.state.position,
          lessThan(const Duration(seconds: 3)),
        );
        expect(playback.playing, isTrue);
      }
      expect(stopped, 0);
      await sub.cancel();
      await playback.pauseForDeviceChange();
      await wait(300);
      expect(playback.playing, isFalse);
      await playback.setAudioOnly(true);
      await playback.setAudioOnly(false);
      await wait(300);
      expect(playback.playing, isFalse);
      await playback.play([
        MediaEntry(
          path: '${Directory.systemTemp.path}/paperplay-missing-718491.mp4',
          title: 'Missing',
          source: MediaSource.local,
        ),
        entry,
      ]);
      expect(playback.index, 0);
      expect(playback.playing, isFalse);
      expect(playback.error, isNotNull);
    },
  );
}
