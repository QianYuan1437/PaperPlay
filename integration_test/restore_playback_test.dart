import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';
import 'package:paperplay/ui/widgets.dart';
import 'package:paperplay/services/steam_scanner.dart';

class _Scanner extends SteamScanner {
  _Scanner(this.root);
  final String root;

  @override
  Future<List<String>> discoverRoots(List<String> manual) async => [root];
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('restored queue starts from the video surface before the bar', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final directory = await Directory.systemTemp.createTemp(
      'paperplay-restore-',
    );
    final store = LibraryStore(File('${directory.path}/library.json'));
    final media = File(
      const String.fromEnvironment(
        'TEST_MEDIA',
        defaultValue: 'test/fixtures/sample.mp4',
      ),
    ).absolute;
    final entry = MediaEntry(
      path: media.path,
      title: '恢复的视频',
      source: MediaSource.local,
    );
    await store.save({
      'queue': [entry.toJson()],
      'audioOnly': false,
    });
    final playback = PlaybackController();
    final app = AppState(store, playback);
    await app.initialize();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await playback.shutdown();
      await store.flush();
      app.dispose();
      await directory.delete(recursive: true);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.windows),
        home: Scaffold(
          body: Center(child: PlayerView(playback: playback)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await (playback.player.platform as NativePlayer).setProperty('ao', 'null');
    expect(playback.player.state.playlist.medias, isEmpty);
    final restoreButton = find.byKey(const ValueKey('load-restored-video'));
    if (restoreButton.evaluate().isNotEmpty) {
      await tester.tap(restoreButton);
    } else {
      // Exercise the original media_kit control as the red reproduction.
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byType(Video)));
      await tester.pump(const Duration(milliseconds: 200));
      final control = find.byType(MaterialDesktopPlayOrPauseButton);
      await tester.tap(control);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 900)),
    );
    await tester.pumpAndSettle();
    expect(
      playback.player.state.playlist.medias,
      isNotEmpty,
      reason:
          'The video play button must load the restored file, not toggle an empty native player',
    );
    expect(playback.player.state.duration, greaterThan(Duration.zero));
    expect(playback.player.state.position, greaterThan(Duration.zero));
    expect(playback.playing, isTrue);
    await playback.toggle();
    expect(playback.playing, isFalse);
  });
  testWidgets('refresh removes stale wallpaper errors and restores local art', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final temp = await Directory.systemTemp.createTemp('paperplay-library-');
    final root = await Directory('${temp.path}/431960').create();
    final store = LibraryStore(File('${temp.path}/library.json'));
    final playback = PlaybackController();
    final app = AppState(store, playback, scanner: _Scanner(root.path));
    final missing = MediaEntry(
      path: '${root.path}/100/deleted.mp4',
      title: 'Removed',
      source: MediaSource.wallpaper,
      workshopId: '100',
    );
    final track = MediaEntry(
      path: File('test/fixtures/cover.m4a').absolute.path,
      title: 'Local',
      source: MediaSource.local,
    );
    final offline = MediaEntry(
      path: '${temp.path}/offline/431960/200/file.mp4',
      title: 'Offline',
      source: MediaSource.wallpaper,
    );
    await store.save({
      'performanceEnabled': false,
      'autoScan': false,
      'volume': 35,
      'queue': [missing, track, track, offline].map((e) => e.toJson()).toList(),
      'queueIndex': 2,
    });
    await app.initialize();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await playback.shutdown();
      await store.flush();
      app.dispose();
      await temp.delete(recursive: true);
    });
    expect(playback.queue.map((e) => e.title), ['Local', 'Local', 'Offline']);
    expect(playback.index, 1);
    final migrated = await store.load();
    expect(migrated['volume'], 35);
    expect(migrated['queue'], hasLength(3));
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
    await playback.play([missing, track, missing]);
    await tester.pumpAndSettle();
    expect(playback.error, contains('文件已移动'));
    await app.scan();
    await tester.pumpAndSettle();
    expect(playback.error, isNull);
    expect(playback.queue.single.id, track.id);
    expect(playback.playing, isFalse);
    expect(playback.index, 0);
    await app.import([track.path]);
    await tester.pumpAndSettle();
    final cover = app.local.single.preview;
    expect(cover, isNotNull);
    expect(playback.current!.preview, cover);
    final art = find.descendant(
      of: find.byType(PlayerView),
      matching: find.byType(MediaArt),
    );
    final thumb = find.descendant(
      of: find.byType(PlaybackBar),
      matching: find.byType(MediaArt),
    );
    for (final finder in [art, thumb]) {
      expect(tester.widget<MediaArt>(finder).entry!.preview, cover);
      expect(tester.widget<MediaArt>(finder).fit, BoxFit.cover);
    }
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.text('适配')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('适配'));
    await tester.pumpAndSettle();
    expect(tester.widget<MediaArt>(art).fit, BoxFit.contain);
    expect(tester.widget<MediaArt>(thumb).fit, BoxFit.cover);
    await mouse.removePointer();
    await store.flush();
    final data = await store.load();
    expect((data['queue'] as List).single['preview'], cover);
    expect(data['queueIndex'], 0);
    await playback.play([missing]);
    await app.scan();
    expect(playback.queue, isEmpty);
    expect(playback.error, isNull);
    await store.flush();
    expect((await store.load())['queue'], isEmpty);
  });
}
