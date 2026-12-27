import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/services/steam_scanner.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/services/playback_progress.dart';

void main() {
  test('refresh discovers adjacent art after a cache miss', () async {
    final dir = await Directory.systemTemp.createTemp('paperplay-art-');
    addTearDown(() => dir.delete(recursive: true));
    final track = await File(p.join(dir.path, 'track.mp3')).writeAsBytes([0]);
    Future<String?> art() async => (await SteamScanner.importLocal([
      track.path,
    ], coverDirectory: p.join(dir.path, 'covers'))).items.single.preview;
    expect(await art(), isNull);
    final album = await File(
      'assets/logo.png',
    ).copy(p.join(dir.path, 'cover.png'));
    expect(await art(), album.path);
    final single = await album.copy(p.join(dir.path, 'track.png'));
    expect(await art(), single.path);
    await single.delete();
    expect(await art(), album.path);
  });
  test(
    'MP4 and M4A covers survive import/cache/reload; video stays video',
    () async {
      final dir = await Directory.systemTemp.createTemp('paperplay-covers-');
      addTearDown(() => dir.delete(recursive: true));
      final mp4 = await File(
        'test/fixtures/cover.m4a',
      ).copy('${dir.path}/sound.mp4');
      final m4a = await File(
        'test/fixtures/cover.m4a',
      ).copy('${dir.path}/sound.m4a');
      final video = await File(
        'test/fixtures/sample.mp4',
      ).copy('${dir.path}/video.mp4');
      await File('${dir.path}/broken.m4a').writeAsString('not a valid file');
      final result = await SteamScanner.importLocal([
        dir.path,
      ], coverDirectory: '${dir.path}/cache');
      expect(result.items, hasLength(4));
      for (final file in [mp4, m4a]) {
        final entry = result.items.singleWhere(
          (e) => e.id == pathKey(file.path),
        );
        expect(entry.isAudio, isTrue);
        expect(entry.preview, isNotNull);
        expect(
          // The PNG embedded in cover.m4a is independent of current app branding.
          sha256.convert(await File(entry.preview!).readAsBytes()).toString(),
          'c93fb5de67a8a51d1f54a372f6eb4ccdd77140017804c7ffff45eaea03131827',
        );
        expect(MediaEntry.fromJson(entry.toJson()).preview, entry.preview);
        expect(MediaEntry.fromJson(entry.toJson()).isAudio, isTrue);
        final again = await SteamScanner.importLocal([
          file.path,
        ], coverDirectory: '${dir.path}/cache');
        expect(again.items.single.preview, entry.preview);
      }
      expect(
        result.items.singleWhere((e) => e.id == pathKey(video.path)).isAudio,
        isFalse,
      );
      expect(
        result.items.singleWhere((e) => e.path.endsWith('broken.m4a')).preview,
        isNull,
      );
    },
  );
  test(
    'progress preserves independent files; completion and opt-out reset bookmarks',
    () {
      final memory = PlaybackProgress();
      memory.record(
        'a',
        const Duration(seconds: 15),
        const Duration(minutes: 1),
      );
      memory.record(
        'b',
        const Duration(seconds: 25),
        const Duration(minutes: 1),
      );
      final restored = PlaybackProgress()
        ..restore({'playbackPositions': Map.of(memory.positions)});
      expect(restored.start('a'), const Duration(seconds: 15));
      expect(restored.start('b'), const Duration(seconds: 25));
      restored.record(
        'a',
        const Duration(minutes: 1),
        const Duration(minutes: 1),
        completed: true,
      );
      expect(restored.start('a'), isNull);
      restored.setEnabled(false);
      restored.record(
        'b',
        const Duration(seconds: 5),
        const Duration(minutes: 1),
      );
      expect(restored.positions, isEmpty);
      restored.setEnabled(true);
      expect(restored.start('b'), isNull);
    },
  );
}
