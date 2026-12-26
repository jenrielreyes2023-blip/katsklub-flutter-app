import 'dart:io';
import 'dart:typed_data';

/// Length of an animated WebP, read from its chunk headers without decoding.
class WebpTiming {
  const WebpTiming(this.frames, this.total);

  final int frames;
  final Duration total;

  Duration get averageFrame {
    final average = total ~/ frames;
    return average < const Duration(milliseconds: 10)
        ? const Duration(milliseconds: 10)
        : average;
  }
}

/// Null when [file] is not an animated WebP.
Future<WebpTiming?> readWebpTiming(File file) async {
  final input = await file.open();
  try {
    final length = await input.length();
    final head = await input.read(12);
    if (head.length < 12 ||
        String.fromCharCodes(head, 0, 4) != 'RIFF' ||
        String.fromCharCodes(head, 8, 12) != 'WEBP') {
      return null;
    }
    var frames = 0;
    var milliseconds = 0;
    var position = 12;
    while (position + 8 <= length) {
      await input.setPosition(position);
      final chunk = await input.read(24);
      if (chunk.length < 8) break;
      final size = ByteData.sublistView(chunk).getUint32(4, Endian.little);
      if (chunk.length == 24 && String.fromCharCodes(chunk, 0, 4) == 'ANMF') {
        frames++;
        // 24-bit duration after the frame's position and size.
        milliseconds += chunk[20] | chunk[21] << 8 | chunk[22] << 16;
      }
      position += 8 + size + (size & 1);
    }
    return frames == 0
        ? null
        : WebpTiming(frames, Duration(milliseconds: milliseconds));
  } finally {
    await input.close();
  }
}
