import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_controller.dart';
import 'package:paperplay/ui/player_view.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('fresh frame must belong to the texture bound by Flutter', (
    tester,
  ) async {
    MediaKit.ensureInitialized();
    final playback = PlaybackController();
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await playback.shutdown();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: PlayerView(playback: playback)),
      ),
    );
    await (playback.player.platform as NativePlayer).setProperty('ao', 'null');
    final entries = ['red', 'small']
        .map(
          (name) => MediaEntry(
            path: File('test/fixtures/switch-$name.mp4').absolute.path,
            title: name,
            source: MediaSource.local,
          ),
        )
        .toList();
    Future<void> tick() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    await playback.play(entries);
    final initial = Stopwatch()..start();
    while (!playback.videoReady &&
        initial.elapsed < const Duration(seconds: 10)) {
      await tick();
    }
    expect(playback.videoReady, isTrue);
    final texture = playback.video.notifier.value!.id;
    // Hold the old binding while the native renderer creates the real resized
    // texture. This makes delayed resize delivery deterministic without sleeps
    // in production or replacing the native decoder with a fake.
    final previous = texture.value;
    int? incoming;
    var holding = true;
    void delayBinding() {
      if (holding && texture.value != previous) {
        incoming = texture.value;
        texture.value = previous;
      }
    }

    texture.addListener(delayBinding);
    addTearDown(() => texture.removeListener(delayBinding));
    final operation = playback.next();
    final watch = Stopwatch()..start();
    while (watch.elapsed < const Duration(milliseconds: 600)) {
      await tick();
    }
    expect(
      incoming,
      isNotNull,
      reason: 'Test must delay a real texture resize',
    );
    final revealedBeforeBinding = playback.videoReady;
    final coveredBeforeBinding = find
        .byKey(const ValueKey('video-transition-cover'))
        .evaluate()
        .isNotEmpty;
    holding = false;
    texture.value = incoming;
    await operation;
    while (!playback.videoReady &&
        watch.elapsed < const Duration(seconds: 10)) {
      await tick();
    }
    expect(playback.videoReady, isTrue);
    expect(
      revealedBeforeBinding,
      isFalse,
      reason:
          'Native rendering is not enough while Flutter still uses the previous texture',
    );
    expect(coveredBeforeBinding, isTrue);
  });
}
