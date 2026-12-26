import 'dart:io' show zlib;
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show decodeImageFromList;
import 'package:flutter_svga/flutter_svga.dart';

/// Opens an SVGA file without holding up the screen.
///
/// The package unpacks and reads the whole file on the UI thread, which is a
/// visible hitch for frames with around a hundred moving pieces. Here that part
/// runs in the background and only the pictures are decoded from the main one.
Future<MovieEntity> decodeSvga(Uint8List bytes) async {
  MovieEntity movie;
  try {
    movie = await _parseInBackground(bytes);
  } catch (e) {
    debugPrint('SVGA background decode failed, using the package: $e');
    return SVGAParser.shared.decodeFromBuffer(bytes);
  }
  // Sound is rare in frames: leave those files to the package.
  if (movie.audios.isNotEmpty) {
    return SVGAParser.shared.decodeFromBuffer(bytes);
  }
  await Future.wait(movie.images.entries.map((entry) async {
    try {
      movie.bitmapCache[entry.key] =
          await decodeImageFromList(Uint8List.fromList(entry.value));
    } catch (e) {
      debugPrint('SVGA picture ${entry.key} failed: $e');
    }
  }));
  movie.releaseMemory();
  return movie;
}

// Kept apart so the closure sent to the isolate captures only the bytes.
Future<MovieEntity> _parseInBackground(Uint8List bytes) =>
    Isolate.run(() => _parse(bytes));

// ShapeEntity_ShapeType.KEEP, which the package does not export.
const int _keepShape = 3;

MovieEntity _parse(Uint8List bytes) {
  final movie = MovieEntity.fromBuffer(zlib.decode(bytes));
  // A KEEP shape repeats the shapes of the frame before it.
  for (final sprite in movie.sprites) {
    List<ShapeEntity>? last;
    for (final frame in sprite.frames) {
      if (frame.shapes.isEmpty) continue;
      if (frame.shapes.first.type.value == _keepShape && last != null) {
        frame.shapes = last;
      } else {
        last = frame.shapes;
      }
    }
  }
  return movie;
}
