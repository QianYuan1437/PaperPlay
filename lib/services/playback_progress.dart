/// Small, bounded per-file bookmarks. Completed media starts from the beginning.
class PlaybackProgress {
  bool enabled = true;
  final Map<String, int> positions = {};

  void restore(Map<String, dynamic> data) {
    enabled = data['rememberProgress'] as bool? ?? true;
    positions.clear();
    final saved = data['playbackPositions'];
    if (enabled && saved is Map) {
      for (final entry in saved.entries) {
        if (entry.key is String && entry.value is int && entry.value > 0) {
          positions[entry.key as String] = entry.value as int;
        }
      }
      _trim();
    }
  }

  Duration? start(String id) => enabled && positions.containsKey(id)
      ? Duration(milliseconds: positions[id]!)
      : null;

  void record(
    String id,
    Duration position,
    Duration duration, {
    bool completed = false,
  }) {
    if (!enabled || duration <= Duration.zero) return;
    positions.remove(id);
    if (!completed &&
        position > Duration.zero &&
        position < duration - const Duration(milliseconds: 500)) {
      positions[id] = position.inMilliseconds;
      _trim();
    }
  }

  void _trim() {
    while (positions.length > 1000) {
      positions.remove(positions.keys.first);
    }
  }

  void setEnabled(bool value) {
    enabled = value;
    if (!value) positions.clear();
  }
}
