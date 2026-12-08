import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart';
import 'package:paperplay/app_state.dart';
import 'package:paperplay/main.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/desktop_service.dart';
import 'package:paperplay/services/library_store.dart';
import 'package:paperplay/services/playback_controller.dart';

void traceStage(String message) {
  if (Platform.isLinux) {
    File(
      '/tmp/paperplay-tray-stages.log',
    ).writeAsStringSync('$message\n', mode: FileMode.append);
  }
}

void main() {
  traceStage('[DEBUG-linux-tray] main');
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (Platform.isLinux) {
    binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  }
  testWidgets('restoring the tray window preserves uninterrupted audio', (
    tester,
  ) async {
    traceStage('[DEBUG-linux-tray] test body');
    MediaKit.ensureInitialized();
    await windowManager.ensureInitialized();
    traceStage('[DEBUG-linux-tray] window ready');
    final directory = await Directory.systemTemp.createTemp('paperplay-tray-');
    traceStage('[DEBUG-linux-tray] temp ready');
    final playback = PlaybackController();
    final app = AppState(
      LibraryStore(File('${directory.path}/library.json')),
      playback,
    );
    await app.initialize();
    traceStage('[DEBUG-linux-tray] app ready');
    app.autoScan = false;
    app.performanceEnabled = false;
    final desktop = DesktopService(app);
    await desktop.initialize();
    traceStage('[DEBUG-linux-tray] desktop ready');
    addTearDown(() async {
      await desktop.show();
      await tester.pumpWidget(const SizedBox.shrink());
      await desktop.dispose();
      playback.onPersist = null;
      await playback.shutdown();
      await app.store.flush();
      app.dispose();
      await directory.delete(recursive: true);
    });
    await tester.pumpWidget(PaperPlayApp(app: app, desktop: desktop));
    await tester.pumpAndSettle();
    traceStage('[DEBUG-linux-tray] widget ready');
    await desktop.show();
    await (playback.player.platform as NativePlayer).setProperty('ao', 'null');
    final file = File(
      const String.fromEnvironment(
        'TEST_MEDIA',
        defaultValue: 'test/fixtures/tray-audio.mp4',
      ),
    ).absolute;
    final entry = MediaEntry(
      path: file.path,
      title: 'Tray audio regression',
      source: MediaSource.local,
    );
    Future<void> wait(Duration duration) async {
      await tester.runAsync(() => Future<void>.delayed(duration));
      // Linux stops scheduling Flutter frames while GTK is hidden/iconified.
      // Waiting for pump() there would deadlock the test before it can restore.
      if (!Platform.isLinux || app.windowVisible.value) await tester.pump();
    }

    Future<void> until(bool Function() condition) async {
      final watch = Stopwatch()..start();
      while (!condition() && watch.elapsed < const Duration(seconds: 10)) {
        await wait(const Duration(milliseconds: 20));
      }
      expect(condition(), isTrue);
    }

    if (Platform.isLinux) {
      await tester.tap(find.text('播放队列').first);
      await tester.pumpAndSettle();
    }
    traceStage('[DEBUG-linux-tray] start playback');
    await playback.play([entry], asAudio: true);
    await wait(const Duration(milliseconds: 600));
    final foregroundPosition = playback.player.state.position;
    await wait(const Duration(milliseconds: 1200));
    expect(
      (playback.player.state.position - foregroundPosition).inMilliseconds,
      greaterThan(800),
      reason: 'Foreground audio mode must keep its clock running too',
    );
    if (Platform.isLinux) {
      await tester.tap(find.text('概览').first);
      await tester.pumpAndSettle();
    }
    final lags = <int>[];
    final tracks = <String>[];
    for (var round = 0; round < 3; round++) {
      await desktop.hide();
      await wait(const Duration(milliseconds: 200));
      expect(playback.backgroundVideoSuppressed, isTrue);
      expect(playback.player.state.track.video.id, 'no');
      final target = playback.player.state.duration * 0.65;
      await playback.seek(target);
      await wait(const Duration(milliseconds: 400));
      final before = playback.player.state.position;
      final watch = Stopwatch()..start();
      // Actual tray callback, including native show/focus and visibility policy.
      desktop.onTrayIconMouseDown();
      await wait(const Duration(milliseconds: 1200));
      final advanced = (playback.player.state.position - before).inMilliseconds;
      lags.add(watch.elapsedMilliseconds - advanced);
      tracks.add(playback.player.state.track.video.id);
      expect(app.windowVisible.value, isTrue);
      expect(playback.audioOnly, isTrue);
      expect(playback.playing, isTrue);
    }
    // ignore: avoid_print
    print('Tray restore: clock lag ms=$lags; video tracks=$tracks');
    expect(
      lags.every((lag) => lag < 450),
      isTrue,
      reason: 'Showing an audio-only window must not stall the media clock',
    );
    expect(
      tracks,
      everyElement('no'),
      reason: 'Showing controls must not restart a hidden video decoder',
    );

    // A paused session must stay paused, including duplicate restore events.
    await playback.player.pause();
    // Pause commands complete before the final position event is delivered.
    await wait(const Duration(milliseconds: 250));
    final pausedPosition = playback.player.state.position;
    await desktop.hide();
    await until(() => playback.backgroundVideoSuppressed);
    await desktop.show();
    desktop.onWindowRestore();
    await until(() => !playback.backgroundVideoSuppressed);
    await wait(const Duration(milliseconds: 200));
    expect(playback.playing, isFalse);
    expect(playback.player.state.track.video.id, 'no');
    expect(playback.player.state.position, pausedPosition);

    // Only an explicit video request should restart the decoder, with a fresh
    // frame even when paused. The next foreground audio switch remains warm.
    await playback.setAudioOnly(false);
    await until(() => playback.videoReady);
    expect(playback.player.state.track.video.id, isNot('no'));
    expect(playback.playing, isFalse);
    await playback.setAudioOnly(true);
    expect(playback.player.state.track.video.id, isNot('no'));
    await playback.player.play();

    // Taskbar minimize/restore follows the same policy as tray show.
    await windowManager.minimize();
    await until(() => playback.backgroundVideoSuppressed);
    await desktop.show();
    await until(() => !playback.backgroundVideoSuppressed);
    expect(playback.player.state.track.video.id, 'no');
    expect(playback.playing, isTrue);

    // Opening another file should not inherit the previous file's cold state.
    await playback.play([entry], asAudio: true);
    expect(playback.player.state.track.video.id, isNot('no'));
    app.suspendVideoInBackground = false;
    app.changed();
    await desktop.hide();
    await wait(const Duration(milliseconds: 150));
    await desktop.show();
    await wait(const Duration(milliseconds: 150));
    expect(playback.backgroundVideoSuppressed, isFalse);
    expect(playback.player.state.track.video.id, isNot('no'));

    await playback.setFastAudioSwitch(false);
    await desktop.hide();
    await desktop.show();
    await wait(const Duration(milliseconds: 150));
    expect(playback.player.state.track.video.id, 'no');
    expect(playback.playing, isTrue);

    // Ordinary video mode must still restore its picture automatically.
    app.suspendVideoInBackground = true;
    app.changed();
    await playback.setAudioOnly(false);
    await until(() => playback.videoReady);
    await desktop.hide();
    await until(() => playback.backgroundVideoSuppressed);
    await desktop.show();
    await until(
      () => !playback.backgroundVideoSuppressed && playback.videoReady,
    );
    expect(playback.player.state.track.video.id, isNot('no'));
  });
}
