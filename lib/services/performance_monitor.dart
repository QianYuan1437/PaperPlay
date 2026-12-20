import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'linux_gpu_monitor.dart';

class ProcessCounters {
  const ProcessCounters(
    this.seconds,
    this.cpuTicks,
    this.processors,
    this.workingSet,
    this.privateBytes,
    this.ioBytes, {
    this.gpu,
    this.gpuDeviceWide = false,
  });
  factory ProcessCounters.fromMap(Map<dynamic, dynamic> data) =>
      ProcessCounters(
        (data['seconds'] as num).toDouble(),
        data['cpuTicks'] as int,
        data['processors'] as int,
        data['workingSet'] as int,
        data['privateBytes'] as int,
        data['ioBytes'] as int,
        gpu: (data['gpu'] as num?)?.toDouble(),
      );
  final double seconds;
  final double? gpu;
  final bool gpuDeviceWide;
  final int cpuTicks, processors, workingSet, privateBytes, ioBytes;
}

class ResourceSample {
  const ResourceSample(
    this.cpu,
    this.memoryMiB,
    this.privateMiB,
    this.ioMiB, {
    this.gpu,
    this.gpuDeviceWide = false,
  });
  factory ResourceSample.between(ProcessCounters before, ProcessCounters now) {
    final elapsed = now.seconds - before.seconds;
    return ResourceSample(
      elapsed <= 0
          ? 0
          : ((now.cpuTicks - before.cpuTicks) /
                    1e7 /
                    elapsed /
                    math.max(1, now.processors) *
                    100)
                .clamp(0, 100),
      now.workingSet / 1048576,
      now.privateBytes / 1048576,
      elapsed <= 0
          ? 0
          : math.max(0, now.ioBytes - before.ioBytes) / elapsed / 1048576,
      gpu: now.gpu?.isFinite == true ? now.gpu!.clamp(0, 100) : null,
      gpuDeviceWide: now.gpuDeviceWide,
    );
  }
  final double cpu, memoryMiB, privateMiB, ioMiB;
  final double? gpu;
  final bool gpuDeviceWide;
}

/// A session-wide sampler controlled by the persisted statistics setting.
/// Counters use monotonic native time; a paused interval never becomes a spike.
class PerformanceMonitor extends ChangeNotifier {
  PerformanceMonitor({Future<ProcessCounters> Function()? read}) : _read = read;
  static const channel = MethodChannel('paperplay/metrics');
  static final _clock = Stopwatch()..start();
  static final _gpu = LinuxGpuMonitor();
  static final _linuxTicks = Process.run('getconf', [
    'CLK_TCK',
  ]).then((result) => int.parse('${result.stdout}'.trim()));
  static Future<ProcessCounters> readNative({bool reset = false}) async {
    if (Platform.isLinux) {
      final stat = await File('/proc/self/stat').readAsString();
      final seconds = _clock.elapsedMicroseconds / 1e6;
      final fields = stat.substring(stat.lastIndexOf(')') + 2).split(' ');
      final io = await File('/proc/self/io').readAsLines();
      var bytes = 0;
      for (final line in io) {
        if (line.startsWith('read_bytes:') || line.startsWith('write_bytes:')) {
          bytes += int.parse(line.split(':').last.trim());
        }
      }
      final status = await File('/proc/self/status').readAsString();
      final anon = RegExp(r'RssAnon:\s+(\d+)').firstMatch(status);
      final privateBytes = anon == null ? 0 : int.parse(anon[1]!) * 1024;
      final cpu = int.parse(fields[11]) + int.parse(fields[12]);
      final gpu = await _gpu.sample(
        _clock.elapsedMicroseconds / 1e6,
        reset: reset,
      );
      return ProcessCounters(
        seconds,
        (cpu * 1e7 / await _linuxTicks).round(),
        Platform.numberOfProcessors,
        ProcessInfo.currentRss,
        privateBytes,
        bytes,
        gpu: gpu.value,
        gpuDeviceWide: gpu.deviceWide,
      );
    }
    return ProcessCounters.fromMap(
      (await channel.invokeMapMethod<dynamic, dynamic>('sample', reset))!,
    );
  }

  final Future<ProcessCounters> Function()? _read;
  final List<ResourceSample> samples = [];
  Timer? _timer;
  ProcessCounters? _previous;
  int _generation = 0;
  bool _reading = false;
  bool _active = false;
  int _interval = 2;
  String? error;
  void configure({required bool active, required int interval}) {
    if (_active == active && _interval == interval) return;
    _active = active;
    _interval = interval;
    _generation++;
    _timer?.cancel();
    _previous = null;
    samples.clear();
    error = null;
    if (active) {
      unawaited(sample());
      _timer = Timer.periodic(Duration(seconds: interval), (_) => sample());
    }
  }

  Future<void> sample() async {
    if (!_active || _reading) return;
    _reading = true;
    final generation = _generation;
    try {
      final now = await (_read?.call() ?? readNative(reset: _previous == null));
      if (generation != _generation) return;
      error = null;
      if (_previous != null) {
        samples.add(ResourceSample.between(_previous!, now));
        if (samples.length > 60) samples.removeAt(0);
      }
      _previous = now;
      notifyListeners();
    } catch (_) {
      if (generation != _generation) return;
      error = '暂时无法读取进程统计';
      _previous = null;
      notifyListeners();
    } finally {
      _reading = false;
      // A reconfiguration during an in-flight read skipped its initial
      // sample. Take the new baseline now, without overlapping native calls.
      if (_active && generation != _generation) unawaited(sample());
    }
  }

  @override
  void dispose() {
    _active = false;
    _generation++;
    _timer?.cancel();
    super.dispose();
  }
}
