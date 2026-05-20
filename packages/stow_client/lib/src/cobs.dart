import 'dart:typed_data';

/// Encode [data] using COBS and append a trailing 0x00 frame delimiter.
Uint8List cobsEncode(Uint8List data) {
  final out = BytesBuilder(copy: false);
  // Pre-allocate space for the first code byte at index 0.
  // We'll use a list buffer to mutate the code position in place.
  final buf = <int>[0];
  var codeIdx = 0;
  var code = 1;
  for (final byte in data) {
    if (byte == 0) {
      buf[codeIdx] = code;
      codeIdx = buf.length;
      buf.add(0);
      code = 1;
    } else {
      buf.add(byte);
      code += 1;
      if (code == 0xFF) {
        buf[codeIdx] = 0xFF;
        codeIdx = buf.length;
        buf.add(0);
        code = 1;
      }
    }
  }
  buf[codeIdx] = code;
  buf.add(0);
  out.add(buf);
  return out.takeBytes();
}

/// Decode a COBS-encoded frame. Caller must strip the trailing 0x00 delimiter.
/// Throws [FormatException] on corrupt input.
Uint8List cobsDecode(Uint8List data) {
  if (data.isEmpty) return Uint8List(0);
  final out = BytesBuilder();
  var idx = 0;
  while (idx < data.length) {
    final code = data[idx];
    if (code == 0) {
      throw const FormatException('Unexpected zero byte in COBS data');
    }
    for (var i = 1; i < code; i++) {
      if (idx + i >= data.length) {
        throw const FormatException('COBS data truncated');
      }
      out.addByte(data[idx + i]);
    }
    idx += code;
    if (code < 0xFF && idx < data.length) {
      out.addByte(0);
    }
  }
  return out.takeBytes();
}
