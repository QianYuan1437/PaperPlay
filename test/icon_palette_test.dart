import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/models/icon_palette.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('unknown or missing palettes restore the original waveform', () {
    for (final value in [null, 1, 'unknown']) {
      expect(IconPalette.restore(value), IconPalette.wave);
    }
  });

  test(
    'every palette ships matching website, tray and desktop artwork',
    () async {
      final icons = <String>{};
      for (final palette in IconPalette.values) {
        for (final playing in [false, true]) {
          final png = palette.asset(playing: playing);
          final ico = palette.asset(playing: playing, windows: true);
          expect(icons.add(png), isTrue);
          final bytes = Uint8List.sublistView(await rootBundle.load(png));
          final web = png
              .replaceFirst('assets/logo', 'docs/icon')
              .replaceAll('_', '-');
          expect(await File(web).readAsBytes(), orderedEquals(bytes));
          final data = await rootBundle.load(ico);
          int word(int offset) => data.getUint16(offset, Endian.little);
          int dword(int offset) => data.getUint32(offset, Endian.little);
          expect(word(2), 1);
          const sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256];
          expect(word(4), sizes.length);
          for (final (i, size) in sizes.indexed) {
            final entry = 6 + 16 * i;
            final start = dword(entry + 12);
            final end = start + dword(entry + 8);
            expect(data.getUint8(entry), size % 256);
            expect(data.getUint32(start + 16), size);
            expect(data.getUint32(start + 20), size);
            if (size == 256) {
              expect(
                Uint8List.sublistView(data, start, end),
                orderedEquals(bytes),
              );
            }
          }
        }
      }
      expect(
        await File('windows/runner/resources/app_icon.ico').readAsBytes(),
        orderedEquals(await File('assets/tray.ico').readAsBytes()),
      );
    },
  );
}
