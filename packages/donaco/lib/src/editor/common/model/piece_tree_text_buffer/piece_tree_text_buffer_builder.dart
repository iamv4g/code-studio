import '../../../../base/common/char_code.dart';
import '../../../../base/common/strings.dart' as strings;
import '../../model.dart';
import 'piece_tree_base.dart';
import 'piece_tree_text_buffer.dart';

final RegExp _lineEnding = RegExp(r'\r\n|\r|\n');

/// Makes text buffers of the chunks that a [PieceTreeTextBufferBuilder] got.
class PieceTreeTextBufferFactory._(
  final List<TextChunk> _chunks, {
  required final String _bom,
  required final int _cr,
  required final int _lf,
  required final int _crlf,
  required final bool _containsRtl,
  required final bool _containsUnusualLineTerminators,
  required final bool _isBasicAscii,
  required final bool _normalizeEol,
}) implements ITextBufferFactory {
  String _eol(DefaultEndOfLine defaultEol) {
    final totalEolCount = _cr + _lf + _crlf;
    final totalCrCount = _cr + _crlf;
    if (totalEolCount == 0) {
      // This is an empty file or a file with precisely one line
      return defaultEol == .lf ? '\n' : '\r\n';
    }
    // `\r\n` if more than half of the file contains \r\n ending lines, `\n` if
    // at least one line more ends in \n
    return totalCrCount > totalEolCount / 2 ? '\r\n' : '\n';
  }

  @override
  PieceTreeTextBuffer create(DefaultEndOfLine defaultEol) {
    final eol = _eol(defaultEol);
    final hasOtherEol = _cr > 0 || (eol == '\n' ? _crlf : _lf) > 0;
    final pieceTree = PieceTreeBase(
      _normalizeEol && hasOtherEol
          ? [
              for (final chunk in _chunks)
                TextChunk.of(chunk.text.replaceAll(_lineEnding, eol)),
            ]
          : _chunks,
      eol,
      eolNormalized: _normalizeEol,
    );
    return PieceTreeTextBuffer(
      pieceTree,
      bom: _bom,
      containsRtl: _containsRtl,
      containsUnusualLineTerminators: _containsUnusualLineTerminators,
      isBasicAscii: _isBasicAscii,
    );
  }

  @override
  String getFirstLineText(int lengthLimit) {
    final text = _chunks.first.text;
    return (text.length > lengthLimit ? text.substring(0, lengthLimit) : text)
        .split(_lineEnding)
        .first;
  }
}

/// Collects the parts of a text, such as those read from a file.
class PieceTreeTextBufferBuilder implements ITextBufferBuilder {
  final List<TextChunk> _chunks = [];
  String _bom = '';

  /// A `\r` or a high surrogate at the end of the last chunk, which belongs to
  /// what comes next.
  String _heldBack = '';

  int _cr = 0;
  int _lf = 0;
  int _crlf = 0;
  bool _containsRtl = false;
  bool _containsUnusualLineTerminators = false;
  bool _isBasicAscii = true;

  @override
  void acceptChunk(String chunk) {
    if (chunk.isEmpty) {
      return;
    }

    if (_chunks.isEmpty && strings.startsWithUtf8Bom(chunk)) {
      _bom = strings.utf8BomCharacter;
      chunk = chunk.substring(1);
    }

    var heldBack = '';
    if (chunk.isNotEmpty) {
      final lastChar = chunk.codeUnitAt(chunk.length - 1);
      if (lastChar == CharCode.carriageReturn ||
          strings.isHighSurrogate(lastChar)) {
        // last character is \r or a high surrogate => keep it back
        heldBack = chunk[chunk.length - 1];
        chunk = chunk.substring(0, chunk.length - 1);
      }
    }
    if (chunk.isNotEmpty) {
      _addChunk(_heldBack + chunk);
    }
    _heldBack = heldBack;
  }

  void _addChunk(String chunk) {
    final lineStarts = createLineStarts(chunk);

    _chunks.add(TextChunk(chunk, lineStarts.lineStarts));
    _cr += lineStarts.cr;
    _lf += lineStarts.lf;
    _crlf += lineStarts.crlf;

    if (!lineStarts.isBasicAscii) {
      // this chunk contains non basic ASCII characters
      _isBasicAscii = false;
      _containsRtl = _containsRtl || strings.containsRtl(chunk);
      _containsUnusualLineTerminators =
          _containsUnusualLineTerminators ||
          strings.containsUnusualLineTerminators(chunk);
    }
  }

  @override
  PieceTreeTextBufferFactory finish({bool normalizeEol = true}) {
    if (_chunks.isEmpty) {
      _addChunk(_heldBack);
    }

    if (_heldBack.isNotEmpty) {
      // recreate last chunk
      _chunks.last = TextChunk.of(_chunks.last.text + _heldBack);
      if (_heldBack == '\r') {
        _cr++;
      }
      _heldBack = '';
    }

    return PieceTreeTextBufferFactory._(
      _chunks,
      bom: _bom,
      cr: _cr,
      lf: _lf,
      crlf: _crlf,
      containsRtl: _containsRtl,
      containsUnusualLineTerminators: _containsUnusualLineTerminators,
      isBasicAscii: _isBasicAscii,
      normalizeEol: normalizeEol,
    );
  }
}
