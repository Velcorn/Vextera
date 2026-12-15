import 'dart:typed_data';

const _pngSignature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

const _pngChunksToKeep = {
  'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'cHRM', 'gAMA', 'iCCP', 'sBIT', //
  'sRGB', 'cICP', 'mDCV', 'cLLI', 'bKGD', 'hIST', 'pHYs', 'sPLT', 'acTL',
  'fcTL', 'fdAT',
};

const _webpChunksToKeep = {
  'VP8 ', 'VP8L', 'VP8X', 'ANIM', 'ANMF', 'ALPH', 'ICCP', //
};

/// Removes metadata from JPEG, PNG and WebP files without re-encoding them, so
/// the picture neither loses quality nor grows in size.
///
/// Only known harmless segments are kept. Returns null if the format is not
/// supported or the file is malformed.
Uint8List? stripImageMetadata(Uint8List bytes) {
  if (_matches(bytes, 0, const [0xFF, 0xD8])) return _stripJpeg(bytes);
  if (_matches(bytes, 0, _pngSignature)) return _stripPng(bytes);
  if (_matches(bytes, 0, 'RIFF'.codeUnits) &&
      _matches(bytes, 8, 'WEBP'.codeUnits)) {
    return _stripWebp(bytes);
  }
  return null;
}

bool _matches(Uint8List bytes, int offset, List<int> expected) {
  if (offset + expected.length > bytes.length) return false;
  for (var i = 0; i < expected.length; i++) {
    if (bytes[offset + i] != expected[i]) return false;
  }
  return true;
}

Uint8List? _stripJpeg(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final jfif = BytesBuilder();
  final body = BytesBuilder();
  var orientation = 1;
  var hasScan = false;
  var pos = 2;

  while (pos + 1 < bytes.length) {
    if (bytes[pos] != 0xFF) return null;
    final marker = bytes[pos + 1];

    // Markers may be preceded by any number of fill bytes.
    if (marker == 0xFF) {
      pos++;
      continue;
    }

    // Everything after the end marker is dropped. Phones append videos and
    // further images, including their own metadata, there.
    if (marker == 0xD9) {
      if (!hasScan) return null;
      return (BytesBuilder()
            ..add(const [0xFF, 0xD8])
            ..add(jfif.takeBytes())
            ..add(orientation == 1 ? const [] : _orientationExif(orientation))
            ..add(body.takeBytes())
            ..add(const [0xFF, 0xD9]))
          .takeBytes();
    }

    // Markers without a length are not valid between segments.
    if (marker <= 0x01 || (marker >= 0xD0 && marker <= 0xD8)) return null;

    if (pos + 4 > bytes.length) return null;
    final length = data.getUint16(pos + 2);
    final payload = pos + 4;
    var end = pos + 2 + length;
    if (length < 2 || end > bytes.length) return null;

    if (marker == 0xE0) {
      if (jfif.isEmpty &&
          length >= 16 &&
          _matches(bytes, payload, 'JFIF\x00'.codeUnits)) {
        jfif
          ..add(const [0xFF, 0xE0, 0x00, 0x10])
          ..add(Uint8List.sublistView(bytes, payload, payload + 12))
          // No embedded thumbnail
          ..add(const [0, 0]);
      }
    } else if (marker == 0xE1) {
      if (orientation == 1 &&
          _matches(bytes, payload, 'Exif\x00\x00'.codeUnits)) {
        orientation = _readOrientation(
          ByteData.sublistView(bytes, payload + 6, end),
        );
      }
    } else if (_shouldKeepJpegSegment(marker, bytes, payload)) {
      if (marker == 0xDA) {
        hasScan = true;
        end = _findScanEnd(bytes, end);
      }
      body.add(Uint8List.sublistView(bytes, pos, end));
    }
    pos = end;
  }
  return null;
}

bool _shouldKeepJpegSegment(int marker, Uint8List bytes, int payload) {
  if (marker == 0xE2) {
    return _matches(bytes, payload, 'ICC_PROFILE\x00'.codeUnits);
  }
  // The Adobe segment defines the color transform.
  if (marker == 0xEE) return _matches(bytes, payload, 'Adobe'.codeUnits);

  final isFrameOrTable = marker >= 0xC0 && marker <= 0xDF;
  return isFrameOrTable;
}

/// Returns the offset of the first marker after the entropy coded data.
int _findScanEnd(Uint8List bytes, int start) {
  var pos = start;
  while (pos + 1 < bytes.length) {
    if (bytes[pos] == 0xFF) {
      final next = bytes[pos + 1];
      final isRestartMarker = next >= 0xD0 && next <= 0xD7;
      if (next != 0x00 && next != 0xFF && !isRestartMarker) return pos;
    }
    pos++;
  }
  return bytes.length;
}

/// Reads the orientation from the TIFF structure inside of an Exif segment.
/// Returns 1 (upright) if there is none.
int _readOrientation(ByteData tiff) {
  if (tiff.lengthInBytes < 8) return 1;
  final byteOrder = tiff.getUint16(0);
  if (byteOrder != 0x4949 && byteOrder != 0x4D4D) return 1;
  final endian = byteOrder == 0x4949 ? Endian.little : Endian.big;

  final ifd = tiff.getUint32(4, endian);
  if (ifd + 2 > tiff.lengthInBytes) return 1;
  final count = tiff.getUint16(ifd, endian);
  for (var i = 0; i < count; i++) {
    final entry = ifd + 2 + i * 12;
    if (entry + 12 > tiff.lengthInBytes) return 1;
    if (tiff.getUint16(entry, endian) == 0x0112) {
      final value = tiff.getUint16(entry + 8, endian);
      return value >= 1 && value <= 8 ? value : 1;
    }
  }
  return 1;
}

/// An Exif segment containing nothing but the orientation, so that rotated
/// photos stay upright.
List<int> _orientationExif(int orientation) => [
  0xFF, 0xE1, 0x00, 0x22, // marker and length
  ...'Exif\x00\x00'.codeUnits,
  0x4D, 0x4D, 0x00, 0x2A, 0x00, 0x00, 0x00, 0x08, // big endian TIFF header
  0x00, 0x01, // one entry
  0x01, 0x12, 0x00, 0x03, 0x00, 0x00, 0x00, 0x01, // orientation, one short
  0x00, orientation, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, // no further directory
];

Uint8List? _stripPng(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final output = BytesBuilder()..add(_pngSignature);
  var pos = _pngSignature.length;

  while (pos + 12 <= bytes.length) {
    final end = pos + 12 + data.getUint32(pos);
    if (end > bytes.length) return null;
    final type = String.fromCharCodes(bytes, pos + 4, pos + 8);
    if (_pngChunksToKeep.contains(type)) {
      output.add(Uint8List.sublistView(bytes, pos, end));
    }
    if (type == 'IEND') return output.takeBytes();
    pos = end;
  }
  return null;
}

Uint8List? _stripWebp(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final riffEnd = 8 + data.getUint32(4, Endian.little);
  if (riffEnd > bytes.length) return null;

  final output = BytesBuilder()..add(Uint8List.sublistView(bytes, 0, 12));
  var hasImage = false;
  var pos = 12;

  while (pos < riffEnd) {
    if (pos + 8 > riffEnd) return null;
    final type = String.fromCharCodes(bytes, pos, pos + 4);
    final length = data.getUint32(pos + 4, Endian.little);
    // Chunks are padded to an even size.
    final end = pos + 8 + length + (length & 1);
    if (end > riffEnd) return null;

    if (_webpChunksToKeep.contains(type)) {
      final chunk = bytes.sublist(pos, end);
      if (type == 'VP8X') {
        if (length < 10) return null;
        // Clear the flags announcing Exif (0x08) and XMP (0x04) chunks.
        chunk[8] &= ~0x0C;
      }
      hasImage |= type == 'VP8 ' || type == 'VP8L' || type == 'ANMF';
      output.add(chunk);
    }
    pos = end;
  }
  if (!hasImage) return null;

  final result = output.takeBytes();
  ByteData.sublistView(result).setUint32(4, result.length - 8, Endian.little);
  return result;
}
