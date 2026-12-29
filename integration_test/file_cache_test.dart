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
    'background playback keeps bookmarks in RAM and loops without the source',
    (tester) async {
      MediaKit.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('paperplay-ram-');
      final store = LibraryStore(File('${dir.path}/library.json'));
      await store.save({
        'performanceEnabled': false,
        'videoLoading': 'memory',
        'videoCacheMiB': 0,
      });
      final playback = PlaybackController();
      final app = AppState(store, playback);
      await app.initialize();
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox.shrink());
        await playback.shutdown();
        await store.flush();
        app.dispose();
        await dir.delete(recursive: true);
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: PlayerView(playback: playback)),
        ),
      );
      await tester.pumpAndSettle();
      final native = playback.player.platform as NativePlayer;
      await native.setProperty('ao', 'null');
      final file = await File(
        const String.fromEnvironment(
          'RAM_MEDIA',
          defaultValue: 'test/fixtures/tray-audio.mp4',
        ),
      ).copy('${dir.path}/测试 sample.mp4');
      final item = MediaEntry(
        path: file.path,
        title: 'RAM',
        source: MediaSource.local,
      );
      await playback.setBackgroundVideoSuppressed(true);
      await playback.play([item]);
      await store.flush();
      final before = await store.file.lastModified();
      Future<void> wait(int ms) async {
        await tester.runAsync(
          () => Future<void>.delayed(Duration(milliseconds: ms)),
        );
        await tester.pump();
      }

      await wait(11000);
      await store.flush();
      expect(
        playback.playing,
        isTrue,
        reason:
            '${playback.error} ${playback.cacheNote} ${playback.player.state.tracks}',
      );
      expect(
        await store.file.lastModified(),
        before,
        reason: 'Steady playback rewrote library.json',
      );
      expect(playback.videoCacheMiB, 0);
      expect(await native.getProperty('path'), startsWith('paperplayram://'));
      expect(await native.getProperty('cache-on-disk'), 'no');
      await file.delete();
      final duration = playback.player.state.duration;
      await playback.seek(duration - const Duration(milliseconds: 600));
      await wait(1700);
      expect(playback.playing, isTrue);
      expect(
        playback.player.state.position,
        lessThan(const Duration(seconds: 3)),
      );
      expect(playback.error, isNull);
      await playback.toggle();
      await playback.seek(const Duration(seconds: 4));
      await wait(500);
      expect(playback.playing, isFalse);
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(3700, 4300),
      );
      await store.flush();
      expect((await store.load())['videoCacheMiB'], 0);
      await File('test/fixtures/tray-audio.mp4').copy(file.path);
      await playback.setLoading(VideoLoading.memory, cacheMiB: 128);
      await wait(500);
      expect(
        await native.getProperty('path'),
        isNot(startsWith('paperplayram://')),
      );
      expect(playback.playing, isFalse);
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(3700, 4300),
      );
      await playback.setLoading(VideoLoading.memory, cacheMiB: 0);
      await wait(500);
      expect(await native.getProperty('path'), startsWith('paperplayram://'));
      expect(playback.playing, isFalse);
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(3700, 4300),
      );
      expect(playback.player.state.playlist.medias, hasLength(1));
      await playback.setBackgroundVideoSuppressed(false);
      await playback.toggle();
      await wait(1000);
      expect(
        await native.getProperty('video-out-params/pixelformat'),
        isNotEmpty,
      );
      expect(playback.playing, isTrue);
      expect(playback.player.state.position.inMilliseconds, greaterThan(4200));
      await playback.clear();
      expect(playback.cacheNote, isNull);
      expect(playback.error, isNull);
    },
  );
}
