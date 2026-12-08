import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// The native renderer acknowledges the first fresh frame, not just its size.
/// Polls only during a transition. Native calls read a small in-memory fence;
/// they never query libmpv synchronously or copy video pixels onto the UI isolate.
class VideoFrameFence extends ChangeNotifier {
  VideoFrameFence(this.handle, this.boundTexture) {
    boundTexture.addListener(_bindingChanged);
  }

  static final _library = DynamicLibrary.open(
    p.join(
      File(Platform.resolvedExecutable).parent.path,
      Platform.isLinux ? 'lib' : '.',
      Platform.isLinux
          ? 'libmedia_kit_video_plugin.so'
          : 'media_kit_video_plugin.dll',
    ),
  );
  static final _request = _library
      .lookupFunction<Int64 Function(Int64), int Function(int)>(
        'PaperPlayRequestVideoFrame',
      );
  static final _isReady = _library
      .lookupFunction<
        Int32 Function(Int64, Int64, Int64),
        int Function(int, int, int)
      >('PaperPlayVideoFrameReady');

  final int handle;
  final ValueListenable<int?> boundTexture;
  Timer? _poll;
  int? _activeRequest;
  bool ready = false;
  String get diagnostic {
    if (!Platform.isLinux) return '';
    final read = _library
        .lookupFunction<Int64 Function(Int64, Int64), int Function(int, int)>(
          'PaperPlayFrameDiagnostic',
        );
    return 'request=$_activeRequest bound=${boundTexture.value} native=${[for (var i = 0; i < 5; i++) read(handle, i)]}';
  }

  void invalidate() {
    _activeRequest = null;
    _resetReady();
  }

  void _resetReady() {
    _poll?.cancel();
    _poll = null;
    if (ready) {
      ready = false;
      notifyListeners();
    }
  }

  void begin() {
    invalidate();
    _activeRequest = _request(handle);
    _bindingChanged();
  }

  void _bindingChanged() {
    final request = _activeRequest;
    if (request == null) return;
    _resetReady();
    final watch = Stopwatch()..start();
    _poll = Timer.periodic(const Duration(milliseconds: 16), (timer) {
      // Resize notifications and native rendering travel independently. A new
      // frame cannot uncover the old texture still bound by Flutter.
      if (_isReady(handle, request, boundTexture.value ?? 0) != 0) {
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
    boundTexture.removeListener(_bindingChanged);
    _poll?.cancel();
    super.dispose();
  }
}
