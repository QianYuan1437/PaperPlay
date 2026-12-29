import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import '../models/media_entry.dart';
import '../models/queue_order.dart';
import '../models/video_loading.dart';
import 'file_cache.dart';
import 'playback_diagnostics.dart';
import 'playback_progress.dart';
import 'video_frame_fence.dart';

class PlaybackController extends ChangeNotifier {
  PlaybackController({
    this.audioWarmDuration = const Duration(seconds: 8),
    VideoControllerConfiguration videoConfiguration =
        const VideoControllerConfiguration(),
  }) {
    _diagnostics = PlaybackDiagnostics(
      probe: _decodeProbe,
      onError: (value) {
        if (_closing || error == value) return;
        error = value;
        notifyListeners();
      },
    );
    video = VideoController(player, configuration: videoConfiguration);
    final native = player.platform;
    if (native is NativePlayer) native.onLoadHooks.add(_armLoadedVideo);
    _subscriptions.add(
      player.stream.completed.listen((done) {
        if (done && _loaded && !_opening && _loadedItem != null) {
          progress.positions.remove(_loadedItem!.id);
          unawaited(next(manual: false));
        }
      }),
    );
    _subscriptions.add(player.stream.playing.listen((_) => notifyListeners()));
    _subscriptions.add(
      player.stream.tracks.listen((_) {
        if (audioOnly || backgroundVideoSuppressed) {
          unawaited(
            _serial(() async {
              if (_loaded) await _applyVideoPolicy();
            }),
          );
        }
      }),
    );
    _subscriptions.add(
      player.stream.error.listen((message) {
        if ((_loaded || _opening) && !_closing) _diagnostics.report(message);
      }),
    );
    _subscriptions.add(
      player.stream.position.listen((_) {
        _diagnostics.progress();
        captureProgress();
      }),
    );
  }
  late final PlaybackDiagnostics _diagnostics;
  final Player player = Player(
    configuration: const PlayerConfiguration(title: 'PaperPlay'),
  );
  late final VideoController video;
  VideoFrameFence? _frames;
  bool get videoReady => _frames?.ready ?? false;

  Future<void> _armLoadedVideo() async {
    // on_load runs after the outgoing file has stopped, before the new
    // decoder starts. This prevents old queued frames satisfying a new fence.
    if (!_closing && current?.isAudio == false) _frames?.begin();
  }

  void _frameChanged() {
    if (!_closing) notifyListeners();
  }

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final List<MediaEntry> queue = [];
  final PlaybackProgress progress = PlaybackProgress();
  MediaEntry? _loadedItem;
  FileCache? _cache;
  String? cacheNote;
  bool get _wholeFile =>
      loadingMode == VideoLoading.memory && videoCacheMiB == fileSizeCache;
  void _releaseCache() {
    _cache?.clear();
    cacheNote = null;
  }

  void captureProgress() {
    if (_loaded && !_opening && _loadedItem != null) {
      progress.record(
        _loadedItem!.id,
        player.state.position,
        player.state.duration,
        completed: player.state.completed,
      );
    }
  }

  Future<void> setVolume(double value) async {
    await player.setVolume((value.clamp(0, 100) / 5).round() * 5.0);
    onPersist?.call();
  }

  void setRememberProgress(bool value) {
    progress.setEnabled(value);
    captureProgress();
    _changed();
  }

  final List<MediaEntry> _history = [];
  int index = 0;
  PlayMode mode = PlayMode.repeatAll;
  bool audioOnly = false;
  bool fastAudioSwitch = true;
  final Duration audioWarmDuration;
  bool audioIdleOptimization = true;
  bool _audioIdleExpired = false;
  Timer? _audioIdleTimer;
  void _syncAudioIdle() {
    if (!audioOnly || !audioIdleOptimization || !fastAudioSwitch) {
      _audioIdleTimer?.cancel();
      _audioIdleTimer = null;
      _audioIdleExpired = false;
      return;
    }
    if (_audioIdleExpired || _audioIdleTimer != null) return;
    _audioIdleTimer = Timer(audioWarmDuration, () {
      _audioIdleTimer = null;
      unawaited(
        _serial(() async {
          if (!audioOnly || !audioIdleOptimization || !fastAudioSwitch) return;
          _audioIdleExpired = true;
          if (_loaded) await _applyVideoPolicy();
        }),
      );
    });
  }

  Future<void> setAudioIdleOptimization(bool value) => _serial(() async {
    audioIdleOptimization = value;
    _syncAudioIdle();
    if (_loaded) await _applyVideoPolicy();
    _changed();
  });
  bool backgroundVideoSuppressed = false;
  // Restoring controls is not a request to restart a cold video decoder.
  // Keep it off until video is explicitly requested (or another file opens).
  bool _deferAudioVideo = false;
  bool get videoDisabled =>
      backgroundVideoSuppressed ||
      (audioOnly &&
          (!fastAudioSwitch || _deferAudioVideo || _audioIdleExpired));
  bool _resumeAfterSuppression = false;
  bool _opening = false;
  bool _loaded = false;
  bool _closing = false;
  VideoLoading loadingMode = VideoLoading.memory;
  int videoCacheMiB = 256;
  int _mediaGeneration = 0;
  int _seekRevision = 0;
  bool _loadingConfigured = false;
  Future<void>? _shutdown;
  String? error;
  VoidCallback? onPersist;
  Future<void> _pending = Future.value();
  MediaEntry? get current =>
      queue.isEmpty ? null : queue[index.clamp(0, queue.length - 1)];
  bool get playing => player.state.playing;
  bool get mediaLoaded => _loaded;
  bool get opening => _opening;

  Future<DecodeProbe> _decodeProbe() async {
    final native = player.platform;
    Future<String?> property(String name) async {
      if (native is! NativePlayer) return null;
      try {
        return await native.getProperty(name);
      } catch (_) {
        return null;
      }
    }

    final needsVideo =
        !audioOnly && !backgroundVideoSuppressed && current?.isAudio == false;
    final hasAudio = player.state.tracks.audio.any(
      (track) => track.id != 'auto' && track.id != 'no',
    );
    final videoPts = needsVideo
        ? double.tryParse(await property('estimated-frame-number') ?? '')
        : null;
    final audioFormat = hasAudio ? await property('audio-params/format') : null;
    return DecodeProbe(
      position: player.state.position,
      needsVideo: needsVideo,
      videoPosition:
          (await property('video-out-params/pixelformat'))?.isNotEmpty == true
          ? videoPts
          : null,
      audioReady: !hasAudio || (audioFormat != null && audioFormat.isNotEmpty),
    );
  }

  Future<void> _serial(Future<void> Function() action) {
    if (_closing) return Future.value();
    final task = _pending.then((_) async {
      if (_closing) return;
      try {
        await action();
      } catch (e) {
        _diagnostics.reset();
        error = '播放失败：$e';
      }
      if (!_closing) notifyListeners();
    });
    _pending = task.catchError((Object _) {});
    return task;
  }

  void _changed() {
    if (_closing) return;
    notifyListeners();
    onPersist?.call();
  }

  Future<void> play(List<MediaEntry> items, {int start = 0, bool? asAudio}) =>
      _serial(() async {
        if (items.isEmpty) return;
        _devicePauseRequested = false;
        queue
          ..clear()
          ..addAll(items);
        _history.clear();
        index = start.clamp(0, queue.length - 1);
        if (asAudio != null) audioOnly = asAudio;
        await _open();
        _changed();
      });

  Future<void> _open({Duration? resume, bool autoplay = true}) async {
    _syncAudioIdle();
    captureProgress();
    _deferAudioVideo = false;
    _mediaGeneration++;
    _seekRevision++;
    _opening = true;
    _loaded = false;
    _frames?.invalidate();
    _resumeAfterSuppression = false;
    _diagnostics.reset();
    notifyListeners();
    try {
      // A broken/moved file cannot cause an endless repeat-one retry loop.
      {
        final item = current!;
        final cached = _wholeFile && _cache?.contains(item.path) == true;
        if (_wholeFile || _cache?.loaded == true) {
          await player.stop();
          // stop() resets Dart track state but mpv may still have vid=no.
          await player.setVideoTrack(VideoTrack.auto());
        }
        if (!cached) _releaseCache();
        if (cached || await File(item.path).exists()) {
          // A skipped missing entry must not leave its error on the next file.
          _diagnostics.reset();
          // Probe with video available, while paused. Opening a silent video
          // with vid=no makes mpv report EOF and incorrectly skip the queue.
          var source = item.path;
          if (_wholeFile) {
            _cache ??= FileCache(await player.handle);
            if (await _cache!.load(item.path)) {
              source = 'paperplayram://current/$_mediaGeneration';
              cacheNote = '当前文件已完整载入内存，切换文件时释放。';
            } else {
              cacheNote = '可用内存不足或文件读取失败，当前文件使用 256 MB 分段缓存。';
            }
          }
          if (!_loadingConfigured || _wholeFile) {
            await _configureLoading(
              fallback: _wholeFile && source == item.path,
            );
          }
          _frames ??= VideoFrameFence(
            await player.handle,
            video.notifier.value!.id,
          )..addListener(_frameChanged);
          // Stop first: re-enabling video on the outgoing audio-only file
          // would initialize its decoder just before throwing it away.
          if (player.state.track.video.id == 'no') {
            await player.stop();
            await player.setVideoTrack(VideoTrack.auto());
          }
          await player.setPlaylistMode(
            mode == PlayMode.repeatOne
                ? PlaylistMode.single
                : PlaylistMode.none,
          );
          final media = Media(source, start: resume ?? progress.start(item.id));
          if (_cache?.loaded == true) {
            // open() creates a temporary playlist, which mpv correctly refuses
            // for custom protocols. add() submits a single loadfile directly.
            final native = player.platform as NativePlayer;
            await native.setProperty('pause', 'yes');
            // stop() clears mpv's playlist but media_kit retains its Dart list.
            native.current = [];
            await player.add(media);
            await native.setProperty('playlist-pos', '0');
          } else {
            await player.open(media, play: false);
          }
          _loadedItem = item;
          _loaded = true;
          if (audioOnly || backgroundVideoSuppressed) {
            // open() returns before mpv publishes track metadata. Wait for the
            // first actual track list so play()/jump() finish in the correct
            // audio-playing or silent-paused state, rather than racing the UI.
            bool known(Tracks tracks) => [
              ...tracks.audio,
              ...tracks.video,
            ].any((track) => track.id != 'auto' && track.id != 'no');
            if (!known(player.state.tracks)) {
              final ready = Completer<void>();
              final subscription = player.stream.tracks.listen((tracks) {
                if (known(tracks) && !ready.isCompleted) ready.complete();
              });
              try {
                await ready.future.timeout(
                  const Duration(seconds: 3),
                  onTimeout: () {},
                );
              } finally {
                await subscription.cancel();
              }
            }
            _resumeAfterSuppression = autoplay;
            await _applyVideoPolicy();
          } else {
            if (autoplay && !_devicePauseRequested) await player.play();
          }
          return;
        }
        error = '文件已移动或不可用：${item.title}';
        await player.stop();
        return;
      }
    } finally {
      _opening = false;
    }
  }

  Future<void> toggle() => _serial(() async {
    _devicePauseRequested = false;
    if (current == null) return;
    if (!_loaded) {
      await _open();
    } else {
      await player.playOrPause();
      if (audioOnly || backgroundVideoSuppressed) await _applyVideoPolicy();
    }
    captureProgress();
    _changed();
  });

  Future<void> setLoading(VideoLoading value, {int? cacheMiB}) =>
      _serial(() async {
        final wasWhole = _wholeFile;
        loadingMode = value;
        if (videoCacheOptions.containsKey(cacheMiB)) videoCacheMiB = cacheMiB!;
        if (_loaded && wasWhole != _wholeFile) {
          _loadingConfigured = false;
          await _open(resume: player.state.position, autoplay: playing);
        } else if (!_wholeFile) {
          await _configureLoading();
        }
        _changed();
      });

  Future<void> _configureLoading({bool fallback = false}) async {
    final native = player.platform;
    if (native is NativePlayer) {
      for (final entry in videoLoadingProperties(
        loadingMode,
        fallback ? 256 : videoCacheMiB,
      ).entries) {
        await native.setProperty(entry.key, entry.value);
      }
    }
    _loadingConfigured = true;
  }

  /// The playback bar and keyboard shortcuts share the media command queue.
  /// Drop superseded seeks and never apply an old drag to a newly opened file.
  Future<void> seek(Duration position) {
    final generation = _mediaGeneration;
    final revision = ++_seekRevision;
    return _serial(() async {
      if (!_loaded ||
          generation != _mediaGeneration ||
          revision != _seekRevision) {
        return;
      }
      final duration = player.state.duration;
      if (duration <= Duration.zero) return;
      final target = Duration(
        milliseconds: position.inMilliseconds.clamp(0, duration.inMilliseconds),
      );
      // A hidden warm decoder may still be catching up to an audio-mode seek
      // when the user reveals video. Do not expose the pre-seek texture.
      if (audioOnly && !videoDisabled && current?.isAudio == false) {
        _frames?.begin();
      }
      await player.seek(target);
      progress.record(_loadedItem!.id, target, duration);
      onPersist?.call();
    });
  }

  bool _devicePauseRequested = false;
  Future<void> pauseForDeviceChange() async {
    if (_closing) return;
    _devicePauseRequested = true;
    _resumeAfterSuppression = false;
    await player.pause();
    await _serial(() async {
      await player.pause();
      captureProgress();
      _changed();
    });
  }

  Future<void> next({bool manual = true}) => _serial(() async {
    if (manual) _devicePauseRequested = false;
    final next = nextIndex(
      current: index,
      length: queue.length,
      mode: mode,
      manual: manual,
    );
    if (next == null) {
      await player.pause();
      return;
    }
    if (current != null && next != index) {
      _history.add(current!);
      if (_history.length > 200) _history.removeAt(0);
    }
    final repeat = !manual && next == index;
    index = next;
    await _open();
    if (!repeat) _changed();
  });

  Future<void> previous() => _serial(() async {
    _devicePauseRequested = false;
    if (queue.isEmpty) return;
    var target = -1;
    while (_history.isNotEmpty && target == -1) {
      final item = _history.removeLast();
      target = queue.indexWhere((e) => e.id == item.id);
    }
    index = target >= 0 ? target : (index - 1 + queue.length) % queue.length;
    await _open();
    _changed();
  });

  Future<void> jump(int value) => _serial(() async {
    if (value < 0 || value >= queue.length) return;
    index = value;
    await _open();
    _changed();
  });
  Future<void> setAudioOnly(bool value) => _serial(() async {
    if (audioOnly == value) return;
    audioOnly = value;
    _syncAudioIdle();
    _deferAudioVideo = value && backgroundVideoSuppressed;
    notifyListeners();
    if (_loaded) {
      await _applyVideoPolicy();
    }
    _changed();
  });
  Future<void> setFastAudioSwitch(bool value) => _serial(() async {
    if (fastAudioSwitch == value) return;
    fastAudioSwitch = value;
    _syncAudioIdle();
    if (value && !backgroundVideoSuppressed) _deferAudioVideo = false;
    if (_loaded) await _applyVideoPolicy();
    _changed();
  });
  Future<void> setBackgroundVideoSuppressed(bool value) => _serial(() async {
    if (backgroundVideoSuppressed == value) return;
    if (!value && audioOnly) _deferAudioVideo = true;
    backgroundVideoSuppressed = value;
    if (_loaded) {
      await _applyVideoPolicy();
    }
  });

  Future<void> _applyVideoPolicy() async {
    final hasAudio = player.state.tracks.audio.any(
      (track) => track.id != 'auto' && track.id != 'no',
    );
    if ((audioOnly || backgroundVideoSuppressed) && !hasAudio) {
      _resumeAfterSuppression |= playing;
      await player.pause();
      // Keep the silent file loaded and paused, with no continuous decoding.
      // Tracks may still be loading; the tracks listener reapplies this policy.
      return;
    }
    final currentlyDisabled = player.state.track.video.id == 'no';
    if (currentlyDisabled != videoDisabled) {
      if (videoDisabled) {
        _frames?.invalidate();
      } else {
        _frames?.begin();
      }
      await player.setVideoTrack(
        videoDisabled ? VideoTrack.no() : VideoTrack.auto(),
      );
      if (Platform.isLinux &&
          !videoDisabled &&
          !playing &&
          !_resumeAfterSuppression &&
          player.platform is NativePlayer) {
        // Ubuntu's mpv can select the track while paused without producing
        // video output. Refresh the current frame without unpausing or using
        // the asynchronously published Dart position. A pending seek keeps
        // its target because this adds a zero relative offset.
        await (player.platform as NativePlayer).command([
          'seek',
          '0',
          'relative+exact',
        ]);
      }
    }
    if (_resumeAfterSuppression) {
      _resumeAfterSuppression = false;
      if (!_devicePauseRequested) await player.play();
    }
  }

  void setMode(PlayMode value) {
    mode = value;
    unawaited(
      _serial(
        () => player.setPlaylistMode(
          mode == PlayMode.repeatOne ? PlaylistMode.single : PlaylistMode.none,
        ),
      ),
    );
    _changed();
  }

  Future<void> enqueue(List<MediaEntry> items) => _serial(() async {
    queue.addAll(items);
    _changed();
  });

  // Resolve entries inside the command queue so a concurrent jump or reorder
  // cannot change which occurrence of a duplicate we keep selected.
  Future<void> syncLibrary(
    MediaSource source,
    Map<String, MediaEntry> entries,
    Set<String> missing,
  ) => _serial(() async {
    bool removed(MediaEntry e) => e.source == source && missing.contains(e.id);
    final old = current;
    final lostCurrent = old != null && removed(old);
    final before = queue.take(index).where(removed).length;
    queue.removeWhere(removed);
    _history.removeWhere(removed);
    for (var i = 0; i < queue.length; i++) {
      final item = queue[i];
      if (item.source == source) queue[i] = entries[item.id] ?? item;
    }
    index = queue.isEmpty ? 0 : (index - before).clamp(0, queue.length - 1);
    if (!lostCurrent) {
      if (_loaded) _loadedItem = current;
      return;
    }

    // Never start playing a different track just because a scan completed.
    // During startup there is no native player surface to stop yet.
    final stop = _loaded;
    _loaded = false;
    _loadedItem = null;
    _mediaGeneration++;
    _resumeAfterSuppression = false;
    _frames?.invalidate();
    _diagnostics.reset();
    if (stop) await player.stop();
    _releaseCache();
  });

  Future<void> clear() => _serial(() async {
    captureProgress();
    _frames?.invalidate();
    _loaded = false;
    _mediaGeneration++;
    _resumeAfterSuppression = false;
    await player.stop();
    _releaseCache();
    queue.clear();
    _history.clear();
    index = 0;
    _loaded = false;
    _diagnostics.reset();
    _changed();
  });
  Future<void> remove(int value) => _serial(() async {
    if (value < 0 || value >= queue.length) return;
    final wasCurrent = value == index;
    queue.removeAt(value);
    if (queue.isEmpty) {
      captureProgress();
      _frames?.invalidate();
      _loaded = false;
      await player.stop();
      _releaseCache();
      index = 0;
      _loaded = false;
      _diagnostics.reset();
    } else {
      if (value < index) index--;
      index = index.clamp(0, queue.length - 1);
      if (wasCurrent) await _open();
    }
    _changed();
  });
  Future<void> reorder(int from, int to) => _serial(() async {
    if (from < to) to--;
    final moved = queue.removeAt(from);
    queue.insert(to, moved);
    if (index == from) {
      index = to;
    } else if (from < index && to >= index) {
      index--;
    } else if (from > index && to <= index) {
      index++;
    }
    _changed();
  });
  Future<void> shutdown() => _shutdown ??= _shutdownOnce();

  Future<void> _shutdownOnce() async {
    _closing = true;
    _audioIdleTimer?.cancel();
    _diagnostics.dispose();
    onPersist = null;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _pending;
    final native = player.platform;
    if (native is NativePlayer) native.onLoadHooks.remove(_armLoadedVideo);
    _frames?.dispose();
    _releaseCache();
    await player.dispose();
    super.dispose();
  }
}
