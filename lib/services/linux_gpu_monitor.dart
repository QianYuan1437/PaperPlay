import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/services.dart';

/// Per-client counters, deduplicated across dup()'d DRM descriptors.
class DrmGpuCounters {
  Map<String, Map<String, int>> _previous = {};
  double? _time;
  double? sample(Iterable<String> files, double seconds, {bool reset = false}) {
    if (reset) {
      _previous = {};
      _time = null;
    }
    final clients = <String, Map<String, int>>{};
    final devices = <String, String>{};
    for (final text in files) {
      final fields = <String, String>{};
      for (final line in text.split('\n')) {
        final colon = line.indexOf(':');
        if (colon > 0) {
          fields[line.substring(0, colon)] = line.substring(colon + 1).trim();
        }
      }
      final client = fields['drm-client-id'];
      if (client == null) continue;
      final device = fields['drm-pdev'] ?? fields['drm-driver'] ?? 'gpu';
      final key = '$device/$client';
      devices[key] = device;
      clients.putIfAbsent(
        key,
        () => {
          for (final field in fields.entries)
            if (RegExp(
              r'^drm-(engine|cycles|total-cycles|maxfreq)-',
            ).hasMatch(field.key))
              field.key:
                  int.tryParse(field.value.split(RegExp(r'\s+')).first) ?? 0,
        },
      );
    }
    final engines = <String, double>{};
    final elapsed = _time == null ? 0.0 : seconds - _time!;
    for (final client in clients.entries) {
      final before = _previous[client.key];
      for (final counter in client.value.entries.toList()) {
        final match = RegExp(
          r'^drm-engine-(?!capacity-)(.+)$',
        ).firstMatch(counter.key);
        final cycles = RegExp(r'^drm-cycles-(.+)$').firstMatch(counter.key);
        if (match == null && cycles == null) continue;
        final name = (match ?? cycles)![1]!;
        if (cycles != null && client.value.containsKey('drm-engine-$name')) {
          continue;
        }
        final capacity = math.max(
          1,
          client.value['drm-engine-capacity-$name'] ?? 1,
        );
        var value = 0.0;
        if (before != null && elapsed > 0 && before.containsKey(counter.key)) {
          final previous = before[counter.key]!;
          final delta = math.max(0, counter.value - previous);
          // Drivers may temporarily report a smaller counter. Keep its high water mark.
          client.value[counter.key] = math.max(previous, counter.value);
          final totalKey = 'drm-total-cycles-$name';
          final denominator = match != null
              ? elapsed * 1e9
              : client.value.containsKey(totalKey) &&
                    before.containsKey(totalKey)
              ? (client.value[totalKey]! - before[totalKey]!).toDouble()
              : elapsed * (client.value['drm-maxfreq-$name'] ?? 0) * 1e6;
          if (denominator > 0) value = delta / denominator / capacity * 100;
        }
        final engine = '${devices[client.key]}/$name';
        engines[engine] = (engines[engine] ?? 0) + value;
      }
    }
    _previous = clients;
    _time = seconds;
    return engines.isEmpty
        ? null
        : engines.values.reduce(math.max).clamp(0, 100);
  }
}

class LinuxGpuMonitor {
  final counters = DrmGpuCounters();
  Future<({double? value, bool deviceWide})> sample(
    double seconds, {
    bool reset = false,
  }) async {
    final files = <String>[];
    final nvidia = <int>{};
    final nvidiaDevice = RegExp(r'^/dev/nvidia(\d+)$');
    await for (final entry in Directory(
      '/proc/self/fd',
    ).list(followLinks: false)) {
      if (entry is! Link) continue;
      try {
        final target = await entry.target();
        // Only DRM devices publish engine counters in fdinfo. Reading every
        // file here also pulls in large epoll tables and unrelated media.
        if (target.startsWith('/dev/dri/')) {
          final fd = entry.path.split('/').last;
          files.add(await File('/proc/self/fdinfo/$fd').readAsString());
        } else {
          final match = nvidiaDevice.firstMatch(target);
          if (match != null) nvidia.add(int.parse(match[1]!));
        }
      } on FileSystemException {
        /* A media descriptor may close during sampling. */
      }
    }
    final drm = counters.sample(files, seconds, reset: reset);
    if (nvidia.isEmpty) return (value: drm, deviceWide: false);
    try {
      final result = await const MethodChannel('paperplay/metrics')
          .invokeMapMethod<String, dynamic>('gpuSample', {
            'devices': nvidia.toList(),
            'reset': reset,
          });
      final value = (result?['gpu'] as num?)?.toDouble();
      return (
        value: value == null ? drm : math.max(drm ?? 0, value),
        deviceWide: result?['deviceWide'] == true,
      );
    } on PlatformException {
      return (value: drm, deviceWide: false);
    }
  }
}
