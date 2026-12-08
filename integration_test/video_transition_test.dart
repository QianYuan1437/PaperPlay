import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  for (final scenario in [
    'same-size',
    'resized',
    'audio-playing',
    'audio-paused',
    'audio-fast-playing',
    'audio-fast-paused',
  ]) {
    testWidgets('$scenario never exposes pixels from the previous video', (
      tester,
    ) async {
      MediaKit.ensureInitialized();
      final playback = PlaybackController(
        videoConfiguration: const VideoControllerConfiguration(
          enableHardwareAcceleration: !bool.fromEnvironment(
            'SOFTWARE_RENDERING',
          ),
        ),
      );
      final audioTransition = scenario.startsWith('audio');
      final paused = scenario.endsWith('paused');
      playback.fastAudioSwitch = scenario.contains('fast');
      playback.setRememberProgress(false);
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await playback.shutdown();
      });
      final capture = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              key: capture,
              child: PlayerView(playback: playback),
            ),
          ),
        ),
      );
      await (playback.player.platform as NativePlayer).setProperty(
        'ao',
        'null',
      );
      final media =
          (audioTransition
                  ? ['audio']
                  : ['red', scenario == 'resized' ? 'small' : 'blue'])
              .map(
                (color) => MediaEntry(
                  path: File('test/fixtures/switch-$color.mp4').absolute.path,
                  title: color,
                  source: MediaSource.local,
                ),
              )
              .toList();
      Future<List<int>> pixel() async {
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final picture = await boundary.toImage(pixelRatio: 1);
        final bytes = (await picture.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final offset =
            ((picture.height ~/ 3) * picture.width + picture.width ~/ 3) * 4;
        final color = [for (var i = 0; i < 3; i++) bytes.getUint8(offset + i)];
        picture.dispose();
        return color;
      }

      bool red(List<int> c) => c[0] > 180 && c[1] < 70 && c[2] < 70;
      bool blue(List<int> c) => c[2] > 180 && c[0] < 70 && c[1] < 70;
      await playback.play(media);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
      await tester.pumpAndSettle();
      expect(
        red(await pixel()),
        isTrue,
        reason: 'Capture must include the real video texture',
      );
      final surface = tester.state(find.byType(Video));
      if (scenario == 'resized') {
        await playback.player.pause();
        await tester.pumpAndSettle();
        await playback.setBackgroundVideoSuppressed(true);
        await tester.pump();
        expect(
          find.byKey(const ValueKey('video-transition-cover')),
          findsOneWidget,
          reason: 'The first invalidated frame must already be covered',
        );
        expect(red(await pixel()), isFalse);
        await playback.setBackgroundVideoSuppressed(false);
        await playback.player.play();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pumpAndSettle();
      }
      final stale = <String>[];
      final firstFrames = <int>[];
      final rounds = const int.fromEnvironment('TRANSITION_ROUNDS') > 0
          ? const int.fromEnvironment('TRANSITION_ROUNDS')
          : Platform.isLinux && scenario == 'audio-paused'
          ? 120
          : 8;
      if (paused) await playback.player.pause();
      for (var round = 0; round < rounds; round++) {
        if (audioTransition) {
          await playback.setAudioOnly(true);
          await playback.seek(const Duration(seconds: 5));
          await tester.pumpAndSettle();
        }
        final watch = Stopwatch()..start();
        final operation = audioTransition
            ? playback.setAudioOnly(false)
            : round.isEven
            ? playback.next()
            : playback.previous();
        var reached = false;
        var lastPixel = <int>[];
        for (var frame = 0; frame < 24; frame++) {
          await tester.pump();
          final c = await pixel();
          lastPixel = c;
          final old = audioTransition || round.isEven ? red(c) : blue(c);
          if (old) {
            stale.add(
              '$round/$frame/${watch.elapsedMilliseconds}ms/$c/ready=${playback.videoReady}',
            );
          }
          final fresh = audioTransition || round.isEven ? blue(c) : red(c);
          if (!reached && fresh) firstFrames.add(watch.elapsedMilliseconds);
          reached |= fresh;
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 8)),
          );
        }
        await operation;
        final nativeState = <String, String>{};
        if (!reached) {
          final native = playback.player.platform as NativePlayer;
          for (final property in [
            'vid',
            'pause',
            'seeking',
            'time-pos',
            'video-out-params',
            'eof-reached',
          ]) {
            nativeState[property] = await native.getProperty(property);
          }
        }
        expect(
          reached,
          isTrue,
          reason:
              '$scenario round=$round elapsed=${watch.elapsedMilliseconds}ms '
              'pixel=$lastPixel ready=${playback.videoReady} '
              'position=${playback.player.state.position} '
              'track=${playback.player.state.track.video.id} '
              'playing=${playback.playing} stale=$stale firstFrames=$firstFrames '
              'diagnostic=${playback.frameDiagnostic} mpv=$nativeState',
        );
        expect(playback.videoReady, isTrue);
        expect(playback.playing, !paused);
        expect(identical(tester.state(find.byType(Video)), surface), isTrue);
        if (audioTransition) {
          await playback.seek(Duration.zero);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 200)),
          );
          await tester.pumpAndSettle();
        }
      }
      // ignore: avoid_print
      print('$scenario: stale=$stale firstFreshMs=$firstFrames');
      expect(stale, isEmpty);
      if (scenario == 'audio-fast-playing') {
        await playback.setAudioOnly(true);
        expect(playback.player.state.track.video.id, isNot('no'));
        await playback.setBackgroundVideoSuppressed(true);
        expect(playback.player.state.track.video.id, 'no');
        expect(playback.playing, isTrue);
        await playback.setBackgroundVideoSuppressed(false);
        expect(playback.audioOnly, isTrue);
        expect(playback.player.state.track.video.id, 'no');
        await playback.setAudioOnly(false);
        expect(playback.player.state.track.video.id, isNot('no'));
      }
    });
  }
}
