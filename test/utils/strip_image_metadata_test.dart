import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart';

import 'package:extera_next/utils/clean_exif.dart';
import 'package:extera_next/utils/strip_image_metadata.dart';

const _secret = 'SECRET-LOCATION';

Image _picture() {
  final image = Image(width: 48, height: 32);
  for (final pixel in image) {
    pixel.setRgb(pixel.x * 5, pixel.y * 7, (pixel.x * pixel.y) % 256);
  }
  return image;
}

Uint8List _join(List<List<int>> parts) =>
    Uint8List.fromList(parts.expand((part) => part).toList());

List<int> _jpegSegment(int marker, List<int> payload) => [
  0xFF,
  marker,
  (payload.length + 2) >> 8,
  (payload.length + 2) & 0xFF,
  ...payload,
];

List<int> _uint32(int value, Endian endian) =>
    (ByteData(4)..setUint32(0, value, endian)).buffer.asUint8List();

List<int> _pngChunk(String type, List<int> payload) => [
  ..._uint32(payload.length, Endian.big),
  ...type.codeUnits,
  ...payload,
  ..._uint32(getCrc32([...type.codeUnits, ...payload]), Endian.big),
];

List<int> _webpChunk(String type, List<int> payload) => [
  ...type.codeUnits,
  ..._uint32(payload.length, Endian.little),
  ...payload,
  if (payload.length.isOdd) 0,
];

Uint8List _webp(List<List<int>> chunks) {
  final body = _join(['WEBP'.codeUnits, ...chunks]);
  return _join(['RIFF'.codeUnits, _uint32(body.length, Endian.little), body]);
}

Uint8List _jpegWithMetadata({int? orientation}) {
  final exif = ExifData()..imageIfd['Make'] = _secret;
  if (orientation != null) exif.imageIfd.orientation = orientation;
  final jpeg = injectJpgExif(encodeJpg(_picture(), quality: 80), exif)!;
  return _join([
    jpeg.sublist(0, 2),
    _jpegSegment(0xFE, _secret.codeUnits),
    _jpegSegment(0xED, _secret.codeUnits),
    _jpegSegment(0xE2, [...'MPF\x00'.codeUnits, ..._secret.codeUnits]),
    _jpegSegment(0xE2, [...'ICC_PROFILE\x00'.codeUnits, 1, 1, 42]),
    jpeg.sublist(2),
    _secret.codeUnits,
  ]);
}

void _expectClean(Uint8List input, Uint8List? output) {
  expect(latin1.decode(input), contains(_secret));
  expect(output, isNotNull);
  expect(latin1.decode(output!), isNot(contains(_secret)));
  expect(output.length, lessThan(input.length));
}

void _expectSamePixels(Uint8List input, Uint8List output) {
  expect(
    decodeImage(output)!.getBytes(),
    orderedEquals(decodeImage(input)!.getBytes()),
  );
}

void main() {
  test('strips jpeg metadata without touching the picture', () {
    final input = _jpegWithMetadata();
    final output = stripImageMetadata(input);
    _expectClean(input, output);
    _expectSamePixels(input, output!);
    expect(latin1.decode(output), contains('ICC_PROFILE'));
    expect(latin1.decode(output), isNot(contains('Exif')));
  });

  test('keeps only the orientation of rotated jpegs', () {
    final input = _jpegWithMetadata(orientation: 6);
    final output = stripImageMetadata(input);
    _expectClean(input, output);
    _expectSamePixels(input, output!);
    expect(decodeImage(output)!.width, 32);

    final exif = decodeJpgExif(output)!;
    expect(exif.imageIfd.orientation, 6);
    expect(exif.imageIfd.keys.length, 1);
  });

  test('strips jpeg metadata after the scan data', () {
    final jpeg = encodeJpg(_picture());
    final input = _join([
      jpeg.sublist(0, jpeg.length - 2),
      _jpegSegment(0xFE, _secret.codeUnits),
      const [0xFF, 0xD9],
    ]);
    final output = stripImageMetadata(input);
    _expectClean(input, output);
    _expectSamePixels(input, output!);
  });

  test('strips png metadata', () {
    final png = encodePng(_picture());
    const headerEnd = 8 + 25;
    final input = _join([
      png.sublist(0, headerEnd),
      _pngChunk('eXIf', _secret.codeUnits),
      _pngChunk('tEXt', _secret.codeUnits),
      png.sublist(headerEnd),
      _secret.codeUnits,
    ]);
    final output = stripImageMetadata(input);
    _expectClean(input, output);
    _expectSamePixels(input, output!);
  });

  test('strips webp metadata', () {
    final image = _webpChunk('VP8L', const [1, 2, 3]);
    final header = [0x1C, 0, 0, 0, 47, 0, 0, 31, 0, 0];
    final input = _webp([
      _webpChunk('VP8X', header),
      image,
      _webpChunk('EXIF', _secret.codeUnits),
      _webpChunk('XMP ', _secret.codeUnits),
    ]);
    final output = stripImageMetadata(input);
    _expectClean(input, output);
    // Only the alpha flag remains.
    final expected = _webp([
      _webpChunk('VP8X', [0x10, ...header.skip(1)]),
      image,
    ]);
    expect(output, orderedEquals(expected));
  });

  test('rejects truncated and unsupported files', () {
    final files = [
      encodeJpg(_picture()),
      encodePng(_picture()),
      _webp([
        _webpChunk('VP8L', const [1, 2, 3]),
      ]),
    ];
    for (final file in files) {
      for (var length = 0; length < file.length; length++) {
        expect(stripImageMetadata(file.sublist(0, length)), isNull);
      }
    }
    expect(stripImageMetadata(encodeGif(_picture())), isNull);
  });

  test('exif cleaner does not re-encode jpegs', () {
    final input = _jpegWithMetadata();
    expect(
      ExifCleaner.removeExifData(input),
      orderedEquals(stripImageMetadata(input)!),
    );
  });
}
