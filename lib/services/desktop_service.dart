import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:tray_manager/tray_manager.dart';
import 'package:window_manager/window_manager.dart';
import '../app_state.dart';
import '../models/icon_palette.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'window_layout.dart';
import 'window_appearance.dart';
import 'performance_monitor.dart';

class DesktopService with WindowListener, TrayListener, WidgetsBindingObserver {
  DesktopService(this.app);
  final AppState app;
  bool trayReady = false;
  bool _quitting = false;
  bool _disposed = false;
  bool? displayedPlaying;
  (bool, IconPalette, String)? _requestedIndicator;
  IconPalette? displayedPalette;
  Future<void> _indicatorUpdates = Future.value();
  final _appearance = WindowAppearance();
  bool? _backgroundVideoRequested;
  bool? _keepDisplayAwake;
  void _syncDisplaySleep() {
    final enabled =
        !_disposed &&
        !_quitting &&
        app.windowVisible.value &&
        app.playback.playing &&
        !app.playback.audioOnly &&
        !app.playback.videoDisabled &&
        app.playback.current != null &&
        !app.playback.current!.isAudio;
    if (_keepDisplayAwake == enabled) return;
    _keepDisplayAwake = enabled;
    unawaited(
      PerformanceMonitor.channel
          .invokeMethod<void>('keepDisplayAwake', enabled)
          .catchError((Object _) {}),
    );
  }

  Future<void> initialize() async {
    PerformanceMonitor.channel.setMethodCallHandler((call) async {
      if (call.method == 'audioDeviceChanged' && !_disposed && !_quitting) {
        await app.playback.pauseForDeviceChange();
      }
    });
    windowManager.addListener(this);
    WidgetsBinding.instance.addObserver(this);
    await windowManager.setPreventClose(true);
    // Keep taskbar hover captions independent of the current media metadata.
    await windowManager.setTitle('PaperPlay');
    try {
      await trayManager.setIcon(
        app.iconPalette.asset(
          playing: app.playback.playing,
          windows: Platform.isWindows,
        ),
      );
      if (Platform.isWindows) {
        await trayManager.setToolTip('PaperPlay · 你的私人影音库');
      }
      trayManager.addListener(this);
      trayReady = true;
    } catch (e) {
      app.message = '托盘初始化失败，将保留任务栏窗口：$e';
    }
    app.addListener(_onSettingsChanged);
    app.playback.addListener(_onPlaybackChanged);
    _onSettingsChanged();
    await _indicatorUpdates;
  }

  void _onSettingsChanged() {
    if (_quitting || _disposed) return;
    PaintingBinding.instance.imageCache.maximumSizeBytes =
        app.previewCacheMiB * 1048576;
    final suspend = !app.windowVisible.value && app.suspendVideoInBackground;
    if (_backgroundVideoRequested != suspend) {
      _backgroundVideoRequested = suspend;
      unawaited(app.playback.setBackgroundVideoSuppressed(suspend));
    }
    unawaited(syncAppearance());
    unawaited(syncPlaybackIndicator());
    _syncDisplaySleep();
  }

  Future<void> syncAppearance() => _appearance.apply(app);

  void _setVisible(bool visible) {
    if (_quitting || _disposed || app.windowVisible.value == visible) return;
    app.windowVisible.value = visible;
    if (!visible && app.releasePreviewCache) {
      PaintingBinding.instance.imageCache.clear();
    }
    _onSettingsChanged();
  }

  @override
  void didChangePlatformBrightness() => _onSettingsChanged();
  @override
  void onWindowMinimize() => _setVisible(false);
  @override
  void onWindowRestore() => _setVisible(true);
  @override
  void onWindowFocus() {
    // GTK activation can show a hidden existing instance directly.
    if (Platform.isLinux) _setVisible(true);
  }

  void _onPlaybackChanged() {
    _syncDisplaySleep();
    unawaited(syncPlaybackIndicator());
  }

  Future<void> syncPlaybackIndicator() {
    if (_quitting || _disposed) return Future.value();
    final playing = app.playback.playing;
    final title = app.privacyMode || app.titlesHidden
        ? ''
        : app.playback.current?.title ?? '你的私人影音库';
    final palette = app.iconPalette;
    final request = (playing, palette, title);
    if (_requestedIndicator == request) return _indicatorUpdates;
    _requestedIndicator = request;
    _indicatorUpdates = _indicatorUpdates
        .then((_) async {
          if (_quitting || _disposed) return;
          if (_requestedIndicator != request) return;
          if (displayedPlaying != playing || displayedPalette != palette) {
            final icon = palette.asset(
              playing: playing,
              windows: Platform.isWindows,
            );
            await windowManager.setIcon(icon);
            if (trayReady) await trayManager.setIcon(icon);
            if (Platform.isWindows && displayedPalette != palette) {
              await PerformanceMonitor.channel.invokeMethod<void>(
                'setIconPalette',
                palette.index,
              );
            }
            displayedPalette = palette;
            displayedPlaying = playing;
          }
          if (!trayReady) return;
          if (Platform.isWindows) {
            await trayManager.setToolTip(
              'PaperPlay · ${playing ? '正在播放' : '已暂停'}'
              '${title.isEmpty || app.privacyMode || app.titlesHidden ? '' : ' · $title'}',
            );
          }
          await trayManager.setContextMenu(
            Menu(
              items: [
                MenuItem(key: 'show', label: '显示 PaperPlay'),
                MenuItem.separator(),
                MenuItem(key: 'toggle', label: playing ? '暂停' : '播放'),
                MenuItem(key: 'previous', label: '上一首'),
                MenuItem(key: 'next', label: '下一首'),
                MenuItem.separator(),
                MenuItem(key: 'quit', label: '退出 PaperPlay'),
              ],
            ),
          );
        })
        .catchError((Object error) {
          _requestedIndicator = null;
          app.message = '状态图标更新失败：$error';
        });
    return _indicatorUpdates;
  }

  Future<void> dispose() async {
    _disposed = true;
    PerformanceMonitor.channel.setMethodCallHandler(null);
    _syncDisplaySleep();
    app.stopPerformance();
    _appearance.disposed = true;
    app.removeListener(_onSettingsChanged);
    WidgetsBinding.instance.removeObserver(this);
    app.playback.removeListener(_onPlaybackChanged);
    windowManager.removeListener(this);
    trayManager.removeListener(this);
    if (_quitting) {
      await _bestEffort(_indicatorUpdates, const Duration(milliseconds: 500));
    } else {
      await _indicatorUpdates;
    }
    if (trayReady) {
      await trayManager.destroy();
      trayReady = false;
    }
  }

  Future<void> show() async {
    if (_quitting || _disposed) return;
    if (await windowManager.isMinimized()) await windowManager.restore();
    await windowManager.show();
    // The Windows plugin uses ShowWindowAsync; wait for the visibility change.
    for (var attempt = 0; attempt < 20; attempt++) {
      if (await windowManager.isVisible()) break;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    await windowManager.focus();
    _setVisible(true);
  }

  Future<void> hide() async {
    if (_quitting || _disposed) return;
    if (trayReady) {
      await windowManager.hide();
    } else {
      await windowManager.minimize();
    }
    _setVisible(false);
  }

  Future<void> _bestEffort(
    Future<void> task, [
    Duration limit = const Duration(seconds: 2),
  ]) async {
    try {
      await task.timeout(limit);
    } catch (_) {
      // A native cleanup failure must not keep the desktop window alive.
    }
  }

  Future<void> quit() async {
    if (_quitting) return;
    _quitting = true;
    await _bestEffort(windowManager.hide());
    await _bestEffort(dispose());
    app.playback.onPersist = null;
    try {
      // Snapshot before disposing the native player; keep disk writes intact.
      final saved = app.save();
      final cleanup = _bestEffort(app.playback.shutdown());
      await saved;
      await app.store.flush();
      await cleanup;
    } finally {
      await windowManager.destroy();
    }
  }

  @override
  void onWindowClose() {
    unawaited(app.closeToTray && trayReady ? hide() : quit());
  }

  @override
  void onTrayIconMouseDown() {
    unawaited(show());
  }

  @override
  void onTrayIconRightMouseDown() {
    if (_quitting || _disposed) return;
    unawaited(trayManager.popUpContextMenu());
  }

  @override
  void onTrayMenuItemClick(MenuItem menuItem) {
    if (_quitting) return;
    switch (menuItem.key) {
      case 'show':
        unawaited(show());
      case 'toggle':
        unawaited(app.playback.toggle());
      case 'previous':
        unawaited(app.playback.previous());
      case 'next':
        unawaited(app.playback.next());
      case 'quit':
        unawaited(quit());
    }
  }

  static Future<WindowOptions> windowOptions() async {
    var area = const Size(1100, 750);
    try {
      final display = await screenRetriever.getPrimaryDisplay();
      area = display.visibleSize ?? display.size;
    } catch (_) {
      // A compact fallback is also safe when display enumeration is unavailable.
    }
    final size = initialWindowSize(area);
    return WindowOptions(
      size: size,
      minimumSize: Size(
        size.width < 800 ? size.width : 800,
        size.height < 560 ? size.height : 560,
      ),
      center: true,
      title: 'PaperPlay',
      titleBarStyle: TitleBarStyle.hidden,
    );
  }
}
