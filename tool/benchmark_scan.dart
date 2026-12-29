import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:paperplay/services/steam_scanner.dart';
import 'package:paperplay/models/media_entry.dart';
import 'package:path/path.dart' as p;

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    throw ArgumentError(
      'Provide the release library path and optional Workshop roots',
    );
  }
  final library = File(args.first).absolute.path;
  final roots = args.skip(1).toList();
  Directory? fixture;
  try {
    if (roots.isEmpty) {
      fixture = await Directory.systemTemp.createTemp('paperplay-scan-bench-');
      roots.add(fixture.path);
      for (var i = 0; i < 600; i++) {
        final dir = Directory(p.join(fixture.path, '$i'))..createSync();
        File(p.join(dir.path, 'project.json')).writeAsStringSync(
          '\uFEFF${jsonEncode({
            'type': i % 10 == 0 ? 'scene' : 'video',
            'file': 'clip.mp4',
            'title': '项目 $i',
            'preview': '预览.png',
            'tags': ['sky', 'sea'],
          })}',
        );
        File(p.join(dir.path, 'clip.mp4')).createSync();
        File(p.join(dir.path, '预览.png')).createSync();
      }
    }
    final results = <String, List<double>>{'dart': [], 'sync': [], 'rust': []};
    String? expected;
    for (var round = 0; round < 12; round++) {
      final order = [
        ['dart', 'sync', 'rust'],
        ['rust', 'dart', 'sync'],
        ['sync', 'rust', 'dart'],
      ][round % 3];
      for (final variant in order) {
        final clock = Stopwatch()..start();
        final scan = await run(roots, library, variant);
        clock.stop();
        final items =
            scan.items.map((item) => jsonEncode(item.toJson())).toList()
              ..sort();
        final snapshot = jsonEncode([
          items,
          scan.roots,
          scan.skipped,
          scan.warnings..sort(),
        ]);
        expected ??= snapshot;
        if (expected != snapshot || items.isEmpty) {
          throw StateError('Inconsistent or empty scan in $variant');
        }
        if (round == 0) {
          stdout.writeln(
            '$variant items=${items.length} skipped=${scan.skipped} warnings=${scan.warnings.length}',
          );
        }
        if (round >= 2) results[variant]!.add(clock.elapsedMicroseconds / 1000);
      }
    }
    for (final entry in results.entries) {
      final ms = entry.value..sort();
      stdout.writeln(
        '${entry.key} ms median=${(ms[4] + ms[5]) / 2} min=${ms.first} max=${ms.last}',
      );
    }
  } finally {
    await fixture?.delete(recursive: true);
  }
}

Future<ScanResult> run(List<String> roots, String library, String variant) =>
    Isolate.run(() async {
      if (variant == 'dart') return SteamScanner.scanRoots(roots);
      if (variant == 'sync') return scanSync(roots);
      return SteamScanner.scanNative(roots, library) ??
          (throw StateError('Rust requested fallback'));
    });

// Synchronous Dart control. Runs in its own isolate just like the Rust code.
ScanResult scanSync(List<String> roots) {
  final items = <String, MediaEntry>{};
  final warnings = <String>[];
  final scanned = <String>[];
  var skipped = 0;
  for (final root in roots) {
    try {
      for (final dir in Directory(root).listSync(followLinks: false)) {
        if (dir is! Directory) continue;
        final project = File(p.join(dir.path, 'project.json'));
        if (!project.existsSync()) {
          skipped++;
          continue;
        }
        try {
          final decoded = jsonDecode(
            (project.readAsStringSync()).replaceFirst('\uFEFF', ''),
          );
          if (decoded is! Map) {
            throw const FormatException('project.json 不是对象');
          }
          if ('${decoded['type']}'.toLowerCase() != 'video') {
            skipped++;
            continue;
          }
          final path = _safeFileSync(dir.path, decoded['file']);
          if (path == null || !videoExtensions.contains(extension(path))) {
            warnings.add('${p.basename(dir.path)}：视频文件缺失或路径无效');
            continue;
          }
          final stat = File(path).statSync();
          final preview = _safeFileSync(dir.path, decoded['preview']);
          final title =
              '${decoded['title'] ?? p.basenameWithoutExtension(path)}';
          final item = MediaEntry(
            path: path,
            title: title,
            source: MediaSource.wallpaper,
            preview: preview,
            workshopId: p.basename(dir.path),
            tags: decoded['tags'] is List
                ? (decoded['tags'] as List).map((e) => '$e').toList()
                : [],
            bytes: stat.size,
            modified: stat.modified.millisecondsSinceEpoch,
          );
          items[item.id] = item;
        } catch (e) {
          warnings.add('${p.basename(dir.path)}：$e');
        }
      }
      scanned.add(root);
    } on FileSystemException catch (e) {
      warnings.add('$root：${e.message}');
    }
  }
  final sorted = items.values.toList()
    ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  return ScanResult(sorted, scanned, warnings, skipped);
}

String? _safeFileSync(String root, dynamic relative) {
  if (relative is! String || relative.isEmpty || p.isAbsolute(relative)) {
    return null;
  }
  final file = File(
    p.normalize(p.join(root, relative.replaceAll('\\', p.separator))),
  );
  if (!p.isWithin(p.normalize(root), file.path) || !file.existsSync()) {
    return null;
  }
  final resolvedRoot = Directory(root).resolveSymbolicLinksSync();
  final resolvedFile = file.resolveSymbolicLinksSync();
  return p.isWithin(resolvedRoot.toLowerCase(), resolvedFile.toLowerCase())
      ? file.path
      : null;
}
