import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/ui/widgets.dart';

void main() {
  testWidgets(
    'scroll edges fade alpha rather than painting a background strip',
    (tester) async {
      final key = GlobalKey();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: const SizedBox(
                width: 100,
                height: 100,
                child: ScrollEdgeFade(child: ColoredBox(color: Colors.red)),
              ),
            ),
          ),
        ),
      );
      final bytes = await tester.runAsync(() async {
        final image =
            await (key.currentContext!.findRenderObject()
                    as RenderRepaintBoundary)
                .toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!;
      });
      int alpha(int row) => bytes!.getUint8((row * 100 + 50) * 4 + 3);
      expect(alpha(0), lessThan(30));
      expect(alpha(5), greaterThan(alpha(0)));
      expect(alpha(5), lessThan(alpha(50)));
      expect(alpha(50), 255);
      expect(alpha(99), lessThan(30));
    },
  );
}
