import 'dart:io';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart';
import '../app_state.dart';
import '../app_info.dart';
import '../models/media_entry.dart';
import '../services/desktop_service.dart';
import 'home_page.dart';
import 'library_page.dart';
import 'player_view.dart';
import 'queue_page.dart';
import 'settings_page.dart';
import 'performance_page.dart';
import 'brand_icon.dart';
import 'audio_only_toggle.dart';
import 'blur_toggle.dart';
import 'widgets.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.app, required this.desktop});
  final AppState app;
  final DesktopService desktop;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int index = 0;
  int settingsVisit = 0;
  void go(int value) => setState(() {
    index = value;
    if (value == 5) settingsVisit = 0;
  });
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.app,
    builder: (context, _) {
      final app = widget.app;
      final colors = Theme.of(context).colorScheme;
      final body = switch (index) {
        0 => HomePage(app: app, go: go),
        1 => LibraryPage(
          key: const ValueKey('wallpaper'),
          app: app,
          source: MediaSource.wallpaper,
          openPlayer: () => go(3),
        ),
        2 => QueuePage(app: app),
        3 => Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: PlayerView(playback: app.playback, fill: true)),
            ],
          ),
        ),
        4 => LibraryPage(
          key: const ValueKey('local'),
          app: app,
          source: MediaSource.local,
          openPlayer: () => go(3),
        ),
        6 => PerformancePage(app: app),
        _ => SettingsPage(
          key: ValueKey(settingsVisit),
          app: app,
          showAbout: settingsVisit > 0,
        ),
      };
      const controlHeight = 30.0;
      const captionWidth = 46.0;
      final brightness = Theme.of(context).brightness;
      final titleBar = SizedBox(
        height: 38,
        child: Row(
          children: [
            Expanded(
              child: DragToMoveArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: ListenableBuilder(
                    listenable: app.playback,
                    builder: (context, _) => Container(
                      key: index == 3 ? const ValueKey('player-toolbar') : null,
                      height: controlHeight,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: index != 3
                          ? null
                          : BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: colors.outlineVariant),
                            ),
                      child: MediaTitle(
                        hasMedia: index == 3 && app.playback.current != null,
                        child: Text(
                          index == 3
                              ? (app.playback.current?.title ?? '选择视频开始播放')
                              : '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 8),
              child: ListenableBuilder(
                listenable: app.playback,
                builder: (context, _) => AudioOnlyToggle(
                  key: const ValueKey('global-audio-toggle'),
                  label: '纯音频',
                  selected: app.playback.audioOnly,
                  onSelected: app.playback.setAudioOnly,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: BlurToggle(app: app),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 4, left: 6),
              child: SizedBox(
                height: controlHeight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: captionWidth,
                      child: IconButton(
                        key: const ValueKey('tray-caption'),
                        tooltip: '收起到托盘',
                        iconSize: 18,
                        style: _trayButtonStyle(brightness),
                        onPressed: widget.desktop.hide,
                        icon: const Icon(Icons.expand_more_rounded),
                      ),
                    ),
                    SizedBox(
                      width: captionWidth * 3,
                      child: WindowCaption(
                        brightness: brightness,
                        backgroundColor: Colors.transparent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
      final shell = Scaffold(
        body: Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: 88,
                    child: Column(
                      children: [
                        const SizedBox(height: 20),
                        BrandIcon(
                          playback: app.playback,
                          palette: app.iconPalette,
                          size: 32,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'PaperPlay',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.topCenter,
                            child: SizedBox(
                              width: 88,
                              child: IntrinsicHeight(
                                child: NavigationRail(
                                  selectedIndex: index,
                                  onDestinationSelected: go,
                                  minWidth: 88,
                                  groupAlignment: -1,
                                  labelType: NavigationRailLabelType.all,
                                  destinations: const [
                                    NavigationRailDestination(
                                      icon: Icon(Icons.grid_view_rounded),
                                      label: Text('概览'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(Icons.wallpaper_rounded),
                                      label: Text('订阅库'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(Icons.queue_music_rounded),
                                      label: Text('播放队列'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(
                                        Icons.play_circle_outline_rounded,
                                      ),
                                      label: Text('播放器'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(Icons.video_library_outlined),
                                      label: Text('本地媒体'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(Icons.tune_rounded),
                                      label: Text('设置'),
                                    ),
                                    NavigationRailDestination(
                                      icon: Icon(Icons.speed_rounded),
                                      label: Text('性能'),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: OutlinedButton(
                            key: const ValueKey('sidebar-version'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(72, 32),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () {
                              setState(() {
                                index = 5;
                                settingsVisit++;
                              });
                              app.updates.check();
                            },
                            child: const Text(
                              appVersion,
                              maxLines: 1,
                              softWrap: false,
                              style: TextStyle(fontSize: 11),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  VerticalDivider(
                    indent: 38,
                    width: 1,
                    color: colors.outlineVariant.withValues(alpha: 0.4),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        titleBar,
                        if (app.busy)
                          const LinearProgressIndicator(minHeight: 2),
                        if (app.message != null)
                          Container(
                            margin: const EdgeInsets.fromLTRB(28, 8, 28, 0),
                            padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
                            decoration: BoxDecoration(
                              color: colors.secondaryContainer.withValues(
                                alpha: 0.5,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_outline_rounded,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    app.message!,
                                    style: const TextStyle(fontSize: 12),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  tooltip: '关闭提示',
                                  onPressed: app.dismissMessage,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        Expanded(child: body),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            PlaybackBar(app: app, openPlayer: () => go(3)),
          ],
        ),
      );
      if (!Platform.isLinux) return shell;
      return VirtualWindowFrame(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Linux's GL backend renders through Flutter texture callbacks.
            // Pages without PlayerView still need a live render target for mpv.
            // Keep one pixel behind the opaque Linux shell, never offstage.
            if (index != 0 && index != 3)
              Positioned(
                left: 8,
                top: 8,
                width: 1,
                height: 1,
                child: ValueListenableBuilder(
                  valueListenable: app.playback.video.notifier,
                  builder: (context, controller, _) => controller == null
                      ? const SizedBox.shrink()
                      : ValueListenableBuilder<int?>(
                          valueListenable: controller.id,
                          builder: (context, id, _) => id == null
                              ? const SizedBox.shrink()
                              : Texture(textureId: id),
                        ),
                ),
              ),
            // Conceal the render target even when the shell is translucent.
            if (index != 0 && index != 3)
              Positioned(
                left: 8,
                top: 8,
                width: 1,
                height: 1,
                child: ColoredBox(color: colors.surface),
              ),
            shell,
          ],
        ),
      );
    },
  );
}

// WindowCaptionButton always paints a built-in window glyph. Use the same
// rectangular hover and pressed colors for our custom tray chevron.
ButtonStyle _trayButtonStyle(Brightness brightness) => ButtonStyle(
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
  shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
  splashFactory: NoSplash.splashFactory,
  overlayColor: WidgetStateProperty.resolveWith((states) {
    final pressed = states.contains(WidgetState.pressed);
    return brightness == Brightness.dark
        ? Colors.white.withValues(alpha: pressed ? 0.0419 : 0.0605)
        : Colors.black.withValues(alpha: pressed ? 0.0241 : 0.0373);
  }),
);
