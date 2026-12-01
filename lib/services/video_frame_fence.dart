import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// The Windows renderer acknowledges the first fresh frame, not just its size.
/// Polls only during a transition. Native calls read a small in-memory fence;
/// they never query libmpv synchronously or copy video pixels onto the UI isolate.
class VideoFrameFence extends ChangeNotifier {
  VideoFrameFence(this.handle);

  static final _library = DynamicLibrary.open(
    p.join(
      File(Platform.resolvedExecutable).parent.path,
      'media_kit_video_plugin.dll',
    ),
  );
  static final _request = _library
      .lookupFunction<Int64 Function(Int64), int Function(int)>(
        'PaperPlayRequestVideoFrame',
      );
  static final _isReady = _library
      .lookupFunction<Int32 Function(Int64, Int64), int Function(int, int)>(
        'PaperPlayVideoFrameReady',
      );

  final int handle;
  Timer? _poll;
  bool ready = false;

  void invalidate() {
    _poll?.cancel();
    _poll = null;
    if (ready) {
      ready = false;
      notifyListeners();
    }
  }

  void begin() {
    invalidate();
    final request = _request(handle);
    final watch = Stopwatch()..start();
    _poll = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      if (_isReady(handle, request) != 0) {
        timer.cancel();
        _poll = null;
        ready = true;
        notifyListeners();
      } else if (watch.elapsed > const Duration(seconds: 10)) {
        // Failed/no-video media stays covered; never reveal a stale texture.
        timer.cancel();
        _poll = null;
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }
}
