import 'dart:typed_data';

import 'contiguous_multiline_tokens.dart';

/// Collects the tokens of lines, and joins those of lines that follow each
/// other.
class ContiguousMultilineTokensBuilder {
  /// Reads what [serialize] has written.
  static List<ContiguousMultilineTokens> deserialize(Uint8List buff) {
    final count = ByteData.sublistView(buff).getUint32(0);
    var offset = 4;
    final result = <ContiguousMultilineTokens>[];
    for (var i = 0; i < count; i++) {
      final (:tokens, :end) = ContiguousMultilineTokens.deserialize(
        buff,
        offset,
      );
      result.add(tokens);
      offset = end;
    }
    return result;
  }

  final List<ContiguousMultilineTokens> _tokens = [];

  void add(int lineNumber, Uint32List lineTokens) {
    if (_tokens.lastOrNull case final last?
        when last.endLineNumber + 1 == lineNumber) {
      last.appendLineTokens(lineTokens);
      return;
    }
    _tokens.add(ContiguousMultilineTokens(lineNumber, [lineTokens]));
  }

  List<ContiguousMultilineTokens> finalize() => _tokens;

  Uint8List serialize() {
    final result = Uint8List(_serializeSize);
    _serialize(result);
    return result;
  }

  int get _serializeSize => _tokens.fold(
    4, // 4 bytes for the count
    (size, tokens) => size + tokens.serializeSize,
  );

  void _serialize(Uint8List destination) {
    ByteData.sublistView(destination).setUint32(0, _tokens.length);
    var offset = 4;
    for (final tokens in _tokens) {
      offset = tokens.serialize(destination, offset);
    }
  }
}
