import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/services/gpu_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'GPU policy reports restart requirement and preserves selection on failure',
    () async {
      final service = GpuPreferences();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(GpuPreferences.channel, (call) async {
        if (call.arguments == 'amd') {
          throw PlatformException(code: 'unavailable', message: '未检测到对应显卡');
        }
        return {'requested': call.arguments ?? 'auto', 'active': 'auto'};
      });
      addTearDown(() {
        service.dispose();
        messenger.setMockMethodCallHandler(GpuPreferences.channel, null);
      });
      await service.initialize();
      expect(service.needsRestart, false);
      await service.select('discrete');
      expect(service.needsRestart, true);
      await service.select('amd');
      expect(service.requested, 'discrete');
      expect(service.error, contains('未检测到'));
    },
  );
}
