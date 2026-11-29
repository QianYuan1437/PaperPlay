import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'native bookmarks resume audio/video after restart; opt-out and completion reset',
    (tester) async {
      MediaKit.ensureInitialized();
      final dir = await Directory.systemTemp.createTemp('paperplay-progress-');
      final store = LibraryStore(File('${dir.path}/library.json'));
      final audio = MediaEntry(
        path: File('test/fixtures/cover.m4a').absolute.path,
        title: '音频',
        source: MediaSource.local,
      );
      final video = MediaEntry(
        path: File('test/fixtures/sample.mp4').absolute.path,
        title: '视频',
        source: MediaSource.local,
      );
      var playback = PlaybackController();
      var app = AppState(store, playback);
      Future<void> mount() async {
        await app.initialize();
        app.performanceEnabled = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(body: PlayerView(playback: playback)),
          ),
        );
        await tester.pumpAndSettle();
        await (playback.player.platform as NativePlayer).setProperty(
          'ao',
          'null',
        );
      }

      Future<void> settle() async {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 350)),
        );
        await tester.pump();
      }

      Future<void> close() async {
        await app.save();
        await store.flush();
        await tester.pumpWidget(const SizedBox.shrink());
        await playback.shutdown();
        app.dispose();
      }

      await mount();
      await playback.play([audio, video]);
      await settle();
      await playback.player.pause();
      await playback.seek(const Duration(seconds: 5));
      await settle();
      final bookmark = playback.player.state.position;
      expect(bookmark.inMilliseconds, inInclusiveRange(4750, 5250));
      await playback.clear();
      expect(
        playback.progress.start(audio.id)!.inMilliseconds,
        bookmark.inMilliseconds,
      );
      await playback.play([audio, video]);
      await settle();
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(
          bookmark.inMilliseconds - 300,
          bookmark.inMilliseconds + 1300,
        ),
      );
      await playback.jump(1);
      await settle();
      await playback.player.pause();
      await playback.seek(const Duration(milliseconds: 1200));
      await settle();
      await close();

      playback = PlaybackController();
      app = AppState(store, playback);
      await mount();
      expect(playback.current!.id, video.id);
      await playback.toggle();
      await settle();
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(1100, 2200),
      );
      await playback.jump(0);
      await settle();
      expect(
        playback.player.state.position.inMilliseconds,
        inInclusiveRange(
          bookmark.inMilliseconds - 300,
          bookmark.inMilliseconds + 1300,
        ),
      );
      playback.setRememberProgress(false);
      await close();

      playback = PlaybackController();
      app = AppState(store, playback);
      await mount();
      expect(playback.progress.enabled, isFalse);
      await playback.toggle();
      await settle();
      expect(playback.player.state.position.inSeconds, lessThan(2));
      expect(playback.progress.positions, isEmpty);
      playback.setRememberProgress(true);
      await playback.jump(1);
      await settle();
      await playback.seek(const Duration(milliseconds: 2700));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 1)),
      );
      await tester.pump();
      expect(playback.progress.start(video.id), isNull);
      await close();
      await dir.delete(recursive: true);
    },
  );
}
