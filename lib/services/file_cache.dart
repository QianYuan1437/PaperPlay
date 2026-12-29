import 'dart:ffi';
import 'dart:isolate';
import 'package:ffi/ffi.dart';
import 'video_frame_fence.dart';

/// One source per player. Native readers keep their own reference until close.
class FileCache {
  FileCache(this.handle);

  final int handle;
  bool _registered = false;
  String? _path;
  bool get loaded => _path != null;
  bool contains(String path) => _path == path;

  static final _register = VideoFrameFence.library
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'PaperPlayRegisterRam',
      );
  static final _load = VideoFrameFence.library
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<Utf8>),
        int Function(int, Pointer<Utf8>)
      >('PaperPlayLoadRam');
  static final _release = VideoFrameFence.library
      .lookupFunction<Void Function(IntPtr), void Function(int)>(
        'PaperPlayReleaseRam',
      );

  static Future<bool> _read(int handle, String path) => Isolate.run(() {
    final name = path.toNativeUtf8();
    try {
      return _load(handle, name) == 1;
    } finally {
      malloc.free(name);
    }
  });

  Future<bool> load(String path) async {
    if (contains(path)) return true;
    if (!_registered) _registered = _register(handle) >= 0;
    if (!_registered || !await _read(handle, path)) return false;
    _path = path;
    return true;
  }

  void clear() {
    if (_path != null) _release(handle);
    _path = null;
  }
}
