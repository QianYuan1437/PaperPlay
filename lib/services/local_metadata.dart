import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import '../models/media_entry.dart';

/// Called in the import isolate. MP4 media payloads are skipped, never decoded.
class LocalMetadata {
  static ({String? preview, bool? audio}) read(
    File file,
    FileStat stat,
    String cacheDirectory,
  ) {
    // Sidecar artwork can change without the media file's timestamp changing.
    // Only cache embedded art. Check adjacent images again on each refresh.
    String? sidecar(bool? audio) {
      final stems = [
        p.withoutExtension(file.path),
        if (audio ?? audioExtensions.contains(extension(file.path))) ...[
          p.join(file.parent.path, 'cover'),
          p.join(file.parent.path, 'folder'),
        ],
      ];
      for (final stem in stems) {
        for (final ext in ['jpg', 'jpeg', 'png', 'webp']) {
          final image = File('$stem.$ext');
          if (image.existsSync()) return image.absolute.path;
        }
      }
      return null;
    }

    final key = sha256
        .convert(
          utf8.encode(
            '${pathKey(file.path)}|${stat.size}|${stat.modified.microsecondsSinceEpoch}',
          ),
        )
        .toString();
    final cached = File(p.join(cacheDirectory, '$key.json'));
    try {
      if (cached.existsSync()) {
        final data = jsonDecode(cached.readAsStringSync()) as Map;
        final preview = data['preview'] as String?;
        if (preview == null || File(preview).existsSync()) {
          final audio = data['audio'] as bool?;
          return (preview: preview ?? sidecar(audio), audio: audio);
        }
      }
    } catch (_) {
      /* Regenerate an interrupted cache write. */
    }
    String? preview;
    bool? audio;
    try {
      if (extension(file.path) == 'mp4') audio = _mp4AudioOnly(file);
      final metadata = readMetadata(file, getImage: true);
      final pictures = metadata.pictures;
      if (pictures.isNotEmpty) {
        final picture = pictures.firstWhere(
          (e) => e.pictureType == PictureType.coverFront,
          orElse: () => pictures.first,
        );
        if (picture.bytes.isNotEmpty &&
            picture.bytes.length <= 16 * 1024 * 1024 &&
            [
              'image/jpeg',
              'image/png',
              'image/webp',
            ].contains(picture.mimetype)) {
          Directory(cacheDirectory).createSync(recursive: true);
          final output = File(p.join(cacheDirectory, '$key.cover'));
          output.writeAsBytesSync(picture.bytes, flush: true);
          preview = output.path;
        }
      }
    } catch (_) {
      /* Missing/unsupported tags must not prevent media import. */
    }
    try {
      cached.parent.createSync(recursive: true);
      cached.writeAsStringSync(
        jsonEncode({'preview': preview, 'audio': audio}),
      );
    } catch (_) {
      /* A read-only cache is optional. */
    }
    return (preview: preview ?? sidecar(audio), audio: audio);
  }

  // The metadata library exposes covers but not track kinds. Inspect only the
  // ISO-BMFF moov/trak/mdia/hdlr headers; cover art is not a video track.
  static bool? _mp4AudioOnly(File file) {
    final reader = file.openSync();
    var sound = false, video = false, boxes = 0;
    void walk(int start, int end, int depth) {
      if (depth > 3) return;
      var cursor = start;
      while (cursor + 8 <= end && ++boxes < 10000) {
        reader.setPositionSync(cursor);
        final header = reader.readSync(8);
        if (header.length != 8) return;
        var size = ByteData.sublistView(header).getUint32(0);
        final type = latin1.decode(header.sublist(4));
        var headerSize = 8;
        if (size == 1) {
          final extended = reader.readSync(8);
          if (extended.length != 8) return;
          size = ByteData.sublistView(extended).getUint64(0);
          headerSize = 16;
        } else if (size == 0) {
          size = end - cursor;
        }
        if (size < headerSize || size > end - cursor) return;
        final payload = cursor + headerSize;
        if (['moov', 'trak', 'mdia'].contains(type)) {
          walk(payload, cursor + size, depth + 1);
        } else if (type == 'hdlr' && depth == 3 && size >= headerSize + 12) {
          reader.setPositionSync(payload + 8);
          final handler = latin1.decode(reader.readSync(4));
          sound |= handler == 'soun';
          video |= handler == 'vide';
        }
        cursor += size;
      }
    }

    try {
      walk(0, reader.lengthSync(), 0);
      return video
          ? false
          : sound
          ? true
          : null;
    } finally {
      reader.closeSync();
    }
  }
}
