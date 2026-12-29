import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/utils/ogg_opus_voice.dart';

List<int> _opusHead({int channels = 1, int version = 1}) => [
  ...'OpusHead'.codeUnits,
  version,
  channels,
  56, 1, // pre-skip
  128, 187, 0, 0, // 48 kHz input sample rate
  0, 0, // output gain
  0, // channel mapping family
];

Uint8List _oggPage(int flags, int granule, List<int> body) {
  final page = Uint8List.fromList([
    ...'OggS'.codeUnits,
    0,
    flags,
    ...List.filled(20, 0),
    1,
    body.length,
    ...body,
  ]);
  ByteData.sublistView(page).setInt64(6, granule, Endian.little);
  return page;
}

Uint8List _oggOpusStream({int channels = 1}) => Uint8List.fromList([
  ..._oggPage(2, 0, _opusHead(channels: channels)),
  ..._oggPage(0, 0, [...'OpusTags'.codeUnits, ...List.filled(8, 0)]),
  ..._oggPage(4, 960, [0xf8, ...List.filled(40, 0)]),
]);

void main() {
  test('accepts mono and stereo Ogg Opus streams', () {
    expect(isOggOpus(_oggOpusStream()), isTrue);
    expect(isOggOpus(_oggOpusStream(channels: 2)), isTrue);
  });

  test('only inspects the first page of a longer stream', () {
    final stream = _oggOpusStream();
    final withJunk = Uint8List.fromList([...stream, ...List.filled(600, 0x7f)]);
    expect(isOggOpus(withJunk), isTrue);
  });

  test('rejects other Ogg codecs and non-Ogg audio', () {
    final vorbis = _oggPage(2, 0, [
      0x01,
      ...'vorbis'.codeUnits,
      ...List.filled(30, 0),
    ]);
    expect(isOggOpus(vorbis), isFalse);
    expect(
      isOggOpus(
        Uint8List.fromList([...'ID3'.codeUnits, ...List.filled(300, 0)]),
      ),
      isFalse,
    );
    expect(
      isOggOpus(Uint8List.fromList([0xff, 0xfb, ...List.filled(300, 0)])),
      isFalse,
    );
    expect(
      isOggOpus(
        Uint8List.fromList([...'RIFF'.codeUnits, ...List.filled(300, 0)]),
      ),
      isFalse,
    );
    expect(isOggOpus(Uint8List.fromList(List.filled(300, 0))), isFalse);
  });

  test('rejects truncated or malformed headers', () {
    expect(isOggOpus(Uint8List(0)), isFalse);
    expect(isOggOpus(_oggOpusStream().sublist(0, 40)), isFalse);
    final headPage = _oggPage(2, 0, _opusHead());
    // Cut into the OpusHead packet.
    expect(isOggOpus(headPage.sublist(0, headPage.length - 1)), isFalse);
    expect(isOggOpus(_oggPage(2, 0, _opusHead(version: 2))), isFalse);
    expect(isOggOpus(_oggPage(2, 0, _opusHead(channels: 0))), isFalse);
    // A packet continuing into the next page is not a valid OpusHead page.
    final continued = Uint8List.fromList([
      ...'OggS'.codeUnits,
      0,
      2,
      ...List.filled(20, 0),
      1,
      255,
      ...List.filled(300, 0),
    ]);
    expect(isOggOpus(continued), isFalse);
  });

  test('readPrefix reads a bounded prefix and handles short files', () async {
    final stream = _oggOpusStream();
    final large = XFile.fromData(
      Uint8List.fromList([...stream, ...List.filled(1000, 0x7f)]),
      path: 'voice.ogg',
      name: 'voice.ogg',
    );
    final prefix = await readPrefix(large, 512);
    expect(prefix, hasLength(512));
    expect(prefix, equals((await large.readAsBytes()).sublist(0, 512)));
    expect(isOggOpus(prefix), isTrue);

    final short = XFile.fromData(
      Uint8List.fromList([...stream, ...List.filled(20, 0x7f)]),
      path: 'short.ogg',
      name: 'short.ogg',
    );
    final shortBytes = await short.readAsBytes();
    expect(await readPrefix(short, 512), equals(shortBytes));

    final empty = XFile.fromData(
      Uint8List(0),
      path: 'empty.ogg',
      name: 'empty.ogg',
    );
    expect(await readPrefix(empty, 512), isEmpty);
  });

  test('falls back to audio/ogg for unknown .opus files', () {
    expect(
      fallbackAudioMimeType(
        XFile.fromData(_oggOpusStream(), path: 'note.opus', name: 'note.opus'),
      ),
      'audio/ogg',
    );
    expect(
      fallbackAudioMimeType(
        XFile.fromData(_oggOpusStream(), path: 'NOTE.OPUS', name: 'NOTE.OPUS'),
      ),
      'audio/ogg',
    );
    expect(
      fallbackAudioMimeType(
        XFile.fromData(_oggOpusStream(), path: 'song.ogg', name: 'song.ogg'),
      ),
      isNull,
    );
    expect(
      fallbackAudioMimeType(
        XFile.fromData(Uint8List(10), path: 'doc.pdf', name: 'doc.pdf'),
      ),
      isNull,
    );
  });

  test('voice message content only carries known metadata', () {
    expect(voiceMessageExtraContent(), {'org.matrix.msc3245.voice': {}});
    expect(voiceMessageExtraContent(duration: 1234), {
      'org.matrix.msc3245.voice': {},
      'org.matrix.msc1767.audio': {'duration': 1234},
    });
    expect(voiceMessageExtraContent(duration: 1234, waveform: [1, 2, 3]), {
      'org.matrix.msc3245.voice': {},
      'org.matrix.msc1767.audio': {
        'duration': 1234,
        'waveform': [1, 2, 3],
      },
    });
    expect(voiceMessageExtraContent(waveform: [1, 2, 3]), {
      'org.matrix.msc3245.voice': {},
      'org.matrix.msc1767.audio': {
        'waveform': [1, 2, 3],
      },
    });
  });
}
