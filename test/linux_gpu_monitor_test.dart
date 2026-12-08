import 'package:flutter_test/flutter_test.dart';
import 'package:paperplay/services/linux_gpu_monitor.dart';

void main() {
  String client(
    int id,
    int ns, {
    String pci = '0000:00:02.0',
    int capacity = 1,
  }) =>
      'drm-driver: i915\ndrm-pdev: $pci\ndrm-client-id: $id\ndrm-engine-render: $ns ns\ndrm-engine-capacity-render: $capacity';
  test(
    'DRM counters deduplicate FDs, sum clients, normalize engines and reject resets',
    () {
      final gpu = DrmGpuCounters();
      expect(gpu.sample([client(1, 0), client(1, 0), client(2, 0)], 0), 0);
      expect(
        gpu.sample([
          client(1, 500000000),
          client(1, 500000000),
          client(2, 250000000),
        ], 1),
        75,
      );
      expect(gpu.sample([client(1, 400000000)], 2), 0);
      expect(gpu.sample([client(1, 600000000)], 3), 10);
      expect(gpu.sample([client(1, 1600000000, capacity: 2)], 4), 50);
      expect(gpu.sample([client(1, 9000000000)], 10, reset: true), 0);
      expect(gpu.sample(['pos: 0'], 11), isNull);
    },
  );
  test('Xe GPU cycles and separate AMD/NVIDIA devices are not merged', () {
    final gpu = DrmGpuCounters();
    String cycles(int busy, int total) =>
        'drm-driver: xe\ndrm-pdev: xe\ndrm-client-id: 1\ndrm-cycles-render: $busy\ndrm-total-cycles-render: $total';
    gpu.sample([cycles(0, 100), client(1, 0, pci: 'amd')], 1);
    expect(
      gpu.sample([cycles(20, 200), client(1, 600000000, pci: 'amd')], 2),
      60,
    );
  });
}
