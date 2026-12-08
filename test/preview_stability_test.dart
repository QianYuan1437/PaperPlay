import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:paperplay/ui/widgets.dart';

void main() {
  testWidgets(
    'blurred playback artwork stays still across GIF loop boundaries',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PreviewPrivacy(
            enabled: true,
            child: Center(
              child: MediaArt(
                width: 48,
                height: 48,
                entry: MediaEntry(
                  path: 'video.mp4',
                  title: 'video',
                  source: MediaSource.local,
                  preview: File(
                    'test/fixtures/animated-preview.gif',
                  ).absolute.path,
                ),
              ),
            ),
          ),
        ),
      );
      final pixels = <int>[];
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await tester.pump(const Duration(milliseconds: 500));
        final image = tester.widget<RawImage>(find.byType(RawImage)).image;
        if (image != null) {
          final bytes = await tester.runAsync(
            () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
          );
          pixels.add(bytes!.getUint8(0));
        }
      }
      expect(pixels.length, greaterThanOrEqualTo(8));
      expect(
        pixels.toSet().length,
        1,
        reason: 'A preview must not animate behind its blur',
      );
    },
  );
}
