import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/models/video_loading.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'bounded large-file bookmarks survive next/previous, audio mode and cold restart',
    (tester) async {
      MediaKit.ensureInitialized();
      const folder = String.fromEnvironment('RESUME_STORE');
      final temporary = folder.isEmpty;
      final directory = temporary
          ? await Directory.systemTemp.createTemp('paperplay-resume-matrix-')
          : await Directory(folder).create(recursive: true);
      const phase = String.fromEnvironment(
        'RESUME_PHASE',
        defaultValue: 'both',
      );
      final files = [
        File(
          const String.fromEnvironment(
            'RESUME_A',
            defaultValue: 'docs/media/tide.mp4',
          ),
        ).absolute,
        File(
          const String.fromEnvironment(
            'RESUME_B',
            defaultValue: 'docs/media/forest.mp4',
          ),
        ).absolute,
      ];
      final entries = [
        for (var i = 0; i < files.length; i++)
          MediaEntry(
            path: files[i].path,
            title: 'Resume $i',
            source: MediaSource.local,
          ),
      ];
      final sizes = [for (final file in files) await file.length()];
      final metrics = <Map<String, Object>>[];
      final baselineRss = ProcessInfo.currentRss;
      final vanished = <String>[];
      for (final mode in VideoLoading.values) {
        final store = LibraryStore(File('${directory.path}/${mode.name}.json'));
        Future<void> run(bool restore) async {
          final playback = PlaybackController();
          final app = AppState(store, playback);
          await app.initialize();
          app.performanceEnabled = false;
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(body: PlayerView(playback: playback)),
            ),
          );
          await tester.pumpAndSettle();
          final native = playback.player.platform as NativePlayer;
          await native.setProperty('ao', 'null');
          Future<void> waitFor(FutureOr<bool> Function() ready) async {
            final clock = Stopwatch()..start();
            while (!await ready() &&
                clock.elapsed < const Duration(seconds: 10)) {
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 15)),
              );
              await tester.pump();
            }
            expect(
              await ready(),
              isTrue,
              reason: 'Native playback did not become ready in 10 seconds',
            );
          }

          Future<void> openAt(
            Future<void> Function() action,
            Duration target,
            int index,
            String label,
          ) async {
            final clock = Stopwatch()..start();
            var ended = false;
            final operation = action().whenComplete(() => ended = true);
            await waitFor(() {
              if (target > const Duration(milliseconds: 700) &&
                  playback.progress.start(entries[index].id) == null &&
                  playback.player.state.position <
                      target - const Duration(milliseconds: 600)) {
                vanished.add('${mode.name}/$label');
              }
              return ended &&
                  playback.current?.id == entries[index].id &&
                  (playback.audioOnly || playback.videoReady) &&
                  (playback.player.state.position - target).abs() <
                      const Duration(milliseconds: 700) &&
                  playback.player.state.duration > Duration.zero;
            });
            await operation;
            await playback.player.pause();
            expect(playback.error, isNull);
            metrics.add({
              'mode': mode.name,
              'action': label,
              'ms': clock.elapsedMilliseconds,
              'positionMs': playback.player.state.position.inMilliseconds,
              'targetMs': target.inMilliseconds,
              'rssMiB': ProcessInfo.currentRss ~/ 1048576,
            });
          }

          try {
            if (!restore) {
              await playback.setFastAudioSwitch(true);
              await playback.setLoading(mode, cacheMiB: 128);
              await playback.play(entries);
              await waitFor(
                () => playback.player.state.duration > Duration.zero,
              );
              final firstTarget = playback.player.state.duration * 0.45;
              await playback.player.pause();
              await playback.seek(firstTarget);
              await waitFor(
                () =>
                    (playback.player.state.position - firstTarget).abs() <
                    const Duration(milliseconds: 600),
              );
              // Leave enough time for mpv's position stream to acknowledge the seek.
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 200)),
              );
              await playback.next();
              await waitFor(
                () =>
                    playback.player.state.duration > Duration.zero &&
                    playback.player.state.videoParams.w != null,
              );
              await playback.player.pause();
              final secondTarget = playback.player.state.duration * 0.55;
              await playback.seek(secondTarget);
              await waitFor(
                () =>
                    (playback.player.state.position - secondTarget).abs() <
                    const Duration(milliseconds: 600),
              );
              await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 200)),
              );
              final savedFirst = playback.progress.start(entries[0].id)!;
              await openAt(playback.previous, savedFirst, 0, 'previous-resume');
              final beforeAudio = playback.player.state.position;
              await playback.setAudioOnly(true);
              await playback.setAudioOnly(false);
              expect(
                (playback.player.state.position - beforeAudio).abs(),
                lessThan(const Duration(milliseconds: 700)),
              );
              final savedSecond = playback.progress.start(entries[1].id)!;
              await openAt(playback.next, savedSecond, 1, 'next-resume');
              for (
                var round = 0;
                round <
                    const int.fromEnvironment('RESUME_ROUNDS', defaultValue: 1);
                round++
              ) {
                await openAt(
                  playback.previous,
                  playback.progress.start(entries[0].id)!,
                  0,
                  'repeat-previous-$round',
                );
                await openAt(
                  playback.next,
                  playback.progress.start(entries[1].id)!,
                  1,
                  'repeat-next-$round',
                );
              }
              final moving = playback.player.state.position;
              await playback.toggle();
              await playback.setAudioOnly(true);
              await waitFor(
                () =>
                    playback.player.state.position >
                    moving + const Duration(milliseconds: 120),
              );
              final audioPosition = playback.player.state.position;
              final resumeClock = Stopwatch()..start();
              await playback.setAudioOnly(false);
              await waitFor(
                () =>
                    playback.videoReady &&
                    playback.player.state.position >
                        audioPosition + const Duration(milliseconds: 120),
              );
              metrics.add({
                'mode': mode.name,
                'action': 'running-audio-video-resume',
                'ms': resumeClock.elapsedMilliseconds,
                'advancedMs': (playback.player.state.position - audioPosition)
                    .inMilliseconds,
              });
              expect(
                resumeClock.elapsed -
                    (playback.player.state.position - audioPosition),
                lessThan(const Duration(milliseconds: 500)),
                reason:
                    'Fast audio switching must not stall the playback clock',
              );
              expect(playback.current!.id, entries[1].id);
              expect(playback.playing, isTrue);
              expect(
                (playback.player.state.position - moving).inMilliseconds,
                lessThan(1800),
              );
              await playback.player.pause();
              // Persist both strategies: disk uses fast switching, memory uses
              // resource saving. The restart phase must restore that choice.
              await playback.setFastAudioSwitch(mode == VideoLoading.disk);
              await playback.setAudioOnly(mode == VideoLoading.memory);
            } else {
              final saved = await store.load();
              if (phase == 'restore') {
                expect(saved['testSeedPid'], isA<int>());
                expect(
                  saved['testSeedPid'],
                  isNot(pid),
                  reason: 'Must run in a fresh process',
                );
              }
              final target = playback.progress.start(entries[1].id)!;
              expect(playback.loadingMode, mode);
              expect(playback.videoCacheMiB, 128);
              expect(playback.fastAudioSwitch, mode == VideoLoading.disk);
              expect(playback.audioOnly, mode == VideoLoading.memory);
              await openAt(playback.toggle, target, 1, 'cold-restart');
              final before = playback.player.state.position;
              final clock = Stopwatch()..start();
              await playback.setAudioOnly(true);
              await playback.setAudioOnly(false);
              // Track changes and mpv's output initialization are asynchronous.
              // Cached dimensions alone can still describe the previous output.
              await waitFor(
                () async =>
                    playback.videoReady &&
                    (playback.player.state.videoParams.w ?? 0) > 0 &&
                    (await native.getProperty(
                      'video-out-params/pixelformat',
                    )).isNotEmpty,
              );
              expect(
                (playback.player.state.position - before).abs(),
                lessThan(const Duration(milliseconds: 700)),
              );
              metrics.add({
                'mode': mode.name,
                'action': 'audio-video-resume',
                'ms': clock.elapsedMilliseconds,
              });
              expect(
                await native.getProperty('video-out-params/pixelformat'),
                isNotEmpty,
              );
              // Resume playback as well as restoring a paused timestamp.
              await playback.toggle();
              await waitFor(
                () =>
                    playback.player.state.position >
                    before + const Duration(milliseconds: 150),
              );
              await playback.player.pause();
            }
            final cache =
                jsonDecode(await native.getProperty('demuxer-cache-state'))
                    as Map;
            final packets =
                (cache['fw-bytes'] as num? ?? 0) +
                (cache['bw-bytes'] as num? ?? 0);
            expect(packets, lessThan(160 * 1048576));
            playback.onPersist = null;
            await app.save();
            await store.flush();
            if (!restore) {
              await store.save({...await store.load(), 'testSeedPid': pid});
            }
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await playback.shutdown();
            await store.flush();
            app.dispose();
          }
        }

        if (phase != 'restore') await run(false);
        if (phase != 'seed') await run(true);
      }
      // ignore: avoid_print
      print(
        'Resume matrix pid=$pid sizes=$sizes metrics=${jsonEncode(metrics)} vanished=$vanished peakGrowthMiB=${(ProcessInfo.maxRss - baselineRss) ~/ 1048576}',
      );
      expect(
        vanished,
        isEmpty,
        reason: 'Restoring must not transiently erase the saved bookmark',
      );
      if (sizes.any((size) => size > 400000000)) {
        expect(ProcessInfo.maxRss - baselineRss, lessThan(600 * 1048576));
      }
      if (temporary) await directory.delete(recursive: true);
    },
  );
}
