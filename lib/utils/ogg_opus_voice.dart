import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';

/// Whether [bytes] is an actual Ogg Opus audio stream, as produced by voice
/// note recorders. Only the first Ogg page is inspected: its first packet
/// must be a complete, well-formed OpusHead (RFC 7845).
///
/// Speech cannot be inferred from the container metadata, so every valid
/// Ogg Opus stream counts, including stereo music. Arbitrary Ogg files of
/// other codecs and non-Ogg audio are rejected.
bool isOggOpus(Uint8List bytes) {
  // 27 bytes of Ogg page header, one lacing value and the 19 bytes of a
  // minimal OpusHead packet.
  if (bytes.length < 27 + 1 + 19) return false;
  final data = ByteData.sublistView(bytes);
  if (data.getUint32(0) != 0x4f676753 || bytes[4] != 0) return false; // OggS
  final lacingCount = bytes[26];
  final packetLength = lacingCount < 1 ? 0 : bytes[27];
  // OpusHead always fits into the first page and never continues into the
  // next one (it is much smaller than 255 bytes).
  if (packetLength == 255 || packetLength < 19) return false;
  final headStart = 27 + lacingCount;
  final headEnd = headStart + packetLength;
  if (headEnd > bytes.length) return false;
  final head = Uint8List.sublistView(bytes, headStart, headEnd);
  return String.fromCharCodes(head, 0, 8) == 'OpusHead' &&
      head[8] == 1 && // version
      head[9] > 0; // channel count
}

/// The extra event content keys that turn an audio attachment into a voice
/// message (MSC3245). Duration and waveform are only included when already
/// known, following the voice message conventions of MSC3245/MSC1767.
Map<String, dynamic> voiceMessageExtraContent({
  int? duration,
  List<int>? waveform,
}) => {
  'org.matrix.msc3245.voice': {},
  if (duration != null || waveform != null)
    'org.matrix.msc1767.audio': {'duration': ?duration, 'waveform': ?waveform},
};

/// Reads at most [limit] bytes from the start of [file] without loading the
/// whole file into memory. Shorter files yield a shorter result, and streams
/// delivering the prefix in several chunks are accumulated.
Future<Uint8List> readPrefix(XFile file, int limit) async {
  final length = await file.length();
  final end = length < limit ? length : limit;
  final builder = BytesBuilder(copy: false);
  await for (final chunk in file.openRead(0, end)) {
    builder.add(chunk);
    if (builder.length >= limit) break;
  }
  return builder.toBytes();
}

/// The MIME type for Ogg Opus files the mime package cannot resolve: the
/// `.opus` extension is unknown to it, so real recordings picked or dropped
/// without a platform MIME type would neither show the voice message toggle
/// nor be sent as audio. `.ogg` and `.oga` are already covered.
String? fallbackAudioMimeType(XFile file) =>
    (file.path.toLowerCase().endsWith('.opus') ||
        file.name.toLowerCase().endsWith('.opus'))
    ? 'audio/ogg'
    : null;
