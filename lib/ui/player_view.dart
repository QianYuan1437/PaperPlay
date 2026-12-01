import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart' show VideoParams, Tracks;
import 'package:media_kit_video/media_kit_video.dart';
import '../app_state.dart';
import '../models/queue_order.dart';
import '../services/playback_controller.dart';
import 'widgets.dart';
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
      builder: (context, _) => StreamBuilder<VideoParams>(
        stream: playback.player.stream.videoParams,
        initialData: playback.player.state.videoParams,
        builder: (context, parameters) {
          final item = playback.current;
          final blur = PreviewPrivacy.of(context);
          final tracks = playback.player.state.tracks;
          final hasAudio = tracks.audio.any(
            (track) => track.id != 'auto' && track.id != 'no',
          );
          final hasVideo = tracks.video.any(
            (track) => track.id != 'auto' && track.id != 'no',
          );
          final wantsAudio = playback.audioOnly || (item?.isAudio ?? false);
          if (wantsAudio) {
            _holdingAudioCover = true;
          } else if (!playback.opening &&
              (parameters.data?.w ?? 0) > 0 &&
              (parameters.data?.h ?? 0) > 0) {
            _holdingAudioCover = false;
          }
          // Empty dimensions are normal while replacing a decoder. They do not
          // mean the new item is audio-only. Keep the audio cover only when the
          // user is actually returning from audio mode, until video is ready.
          final showAudio =
              wantsAudio ||
              _holdingAudioCover ||
              (playback.mediaLoaded &&
                  !playback.opening &&
                  hasAudio &&
                  !hasVideo);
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
                        visible: !playback.audioOnly,
                        maintainState: true,
                        child: Video(
                          controller: playback.video,
                          wakelock: false,
                          pauseUponEnteringBackgroundMode: false,
                          resumeUponEnteringForegroundMode: false,
                          controls: (state) => Stack(
                            fit: StackFit.expand,
                            children: [
                              if (blur)
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: ClipRect(
                                      child: BackdropFilter(
                                        filter: ui.ImageFilter.blur(
                                          sigmaX: 18,
                                          sigmaY: 18,
                                        ),
                                        child: const ColoredBox(
                                          color: Color(0x18000000),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (!playback.mediaLoaded && !playback.opening)
                                Positioned.fill(
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      MediaArt(entry: item, radius: 0),
                                      Center(
                                        child: FilledButton.icon(
                                          key: const ValueKey(
                                            'load-restored-video',
                                          ),
                                          onPressed: playback.opening
                                              ? null
                                              : playback.toggle,
                                          icon: Icon(
                                            playback.opening
                                                ? Icons.hourglass_top_rounded
                                                : Icons.play_arrow_rounded,
                                          ),
                                          label: Text(
                                            playback.opening ? '加载中…' : '播放',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              else
                                _VideoControls(
                                  playback: playback,
                                  state: state,
                                ),
                            ],
                          ),
                        ),
                      ),
                    IgnorePointer(
                      ignoring: !showAudio,
                      child: ExcludeSemantics(
                        excluding: !showAudio,
                        child: AnimatedOpacity(
                          key: const ValueKey('audio-mode-cover'),
                          opacity: showAudio ? 1 : 0,
                          duration:
                              playback.audioOnly ||
                                  MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 140),
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                  Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerLow,
                                ],
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                              ),
                            ),
                            child: Center(
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.headphones_rounded,
                                      size: compact ? 44 : 76,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                    const SizedBox(height: 16),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 24,
                                      ),
                                      child: Text(
                                        item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 17,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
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
    ),
  );
}

/// Reuse media_kit's volume/fullscreen buttons with drag-aware hover controls.
class _VideoControls extends StatelessWidget {
  const _VideoControls({required this.playback, required this.state});
  final PlaybackController playback;
  final VideoState state;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playback,
    builder: (context, _) => _buildControls(context),
  );

  Widget _buildControls(BuildContext context) {
    final controls = MaterialDesktopVideoControlsThemeData(
      displaySeekBar: false,
      keyboardShortcuts: {
        const SingleActivator(LogicalKeyboardKey.space): playback.toggle,
        const SingleActivator(LogicalKeyboardKey.mediaPlayPause):
            playback.toggle,
        const SingleActivator(LogicalKeyboardKey.mediaTrackNext): playback.next,
        const SingleActivator(LogicalKeyboardKey.mediaTrackPrevious):
            playback.previous,
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => playback
            .seek(playback.player.state.position - const Duration(seconds: 5)),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => playback
            .seek(playback.player.state.position + const Duration(seconds: 5)),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => playback.player
            .setVolume((playback.player.state.volume + 5).clamp(0, 100)),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => playback
            .player
            .setVolume((playback.player.state.volume - 5).clamp(0, 100)),
        const SingleActivator(LogicalKeyboardKey.keyF): () =>
            state.toggleFullscreen(),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            state.exitFullscreen(),
      },
      bottomButtonBarMargin: const EdgeInsets.symmetric(horizontal: 10),
      bottomButtonBar: [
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
        const Spacer(),
        const MaterialDesktopVolumeButton(),
        const MaterialDesktopFullscreenButton(),
      ],
    );
    return MaterialDesktopVideoControlsTheme(
      normal: controls,
      fullscreen: controls,
      child: Stack(
        fit: StackFit.expand,
        children: [
          VideoControlsSurface(
            shortcuts: controls.keyboardShortcuts!,
            onFullscreen: state.toggleFullscreen,
            onVolumeScroll: (delta) => playback.player.setVolume(
              (playback.player.state.volume + (delta > 0 ? -5 : 5)).clamp(
                0,
                100,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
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
                  child: Row(children: controls.bottomButtonBar),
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
      ),
    );
  }
}

class PlaybackBar extends StatelessWidget {
  const PlaybackBar({
    super.key,
    required this.app,
    required this.openPlayer,
    this.showTimeline = true,
  });
  final AppState app;
  final VoidCallback openPlayer;
  final bool showTimeline;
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
              StreamBuilder<Tracks>(
                stream: playback.player.stream.tracks,
                initialData: playback.player.state.tracks,
                builder: (context, parameters) {
                  final hasVideo =
                      parameters.data?.video.any(
                        (track) => track.id != 'auto' && track.id != 'no',
                      ) ==
                      true;
                  final hasAudio =
                      parameters.data?.audio.any(
                        (track) => track.id != 'auto' && track.id != 'no',
                      ) ==
                      true;
                  final show =
                      showTimeline ||
                      playback.audioOnly ||
                      item?.isAudio == true ||
                      (!hasVideo && hasAudio);
                  if (!show) return const SizedBox.shrink();
                  return Column(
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
                    ],
                  );
                },
              ),
              Row(
                children: [
                  InkWell(
                    key: const ValueKey('playback-artwork-link'),
                    onTap: openPlayer,
                    borderRadius: BorderRadius.circular(12),
                    child: MediaArt(entry: item, width: 48, height: 48),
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
                      child: ValueListenableBuilder<bool>(
                        valueListenable: app.windowVisible,
                        builder: (context, visible, _) => MarqueeTitle(
                          text: item?.title ?? '还没有播放内容',
                          active: visible,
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
                    builder: (context, volume) => Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '静音 / 恢复音量',
                          icon: Icon(
                            (volume.data ?? 0) == 0
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                          ),
                          onPressed: () {
                            playback.player.setVolume(
                              (volume.data ?? 0) == 0 ? 70 : 0,
                            );
                            app.persist();
                          },
                        ),
                        SizedBox(
                          width: 90,
                          child: Slider(
                            value: (volume.data ?? 70).clamp(0, 100),
                            max: 100,
                            onChanged: playback.player.setVolume,
                            onChangeEnd: (_) => app.persist(),
                          ),
                        ),
                      ],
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
                          playback.error!,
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
