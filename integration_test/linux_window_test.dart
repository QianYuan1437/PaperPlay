import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:window_manager/window_manager.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets(
    'Linux appearance changes preserve visibility and resizable content',
    (tester) async {
      if (!Platform.isLinux) return;
      await tester.pumpWidget(
        const MaterialApp(
          home: VirtualWindowFrame(child: Scaffold(body: Text('PaperPlay'))),
        ),
      );
      await windowManager.ensureInitialized();
      await windowManager.show();
      const channel = MethodChannel('paperplay/metrics');
      for (final transparent in [true, false, true]) {
        await channel.invokeMethod<void>('setAppearance', transparent);
        expect(await windowManager.isVisible(), isTrue);
      }
      for (final size in [Size(900, 620), Size(1050, 720)]) {
        await windowManager.setSize(size);
        var actual = await windowManager.getSize();
        final watch = Stopwatch()..start();
        while (((actual.width - size.width).abs() +
                    (actual.height - size.height).abs()) >
                2 &&
            watch.elapsed < const Duration(seconds: 3)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump();
          actual = await windowManager.getSize();
        }
        expect(actual.width, closeTo(size.width, 2));
        expect(actual.height, closeTo(size.height, 2));
      }
      await channel.invokeMethod<void>('setAppearance', false);
    },
  );
}
