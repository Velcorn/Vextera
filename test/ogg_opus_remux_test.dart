import 'dart:typed_data';

import 'package:extera_next/utils/ogg_opus_remux.dart';
import 'package:flutter_test/flutter_test.dart';

final _head = [...'OpusHead'.codeUnits, 1, 1, 56, 1, 128, 187, 0, 0, 0, 0, 0];
final _tags = [...'OpusTags'.codeUnits, ...List.filled(8, 0)];

int _checksum(Uint8List page) {
  var crc = 0;
  for (final byte in page) {
    crc ^= byte << 24;
    for (var i = 0; i < 8; i++) {
      crc = ((crc << 1) ^ (crc >> 31 == 1 ? 0x04c11db7 : 0)) & 0xffffffff;
    }
  }
  return crc;
}

Uint8List _page(
  int sequence,
  List<int> body, {
  int flags = 0,
  int granule = 0,
  int serial = 123,
  bool partial = false,
}) {
  final lace = [
    ...List.filled(body.length ~/ 255, 255),
    if (!partial) body.length % 255,
  ];
  final page = Uint8List.fromList([
    ...'OggS'.codeUnits,
    0,
    flags,
    ...List.filled(20, 0),
    lace.length,
    ...lace,
    ...body,
  ]);
  final data = ByteData.sublistView(page);
  data.setInt64(6, granule, Endian.little);
  data.setUint32(14, serial, Endian.little);
  data.setUint32(18, sequence, Endian.little);
  data.setUint32(22, _checksum(page), Endian.little);
  return page;
}

Uint8List _stream(List<List<int>> audio) => Uint8List.fromList([
  ..._page(0, _head, flags: 2),
  ..._page(1, _tags),
  for (final (index, packet) in audio.indexed)
    ..._page(index + 2, packet, granule: index * 960),
]);

void _verify(
  Uint8List bytes,
  List<int> granules,
  List<int> flags,
  List<List<int>> packets,
) {
  final actual = <List<int>>[];
  final packet = BytesBuilder();
  var offset = 0;
  for (var i = 0; i < granules.length; i++) {
    final table = offset + 27;
    var pos = table + bytes[offset + 26];
    final lace = bytes.sublist(table, pos);
    for (final size in lace) {
      packet.add(bytes.sublist(pos, pos + size));
      pos += size;
      if (size < 255) actual.add(packet.takeBytes());
    }
    final page = bytes.sublist(offset, pos);
    final data = ByteData.sublistView(page);
    expect(page.take(4), 'OggS'.codeUnits);
    expect(page[5], flags[i]);
    expect(data.getInt64(6, Endian.little), granules[i]);
    expect(data.getUint32(14, Endian.little), 123);
    expect(data.getUint32(18, Endian.little), i);
    final crc = data.getUint32(22, Endian.little);
    data.setUint32(22, 0, Endian.little);
    expect(_checksum(page), crc);
    offset = pos;
  }
  expect(offset, bytes.length);
  expect(packet.isEmpty, isTrue);
  expect(actual, packets);
}

void main() {
  test('packs MediaMuxer packets and timestamps their decoded ends', () {
    final audio = [
      for (var i = 0; i < 60; i++) [0xf8, i],
      [0x10, 1],
      [0xfb, 3, 1, 2, 3],
    ];
    final output = remuxOggOpus(_stream(audio))!;
    _verify(output, [0, 0, 48000, 65 * 960], [2, 0, 0, 4], [
      _head,
      _tags,
      ...audio,
    ]);
  });

  test('continues a large comment and terminates exact multiples of 255', () {
    final tags = [..._tags, ...List.filled(65025 - _tags.length, 0)];
    final audio = [0xf8, ...List.filled(254, 1)];
    final input = Uint8List.fromList([
      ..._page(0, _head, flags: 2),
      ..._page(1, tags, partial: true, granule: -1),
      ..._page(2, [], flags: 1),
      ..._page(3, audio, partial: true, granule: -1),
      ..._page(4, [], flags: 5),
    ]);
    _verify(remuxOggOpus(input)!, [0, -1, 0, 960], [2, 0, 1, 4], [
      _head,
      tags,
      audio,
    ]);
  });

  test('handles SILK, hybrid, CELT and both two-frame codes', () {
    final audio = [
      [0x18],
      [0x61, 1, 2],
      [0x82, 1, 2, 3],
      [0x88],
    ];
    _verify(remuxOggOpus(_stream(audio))!, [0, 0, 4320], [2, 0, 4], [
      _head,
      _tags,
      ...audio,
    ]);
  });

  test('limits pages to 255 lacing values', () {
    final audio = List.generate(130, (i) => [0x80, ...List.filled(254, i)]);
    _verify(
      remuxOggOpus(_stream(audio))!,
      [0, 0, 127 * 120, 130 * 120],
      [2, 0, 0, 4],
      [_head, _tags, ...audio],
    );
  });

  test('rejects invalid pages, headers, streams and packets', () {
    final headers = _stream([]);
    final corrupt = _stream([
      [0xf8],
    ])..last = 0;
    for (final input in [
      [1, 2, 3],
      [
        ..._page(0, 'not opus'.codeUnits, flags: 2),
        ..._page(1, _tags),
        ..._page(2, [0]),
      ],
      [
        ..._page(0, _head, flags: 2),
        ..._page(1, _head),
        ..._page(2, [0]),
      ],
      headers,
      corrupt,
      corrupt.sublist(0, corrupt.length - 1),
      [
        ...headers,
        ..._page(2, [0], serial: 321),
      ],
      [
        ...headers,
        ..._page(2, [0], flags: 1),
      ],
      [
        ...headers,
        ..._page(3, [0]),
      ],
      for (final packet in <List<int>>[
        [],
        [3],
        [3, 0],
        [3, 13],
        [1, 0],
        [2, 5],
        [3, 65, 255],
      ])
        _stream([packet]),
    ]) {
      expect(remuxOggOpus(Uint8List.fromList(input)), isNull);
    }
  });
}
