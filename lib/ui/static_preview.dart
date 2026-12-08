import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// ImageCache owns a single, already blurred frame, including for GIF/WebP.
/// No animation clock or live filter is needed when the playback bar repaints.
@immutable
class StaticPreview extends ImageProvider<StaticPreview> {
  const StaticPreview(this.path, this.pixelWidth);
  final String path;
  final int pixelWidth;
  @override
  Future<StaticPreview> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);
  @override
  ImageStreamCompleter loadImage(
    StaticPreview key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(_load());
  Future<ImageInfo> _load() async {
    final codec = await ui.instantiateImageCodec(
      await File(path).readAsBytes(),
      targetWidth: pixelWidth,
      allowUpscaling: false,
    );
    try {
      final frame = await codec.getNextFrame();
      final source = frame.image;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final rect = ui.Rect.fromLTWH(
        0,
        0,
        source.width.toDouble(),
        source.height.toDouble(),
      );
      canvas.saveLayer(
        rect,
        ui.Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: source.width * 0.1,
            sigmaY: source.width * 0.1,
            tileMode: ui.TileMode.clamp,
          ),
      );
      canvas.drawImage(source, ui.Offset.zero, ui.Paint());
      canvas.restore();
      final picture = recorder.endRecording();
      try {
        return ImageInfo(
          image: await picture.toImage(source.width, source.height),
        );
      } finally {
        source.dispose();
        picture.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is StaticPreview &&
      other.path == path &&
      other.pixelWidth == pixelWidth;
  @override
  int get hashCode => Object.hash(path, pixelWidth);
}
