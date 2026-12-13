import 'dart:typed_data';

/// Rebuilds the Ogg timeline from Opus packets, ignoring MediaMuxer's
/// start timestamps and allowing a missing final EOS flag.
Uint8List? remuxOggOpus(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  final packet = BytesBuilder(copy: false);
  _OggWriter? writer;
  var sequence = 0;
  var packets = 0;
  var offset = 0;
  while (offset < bytes.length) {
    if (bytes.length - offset < 27 ||
        data.getUint32(offset) != 0x4f676753 ||
        bytes[offset + 4] != 0) {
      return null;
    }
    final flags = bytes[offset + 5];
    final serial = data.getUint32(offset + 14, Endian.little);
    writer ??= _OggWriter(serial);
    if (serial != writer.serial ||
        data.getUint32(offset + 18, Endian.little) != sequence ||
        flags > 7 ||
        (flags & 2 != 0) != (sequence == 0) ||
        (flags & 1 != 0) != packet.isNotEmpty) {
      return null;
    }
    sequence++;
    final table = offset + 27;
    var body = table + bytes[offset + 26];
    if (body > bytes.length) return null;
    final lacing = Uint8List.sublistView(bytes, table, body);
    var end = body;
    for (final size in lacing) {
      end += size;
    }
    if (end > bytes.length ||
        (flags & 4 != 0 && end != bytes.length) ||
        _crc(Uint8List.sublistView(bytes, offset, end)) !=
            data.getUint32(offset + 22, Endian.little)) {
      return null;
    }
    for (final size in lacing) {
      packet.add(Uint8List.sublistView(bytes, body, body + size));
      body += size;
      if (size == 255) continue;
      final payload = packet.takeBytes();
      if (packets < 2) {
        final signature = packets == 0 ? 'OpusHead' : 'OpusTags';
        if (payload.length < 8 ||
            String.fromCharCodes(payload, 0, 8) != signature ||
            (packets == 0 && payload.length >= 255 * 255)) {
          return null;
        }
        writer.add(payload, 0);
        writer.flush();
      } else {
        final samples = _packetSamples(payload);
        if (samples == null) return null;
        writer.add(payload, samples);
      }
      packets++;
    }
    offset = end;
  }
  if (packets < 3 || packet.isNotEmpty || writer == null) return null;
  writer.flush(eos: true);
  return writer.output.takeBytes();
}

int? _packetSamples(Uint8List packet) {
  if (packet.isEmpty) return null;
  final config = packet.first >> 3;
  final frameSamples = config < 12
      ? const [480, 960, 1920, 2880][config % 4]
      : config < 16
      ? const [480, 960][config % 2]
      : 120 << (config % 4);
  final code = packet.first & 3;
  var start = 1;
  var end = packet.length;
  var count = code == 0 ? 1 : 2;
  var variable = code == 2;
  if (code == 3) {
    if (end < 2) return null;
    final control = packet[start++];
    count = control & 63;
    variable = control & 128 != 0;
    if (control & 64 != 0) {
      int padding;
      do {
        if (start >= end) return null;
        padding = packet[start++];
        end -= padding == 255 ? 254 : padding;
      } while (padding == 255);
    }
  }
  final samples = count * frameSamples;
  if (samples == 0 || samples > 5760 || start > end) return null;

  // VBR packets encode all frame lengths except the last.
  if (variable) {
    for (var i = 1; i < count; i++) {
      if (start >= end) return null;
      var length = packet[start++];
      if (length >= 252) {
        if (start >= end) return null;
        length += 4 * packet[start++];
      }
      end -= length;
    }
    if (end < start || end - start > 1275) return null;
  } else if ((end - start) % count != 0 || end - start > count * 1275) {
    return null;
  }
  return samples;
}

class _OggWriter {
  _OggWriter(this.serial);

  final int serial;
  final output = BytesBuilder(copy: false);
  final _lacing = <int>[];
  final _body = BytesBuilder(copy: false);
  var _sequence = 0;
  var _total = 0;
  var _samples = 0;
  var _continued = false;
  var _granule = -1;

  void add(Uint8List packet, int samples) {
    final segments = packet.length ~/ 255 + 1;
    if (_lacing.isNotEmpty &&
        (_samples + samples > 48000 || _lacing.length + segments > 255)) {
      flush();
    }
    var offset = 0;
    while (packet.length - offset >= 255 * 255) {
      _lacing.addAll(List.filled(255, 255));
      _body.add(Uint8List.sublistView(packet, offset, offset + 255 * 255));
      offset += 255 * 255;
      flush();
      _continued = true;
    }
    _lacing.addAll(List.filled((packet.length - offset) ~/ 255, 255));
    _lacing.add(packet.length % 255);
    _body.add(Uint8List.sublistView(packet, offset));
    _samples += samples;
    _total += samples;
    _granule = _total;
  }

  void flush({bool eos = false}) {
    final page = Uint8List(27 + _lacing.length + _body.length);
    final data = ByteData.sublistView(page);
    data.setUint32(0, 0x4f676753);
    page[5] = (_continued ? 1 : 0) | (_sequence == 0 ? 2 : 0) | (eos ? 4 : 0);
    data.setInt64(6, _granule, Endian.little);
    data.setUint32(14, serial, Endian.little);
    data.setUint32(18, _sequence++, Endian.little);
    page[26] = _lacing.length;
    page.setAll(27, _lacing);
    page.setAll(27 + _lacing.length, _body.takeBytes());
    data.setUint32(22, _crc(page), Endian.little);
    output.add(page);
    _lacing.clear();
    _samples = 0;
    _granule = -1;
    _continued = false;
  }
}

final _crcTable = List.generate(256, (index) {
  var value = index << 24;
  for (var bit = 0; bit < 8; bit++) {
    value = (value << 1) ^ (value & 0x80000000 == 0 ? 0 : 0x04c11db7);
  }
  return value & 0xffffffff;
});

int _crc(Uint8List page) {
  var crc = 0;
  for (var i = 0; i < page.length; i++) {
    final byte = i >= 22 && i < 26 ? 0 : page[i];
    crc = ((crc << 8) & 0xffffffff) ^ _crcTable[(crc >> 24) ^ byte];
  }
  return crc;
}
