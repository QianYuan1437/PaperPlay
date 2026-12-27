import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show Tracks;
import 'package:media_kit_video/media_kit_video.dart';
import '../app_state.dart';
import '../models/queue_order.dart';
import '../services/playback_controller.dart';
import 'widgets.dart';
import 'volume_control.dart';
import 'playback_timeline.dart';
import 'marquee_title.dart';
import 'video_controls_surface.dart';

const modeLabels = {
  PlayMode.sequential: '顺序播放',
  PlayMode.shuffle: '随机播放',
  PlayMode.repeatOne: '单曲循环',
  PlayMode.repeatAll: '列表循环',
};

class PlayerView extends StatefulWidget {
  const PlayerView({
    super.key,
    required this.playback,
    this.compact = false,
    this.fill = false,
  });
  final PlaybackController playback;
  final bool compact;
  final bool fill;
  @override
  State<PlayerView> createState() => _PlayerViewState();
}

class _PlayerViewState extends State<PlayerView> {
  PlaybackController get playback => widget.playback;
  bool get compact => widget.compact;
  bool get fill => widget.fill;
  bool _holdingAudioCover = false;
  BoxFit _fit = BoxFit.cover;
  BoxFit _previous = BoxFit.cover;

  void _selectFit(BoxFit fit) => setState(() {
    if (fit != BoxFit.fill) _previous = fit;
    _fit = fit;
  });

  @override
  void didUpdateWidget(covariant PlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playback != playback) _holdingAudioCover = false;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) => StreamBuilder<Tracks>(
      stream: playback.player.stream.tracks,
      initialData: playback.player.state.tracks,
      builder: (context, parameters) {
        final item = playback.current;
        final blur = PreviewPrivacy.of(context);
        final tracks = parameters.data ?? playback.player.state.tracks;
        final hasAudio = tracks.audio.any(
          (track) => track.id != 'auto' && track.id != 'no',
        );
        final hasVideo = tracks.video.any(
          (track) => track.id != 'auto' && track.id != 'no',
        );
        final wantsAudio = playback.audioOnly || (item?.isAudio ?? false);
        if (wantsAudio) {
          _holdingAudioCover = true;
        } else if (!playback.opening && playback.videoReady) {
          _holdingAudioCover = false;
        }
        // Hold the audio cover until a fresh native frame has been rendered.
        // Dimensions can still describe a frozen frame from before audio mode.
        final showAudio =
            wantsAudio ||
            _holdingAudioCover ||
            (playback.mediaLoaded &&
                !playback.opening &&
                hasAudio &&
                !hasVideo);
        final restored = !playback.mediaLoaded && !playback.opening;
        final content = item == null
            ? Container(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Center(
                  child: EmptyState(
                    icon: Icons.play_circle_outline_rounded,
                    title: '',
                    description: '',
                    compact: compact,
                  ),
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  if (!item.isAudio)
                    Visibility(
                      // Linux GL renders in Flutter's texture callback. Offstage would
                      // stop that callback and can block mpv while opening a
                      // warm audio-only video. The opaque audio card covers it.
                      visible: !playback.audioOnly || Platform.isLinux,
                      maintainState: true,
                      child: Video(
                        controller: playback.video,
                        fit: _fit,
                        wakelock: false,
                        pauseUponEnteringBackgroundMode: false,
                        resumeUponEnteringForegroundMode: false,
                        controls: NoVideoControls,
                      ),
                    ),
                  if (!showAudio && !playback.videoReady)
                    const IgnorePointer(
                      child: ColoredBox(
                        key: ValueKey('video-transition-cover'),
                        color: Colors.black,
                      ),
                    ),
                  if (!showAudio && blur && !restored)
                    IgnorePointer(
                      child: ClipRect(
                        child: BackdropFilter(
                          filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                          child: const ColoredBox(color: Color(0x18000000)),
                        ),
                      ),
                    ),
                  if (!showAudio && restored)
                    MediaArt(
                      entry: item,
                      radius: 0,
                      fit: _fit,
                      decodeWidth: 1920,
                    ),
                  IgnorePointer(
                    ignoring: !showAudio,
                    child: ExcludeSemantics(
                      excluding: !showAudio,
                      child: AnimatedOpacity(
                        key: const ValueKey('audio-mode-cover'),
                        opacity: showAudio ? 1 : 0,
                        duration: Duration.zero,
                        // Keep the warm video completely hidden while a new
                        // cover is decoding, including transparent album art.
                        child: ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surface.withAlpha(255),
                          child: showAudio
                              ? MediaArt(
                                  entry: item,
                                  radius: 0,
                                  fit: _fit,
                                  decodeWidth: compact ? 640 : 1920,
                                )
                              : null,
                        ),
                      ),
                    ),
                  ),
                  _VideoControls(
                    playback: playback,
                    fit: _fit,
                    previous: _previous,
                    onSelected: _selectFit,
                  ),
                  if (restored)
                    Center(
                      child: FilledButton.icon(
                        key: const ValueKey('load-restored-video'),
                        onPressed: playback.toggle,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('播放'),
                      ),
                    ),
                ],
              );
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: fill
              ? SizedBox.expand(child: content)
              : AspectRatio(aspectRatio: 16 / 9, child: content),
        );
      },
    ),
  );
}

// Both album art and video share the same in-frame controls. No native
// fullscreen route is created, so the surrounding shell stays interactive.
class _VideoControls extends StatelessWidget {
  const _VideoControls({
    required this.playback,
    required this.fit,
    required this.previous,
    required this.onSelected,
  });
  final PlaybackController playback;
  final BoxFit fit;
  final BoxFit previous;
  final ValueChanged<BoxFit> onSelected;

  void _toggle() => onSelected(fit == BoxFit.fill ? previous : BoxFit.fill);

  @override
  Widget build(BuildContext context) {
    final shortcuts = <ShortcutActivator, VoidCallback>{
      const SingleActivator(LogicalKeyboardKey.space): playback.toggle,
      const SingleActivator(LogicalKeyboardKey.mediaPlayPause): playback.toggle,
      const SingleActivator(LogicalKeyboardKey.mediaTrackNext): playback.next,
      const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious):
          playback.previous,
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () => playback.seek(
        playback.player.state.position - const Duration(seconds: 5),
      ),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () => playback.seek(
        playback.player.state.position + const Duration(seconds: 5),
      ),
      const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
          playback.setVolume(playback.player.state.volume + 5),
      const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
          playback.setVolume(playback.player.state.volume - 5),
      const SingleActivator(LogicalKeyboardKey.keyF): _toggle,
      const SingleActivator(LogicalKeyboardKey.escape): () {
        if (fit == BoxFit.fill) onSelected(previous);
      },
    };
    final buttons = <Widget>[
      IconButton(
        tooltip: '上一首',
        color: Colors.white,
        onPressed: playback.previous,
        icon: const Icon(Icons.skip_previous_rounded),
      ),
      IconButton(
        tooltip: playback.playing ? '暂停' : '播放',
        color: Colors.white,
        onPressed: playback.toggle,
        icon: Icon(
          playback.playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
        ),
      ),
      IconButton(
        tooltip: '下一首',
        color: Colors.white,
        onPressed: playback.next,
        icon: const Icon(Icons.skip_next_rounded),
      ),
    ];
    final volume = StreamBuilder<double>(
      stream: playback.player.stream.volume,
      initialData: playback.player.state.volume,
      builder: (context, snapshot) => Theme(
        data: Theme.of(context).copyWith(
          iconTheme: const IconThemeData(color: Colors.white),
          textTheme: Theme.of(context).textTheme.apply(
            bodyColor: Colors.white,
            displayColor: Colors.white,
          ),
        ),
        child: VolumeControl(
          value: snapshot.data ?? 70,
          onChanged: playback.setVolume,
        ),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        VideoControlsSurface(
          shortcuts: shortcuts,
          onFullscreen: _toggle,
          onVolumeScroll: (delta) => playback.setVolume(
            (playback.player.state.volume + (delta > 0 ? -5 : 5)).clamp(0, 100),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (fit == BoxFit.fill)
                Theme(
                  data: Theme.of(context).copyWith(
                    textTheme: Theme.of(
                      context,
                    ).textTheme.apply(bodyColor: Colors.white),
                  ),
                  child: PlaybackTimeline(
                    key: ValueKey(
                      'video-timeline-${playback.current?.id}-${playback.index}',
                    ),
                    height: 40,
                    positionStream: playback.player.stream.position,
                    durationStream: playback.player.stream.duration,
                    initialPosition: playback.player.state.position,
                    initialDuration: playback.player.state.duration,
                    onSeek: playback.seek,
                  ),
                ),
              SizedBox(
                height: 40,
                child: LayoutBuilder(
                  builder: (context, bounds) => Row(
                    children: [
                      ...buttons,
                      if (bounds.maxWidth >= 520) ...[
                        const Spacer(flex: 2),
                        volume,
                      ],
                      Expanded(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final mode in const {
                                BoxFit.contain: '适配',
                                BoxFit.cover: '填充',
                                BoxFit.fill: '全屏',
                              }.entries)
                                TextButton(
                                  key: ValueKey('display-${mode.key.name}'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    backgroundColor: fit == mode.key
                                        ? Colors.white24
                                        : Colors.transparent,
                                    minimumSize: const Size(52, 32),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                    ),
                                  ),
                                  onPressed: () => onSelected(mode.key),
                                  child: Text(mode.value),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        IgnorePointer(
          child: StreamBuilder<bool>(
            stream: playback.player.stream.buffering,
            initialData: playback.player.state.buffering,
            builder: (context, snapshot) => snapshot.data == true
                ? const Center(child: CircularProgressIndicator())
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

class PlaybackBar extends StatelessWidget {
  const PlaybackBar({super.key, required this.app, required this.openPlayer});
  final AppState app;
  final VoidCallback openPlayer;
  @override
  Widget build(BuildContext context) {
    final playback = app.playback;
    return ListenableBuilder(
      listenable: playback,
      builder: (context, _) {
        final colors = Theme.of(context).colorScheme;
        final item = playback.current;
        return Container(
          key: const ValueKey('playback-bar-surface'),
          decoration: BoxDecoration(
            // The shell already paints the configured translucent surface.
            // Painting another alpha layer here made the bar almost opaque.
            color: app.translucentWindow
                ? Colors.transparent
                : Theme.of(context).cardTheme.color,
            border: Border(
              top: BorderSide(
                color: colors.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PlaybackTimeline(
                // Other pages and audio-only playback still need a timeline.
                key: ValueKey('${item?.id}-${playback.index}'),
                positionStream: playback.player.stream.position,
                durationStream: playback.player.stream.duration,
                initialPosition: playback.player.state.position,
                initialDuration: playback.player.state.duration,
                onSeek: playback.seek,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  InkWell(
                    key: const ValueKey('playback-artwork-link'),
                    onTap: openPlayer,
                    borderRadius: BorderRadius.circular(12),
                    child: MediaArt(
                      entry: item,
                      width: 48,
                      height: 48,
                      decodeWidth: 192,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('playback-title-link'),
                      onPressed: openPlayer,
                      style: OutlinedButton.styleFrom(
                        alignment: Alignment.centerLeft,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        textStyle: Theme.of(context).textTheme.bodyMedium,
                        minimumSize: const Size(0, 40),
                      ),
                      child: MediaTitle(
                        hasMedia: item != null,
                        child: ValueListenableBuilder<bool>(
                          valueListenable: app.windowVisible,
                          builder: (context, visible, _) => MarqueeTitle(
                            text: item?.title ?? '还没有播放内容',
                            active: visible,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '上一首',
                    onPressed: item == null ? null : playback.previous,
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                  IconButton.filled(
                    tooltip: playback.playing ? '暂停' : '播放',
                    onPressed: item == null ? null : playback.toggle,
                    icon: Icon(
                      playback.playing
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    iconSize: 28,
                  ),
                  IconButton(
                    tooltip: '下一首',
                    onPressed: item == null ? null : playback.next,
                    icon: const Icon(Icons.skip_next_rounded),
                  ),
                  const SizedBox(width: 16),
                  RoundedSelect(
                    value: playback.mode,
                    options: modeLabels,
                    onSelected: playback.setMode,
                  ),
                  const SizedBox(width: 10),
                  IconButton(
                    tooltip: playback.audioOnly ? '切换到视频' : '只听声音',
                    isSelected: playback.audioOnly,
                    onPressed: () => playback.setAudioOnly(!playback.audioOnly),
                    icon: const Icon(Icons.headphones_rounded),
                  ),
                  StreamBuilder<double>(
                    stream: playback.player.stream.volume,
                    initialData: playback.player.state.volume,
                    builder: (context, volume) => VolumeControl(
                      value: volume.data ?? 70,
                      onChanged: playback.setVolume,
                      onChangeEnd: (_) => app.persist(),
                    ),
                  ),
                ],
              ),
              if (playback.error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: colors.error,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          PreviewPrivacy.titlesHidden(context)
                              ? '当前媒体无法播放'
                              : playback.error!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: colors.error, fontSize: 12),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: playback.next,
                        child: const Text('跳过'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
