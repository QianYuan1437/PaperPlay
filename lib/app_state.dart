import 'dart:async';
import 'dart:isolate';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:flutter/material.dart';
import 'models/media_entry.dart';
import 'models/icon_palette.dart';
import 'models/queue_order.dart';
import 'models/video_loading.dart';
import 'models/library_sort.dart';
import 'services/library_store.dart';
import 'services/update_service.dart';
import 'services/playback_controller.dart';
import 'services/performance_monitor.dart';
import 'services/gpu_preferences.dart';
import 'services/steam_scanner.dart';
import 'ui/theme.dart';

class AppState extends ChangeNotifier {
  AppState(
    this.store,
    this.playback, {
    SteamScanner? scanner,
    UpdateService? updates,
    PerformanceMonitor? performance,
  }) : scanner = scanner ?? SteamScanner(),
       updates = updates ?? UpdateService(),
       performance = performance ?? PerformanceMonitor() {
    playback.onPersist = persist;
  }
  final UpdateService updates;
  final PerformanceMonitor performance;
  final gpu = GpuPreferences();
  bool performanceEnabled = true;
  bool _initialized = false;
  final LibraryStore store;
  final PlaybackController playback;
  final SteamScanner scanner;
  List<MediaEntry> subscriptions = [];
  List<MediaEntry> local = [];
  List<String> manualRoots = [];
  List<String> localRoots = [];
  final Set<String> localFiles = {};
  static const currentMetadataVersion = 2;
  int localMetadataVersion = 0;
  String subscriptionSort = 'recent';
  String localSort = 'recent';
  List<String> detectedRoots = [];
  final Set<String> favorites = {};
  final List<SavedPlaylist> playlists = [];
  ThemeMode themeMode = ThemeMode.system;
  int accent = kDefaultAccent;
  IconPalette iconPalette = IconPalette.wave;
  bool closeToTray = true;
  bool privacyMode = false;
  bool autoScan = true;
  bool blurPreviews = false;
  bool blurTitles = false;
  bool get titlesHidden => blurPreviews && blurTitles;
  bool suspendVideoInBackground = true;
  bool releasePreviewCache = true;
  bool reduceMotion = false;
  int previewCacheMiB = 64;
  int sampleSeconds = 2;
  String windowEffect = 'solid';
  double surfaceOpacity = 0.82;
  bool translucentWindow = false;
  String? appearanceMessage;
  final ValueNotifier<bool> windowVisible = ValueNotifier(true);
  bool busy = false;
  String? message;
  List<String> warnings = [];
  DateTime? lastScan;
  double restoredVolume = 70;

  Future<void> initialize() async {
    final data = await store.load();
    message = store.recoveryMessage;
    try {
      List<MediaEntry> entries(String key) => (data[key] as List? ?? [])
          .map((e) => MediaEntry.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
      subscriptions = entries('subscriptions');
      local = entries('local');
      manualRoots = (data['manualRoots'] as List? ?? []).cast<String>();
      localRoots = (data['localRoots'] as List? ?? []).cast<String>();
      localFiles.addAll(
        (data['localFiles'] as List? ?? local.map((e) => e.path).toList())
            .cast<String>()
            .map(pathKey),
      );
      localMetadataVersion = data['localMetadataVersion'] as int? ?? 0;
      subscriptionSort =
          librarySortOptions.containsKey(data['subscriptionSort'])
          ? data['subscriptionSort'] as String
          : 'recent';
      localSort = librarySortOptions.containsKey(data['localSort'])
          ? data['localSort'] as String
          : 'recent';
      playback.progress.restore(data);
      favorites.addAll((data['favorites'] as List? ?? []).cast<String>());
      playlists.addAll(
        (data['playlists'] as List? ?? []).map(
          (e) => SavedPlaylist.fromJson(Map<String, dynamic>.from(e as Map)),
        ),
      );
      iconPalette = IconPalette.restore(data['iconPalette']);
      accent = data['accent'] as int? ?? kDefaultAccent;
      themeMode = ThemeMode.values.byName(data['theme'] as String? ?? 'system');
      closeToTray = data['closeToTray'] as bool? ?? true;
      privacyMode = data['privacyMode'] as bool? ?? false;
      autoScan = data['autoScan'] as bool? ?? true;
      blurPreviews = data['blurPreviews'] as bool? ?? false;
      blurTitles = data['blurTitles'] as bool? ?? false;
      suspendVideoInBackground =
          data['suspendVideoInBackground'] as bool? ?? true;
      releasePreviewCache = data['releasePreviewCache'] as bool? ?? true;
      reduceMotion = data['reduceMotion'] as bool? ?? false;
      performanceEnabled = data['performanceEnabled'] as bool? ?? true;
      final cache = data['previewCacheMiB'];
      previewCacheMiB = [32, 64, 128].contains(cache) ? cache as int : 64;
      final interval = data['sampleSeconds'];
      sampleSeconds = [1, 2, 5].contains(interval) ? interval as int : 2;
      final effect = data['windowEffect'];
      windowEffect =
          ['solid', 'transparent', 'acrylic', 'mica'].contains(effect)
          ? effect as String
          : 'solid';
      surfaceOpacity = (data['surfaceOpacity'] as num? ?? 0.82)
          .toDouble()
          .clamp(0.55, 1);
      PaintingBinding.instance.imageCache.maximumSizeBytes =
          previewCacheMiB * 1048576;
      lastScan = DateTime.tryParse(data['lastScan'] as String? ?? '');
      playback.queue.addAll(entries('queue'));
      playback.index = (data['queueIndex'] as int? ?? 0).clamp(
        0,
        playback.queue.isEmpty ? 0 : playback.queue.length - 1,
      );
      playback.mode = PlayMode.values.byName(
        data['playMode'] as String? ?? 'repeatAll',
      );
      playback.audioOnly = data['audioOnly'] as bool? ?? false;
      playback.fastAudioSwitch = data['fastAudioSwitch'] as bool? ?? true;
      playback.audioIdleOptimization =
          data['audioIdleOptimization'] as bool? ?? true;
      playback.loadingMode = data['videoLoading'] == 'disk'
          ? VideoLoading.disk
          : VideoLoading.memory;
      final videoCache = data['videoCacheMiB'];
      playback.videoCacheMiB =
          videoCache is int && videoCacheOptions.containsKey(videoCache)
          ? videoCache
          : 256;
      restoredVolume = (data['volume'] as num? ?? 70).toDouble().clamp(0, 100);
      // Older versions could persist a queue after removing its subscription.
      // Check these orphans even if automatic Steam scanning is disabled.
      final missing = <String>{};
      final cached = {for (final e in subscriptions) e.id: e};
      for (final item in playback.queue) {
        if (item.source != MediaSource.wallpaper ||
            cached.containsKey(item.id) ||
            missing.contains(item.id)) {
          continue;
        }
        final root = p.split(item.id);
        final workshop = root.lastIndexOf('431960');
        if (workshop >= 0 &&
            await Directory(p.joinAll(root.take(workshop + 1))).exists() &&
            !await File(item.path).exists()) {
          missing.add(item.id);
        }
      }
      await _syncMedia(MediaSource.wallpaper, cached, missing);
      await _syncMedia(MediaSource.local, {for (final e in local) e.id: e});
      if (missing.isNotEmpty) {
        // Native volume is initialized only after the first frame. Migrate
        // just the queue so the player's initial volume cannot overwrite it.
        await store.save({
          ...data,
          'queue': playback.queue.map((e) => e.toJson()).toList(),
          'queueIndex': playback.index,
        });
      }
    } catch (e) {
      message = '部分设置无法恢复：$e';
    }
    _initialized = true;
    _configurePerformance();
    notifyListeners();
  }

  // VideoController initializes after the first Flutter frame. Never await a
  // native player operation before runApp/pumpWidget: that deadlocks startup.
  Future<void> initializePlayback() => playback.setVolume(restoredVolume);

  Map<String, dynamic> snapshot() => {
    'subscriptions': subscriptions.map((e) => e.toJson()).toList(),
    'local': local.map((e) => e.toJson()).toList(),
    'manualRoots': manualRoots,
    'localRoots': localRoots,
    'localFiles': localFiles.toList(),
    'localMetadataVersion': localMetadataVersion,
    'subscriptionSort': subscriptionSort,
    'localSort': localSort,
    'rememberProgress': playback.progress.enabled,
    'playbackPositions': Map<String, int>.of(playback.progress.positions),
    'favorites': favorites.toList(),
    'playlists': playlists.map((e) => e.toJson()).toList(),
    'accent': accent,
    'iconPalette': iconPalette.name,
    'theme': themeMode.name,
    'closeToTray': closeToTray,
    'privacyMode': privacyMode,
    'autoScan': autoScan,
    'blurPreviews': blurPreviews,
    'blurTitles': blurTitles,
    'suspendVideoInBackground': suspendVideoInBackground,
    'releasePreviewCache': releasePreviewCache,
    'reduceMotion': reduceMotion,
    'previewCacheMiB': previewCacheMiB,
    'sampleSeconds': sampleSeconds,
    'performanceEnabled': performanceEnabled,
    'windowEffect': windowEffect,
    'surfaceOpacity': surfaceOpacity,
    'lastScan': lastScan?.toIso8601String(),
    'queue': playback.queue.map((e) => e.toJson()).toList(),
    'queueIndex': playback.index,
    'playMode': playback.mode.name,
    'audioOnly': playback.audioOnly,
    'fastAudioSwitch': playback.fastAudioSwitch,
    'audioIdleOptimization': playback.audioIdleOptimization,
    'videoLoading': playback.loadingMode.name,
    'videoCacheMiB': playback.videoCacheMiB,
    'volume': playback.player.state.volume,
  };
  void persist() {
    unawaited(save());
  }

  Future<void> save() async {
    try {
      await store.save(snapshot());
    } catch (e) {
      message = '保存失败，请检查数据目录权限：$e';
      notifyListeners();
    }
  }

  void changed() {
    _configurePerformance();
    notifyListeners();
    persist();
  }

  void _configurePerformance() {
    if (_initialized) {
      performance.configure(
        active: performanceEnabled,
        interval: sampleSeconds,
      );
    }
  }

  void stopPerformance() {
    _initialized = false;
    performance.configure(active: false, interval: sampleSeconds);
  }

  void appearanceApplied({required bool translucent, String? message}) {
    if (translucentWindow == translucent && appearanceMessage == message) {
      return;
    }
    translucentWindow = translucent;
    appearanceMessage = message;
    notifyListeners();
  }

  void previewOpacityChanged(double value) {
    surfaceOpacity = value;
    notifyListeners();
  }

  @override
  void dispose() {
    gpu.dispose();
    performance.dispose();
    windowVisible.dispose();
    super.dispose();
  }

  void dismissMessage() {
    message = null;
    notifyListeners();
  }

  void favorite(MediaEntry entry) {
    if (!favorites.add(entry.id)) favorites.remove(entry.id);
    changed();
  }

  Future<void> _syncMedia(
    MediaSource source,
    Map<String, MediaEntry> entries, [
    Set<String> missing = const {},
  ]) async {
    if (playback.queue.any((e) => e.source == source)) {
      await playback.syncLibrary(source, entries, missing);
    }
    // Keep user-created playlists intact and refresh their embedded metadata.
    for (final list in playlists) {
      list.items = [
        for (final item in list.items)
          if (item.source == source) entries[item.id] ?? item else item,
      ];
    }
  }

  Future<void> scan() async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      detectedRoots = await scanner.discoverRoots(manualRoots);
      if (detectedRoots.isEmpty) {
        message = '没有找到订阅目录。请在设置中添加 Steam 库或 431960 文件夹';
        return;
      }
      final result = await scanner.scan(detectedRoots);
      warnings = result.warnings;
      // Only a successful enumeration can confirm an unsubscribe. Include
      // queue-only entries left behind by earlier versions of PaperPlay.
      final roots = result.roots.map(pathKey).toList();
      final found = {for (final e in result.items) e.id: e};
      final missing = <String>{};
      final candidates = {
        for (final e in [...subscriptions, ...playback.queue])
          if (e.source == MediaSource.wallpaper && !found.containsKey(e.id))
            e.id: e,
      };
      for (final e in candidates.values) {
        if (roots.any((root) => p.isWithin(root, e.id)) &&
            !await File(e.path).exists()) {
          missing.add(e.id);
        }
      }
      final byId = {
        for (final e in subscriptions)
          if (!missing.contains(e.id)) e.id: e,
        ...found,
      };
      subscriptions = byId.values.toList();
      await _syncMedia(MediaSource.wallpaper, byId, missing);
      lastScan = DateTime.now();
      message =
          '发现 ${result.items.length} 个视频 · 跳过 ${result.skipped} 个非视频项目'
          '${warnings.isEmpty ? '' : ' · ${warnings.length} 项异常（设置中查看）'}';
      persist();
    } catch (e) {
      message = '扫描失败：$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> import(List<String> paths, {bool trackSources = true}) async {
    if (busy || paths.isEmpty) return;
    busy = true;
    notifyListeners();
    try {
      final cache = p.join(store.file.parent.path, 'covers');
      final result = await Isolate.run(
        () => SteamScanner.importLocal(paths, coverDirectory: cache),
      );
      for (final path in paths) {
        if (!trackSources) continue;
        if (await Directory(path).exists() &&
            !localRoots.any((root) => pathKey(root) == pathKey(path))) {
          localRoots.add(p.normalize(p.absolute(path)));
        } else if (await File(path).exists()) {
          localFiles.add(pathKey(path));
        }
      }
      final byId = {for (final e in local) e.id: e};
      for (final item in result.items) {
        byId[item.id] = item;
      }
      local = byId.values.toList();
      await _syncMedia(MediaSource.local, byId);
      warnings = result.warnings;
      message =
          '已导入 ${result.items.length} 个媒体文件${warnings.isEmpty ? '' : '，${warnings.length} 项异常'}';
      persist();
    } catch (e) {
      message = '导入失败：$e';
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  void forget(List<MediaEntry> items) {
    final ids = items.map((e) => e.id).toSet();
    local.removeWhere((e) => ids.contains(e.id));
    subscriptions.removeWhere((e) => ids.contains(e.id));
    favorites.removeAll(ids);
    localFiles.removeAll(ids);
    changed();
  }

  void removeLocalRoot(String root) {
    localRoots.removeWhere((value) => pathKey(value) == pathKey(root));
    final rootKey = pathKey(root);
    final remainingRoots = localRoots.map(pathKey).toList();
    final removed = local
        .where(
          (entry) =>
              p.isWithin(rootKey, entry.id) &&
              !localFiles.contains(entry.id) &&
              !remainingRoots.any((other) => p.isWithin(other, entry.id)),
        )
        .toSet();
    local.removeWhere(removed.contains);
    favorites.removeAll(removed.map((entry) => entry.id));
    changed();
  }

  Future<void> refreshLocalMedia() async {
    if (busy) return;
    final paths = {...localRoots, ...local.map((entry) => entry.path)}.toList();
    if (paths.isNotEmpty) await import(paths, trackSources: false);
    localMetadataVersion = currentMetadataVersion;
    persist();
  }

  void savePlaylist(String name, List<MediaEntry> items) {
    if (name.trim().isEmpty || items.isEmpty) return;
    playlists.add(
      SavedPlaylist(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        name: name.trim(),
        items: List.of(items),
      ),
    );
    changed();
  }
}
