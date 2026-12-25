import 'dart:typed_data';

import '../../../base/common/char_code.dart';
import '../../../base/common/strings.dart';

/// Whether this was compiled to JavaScript, where another list is fast.
const _kIsJavaScript = bool.fromEnvironment('dart.tool.dart2js');

/// Reads [len] code units from [source], which start at the byte [offset].
///
/// It takes a [ByteData], because to make one for each text takes longer than
/// the rest on the web.
///
/// Replaces lone surrogates with U+FFFD, unless the text starts with a byte
/// order mark: upstream's decoder does the first, and is not used in the
/// second case, because it would drop the mark.
String decodeUtf16Le(ByteData source, int offset, int len) {
  // Most texts only have characters of one byte. String.fromCharCodes takes such
  // a list much faster than one of two bytes.
  final bytes = Uint8List(len);
  for (var i = 0; i < len; i++) {
    final unit = source.getUint16(offset + 2 * i, Endian.little);
    if (unit > 0xff) {
      return _decodeWideUtf16Le(source, offset, len);
    }
    bytes[i] = unit;
  }
  return String.fromCharCodes(bytes);
}

String _decodeWideUtf16Le(ByteData source, int offset, int len) {
  // String.fromCharCodes is slow for a Uint16List in JavaScript, and for a plain
  // list elsewhere.
  final units = _kIsJavaScript ? List.filled(len, 0) : Uint16List(len);
  for (var i = 0; i < len; i++) {
    units[i] = source.getUint16(offset + 2 * i, Endian.little);
  }
  if (units[0] != CharCode.utf8Bom && units[0] != 0xfffe) {
    for (var i = 0; i < len; i++) {
      if (isHighSurrogate(units[i]) &&
          i + 1 < len &&
          isLowSurrogate(units[i + 1])) {
        i++;
      } else if (isHighSurrogate(units[i]) || isLowSurrogate(units[i])) {
        units[i] = 0xfffd;
      }
    }
  }
  return String.fromCharCodes(units);
}
