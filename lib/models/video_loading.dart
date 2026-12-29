enum VideoLoading { disk, memory }

// Zero is an explicit selection, never a byte budget passed to mpv.
const fileSizeCache = 0;
const videoCacheOptions = {
  128: '128 MB',
  256: '256 MB',
  512: '512 MB',
  fileSizeCache: '文件大小',
};

/// Bounds demuxed packet storage, not decoded frames or total process memory.
/// A RAM source needs only the small demuxer buffer used for local files.
Map<String, String> videoLoadingProperties(VideoLoading mode, int cacheMiB) {
  final budget = [128, 256, 512].contains(cacheMiB) ? cacheMiB : 256;
  final memory = mode == VideoLoading.memory && cacheMiB != fileSizeCache;
  return {
    'cache': memory ? 'yes' : 'no',
    'cache-on-disk': 'no',
    'cache-pause': 'no',
    'demuxer-seekable-cache': memory ? 'yes' : 'no',
    'demuxer-max-bytes': '${(memory ? budget * 3 ~/ 4 : 8) * 1048576}',
    'demuxer-max-back-bytes': '${(memory ? budget ~/ 4 : 0) * 1048576}',
    'demuxer-readahead-secs': memory ? '60' : '1',
    'cache-secs': '60',
    // Decode to the exact target, but don't render every discarded frame.
    'hr-seek-framedrop': 'yes',
  };
}
