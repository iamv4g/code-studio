import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

PieceTreeTextBufferFactory _factory(
  List<String> chunks, {
  bool normalizeEol = true,
}) {
  final builder = PieceTreeTextBufferBuilder();
  chunks.forEach(builder.acceptChunk);
  return builder.finish(normalizeEol: normalizeEol);
}

void main() {
  group('PieceTreeTextBufferBuilder', () {
    String text(List<String> chunks, {bool normalizeEol = false}) => _factory(
      chunks,
      normalizeEol: normalizeEol,
    ).create(.lf).pieceTree.getLinesRawContent();

    test('joins the chunks', () {
      expect(text(['ab', '', 'c\n', 'd']), 'abc\nd');
      expect(text([]), '');
      expect(text(['']), '');
    });

    test('takes a byte order mark from the first chunk only', () {
      final factory = _factory(['\ufeffab', '\ufeffc'], normalizeEol: false);
      expect(factory.create(.lf).bom, '\ufeff');
      expect(factory.create(.lf).pieceTree.getLinesRawContent(), 'ab\ufeffc');
      expect(_factory(['ab']).create(.lf).bom, '');
      expect(_factory(['\ufeff']).create(.lf).bom, '\ufeff');
      expect(text(['\ufeff']), '');
      expect(text(['\ufeff', 'a']), 'a');
    });

    test('keeps a line ending in one piece', () {
      final factory = _factory(['a\r', '\nb'], normalizeEol: false);
      final tree = factory.create(.lf).pieceTree;
      expect(tree.eol, '\r\n');
      expect(tree.getLinesRawContent(), 'a\r\nb');
      expect(tree.getLinesContent(), ['a', 'b']);
      expect([for (final node in tree.tree.nodes) node.piece.length], [1, 3]);
    });

    test('keeps a surrogate pair in one piece', () {
      final tree = _factory(['a\ud83d', '\ude00b']).create(.lf).pieceTree;
      expect(tree.getLinesRawContent(), 'a😀b');
      expect([for (final node in tree.tree.nodes) node.piece.length], [1, 3]);
    });

    test('adds what was held back to the last chunk', () {
      expect(text(['a\r']), 'a\r');
      expect(text(['a\ud83d']), 'a\ud83d');
      expect(_factory(['a\r']).create(.crlf).pieceTree.lineCount, 2);
      expect(text(['\ud83d']), '\ud83d\ud83d', reason: 'as upstream');
      expect(text(['\r']), '\r\r', reason: 'as upstream');
    });

    test('normalizes line endings if nothing else is said', () {
      final builder = PieceTreeTextBufferBuilder()..acceptChunk('a\r\nb\nc\n');
      final tree = builder.finish().create(.lf).pieceTree;
      expect(tree.getLinesRawContent(), 'a\nb\nc\n');
    });

    test('can be finished only once with something held back', () {
      final builder = PieceTreeTextBufferBuilder()..acceptChunk('a\r');
      for (var i = 0; i < 2; i++) {
        final tree = builder.finish(normalizeEol: false).create(.lf).pieceTree;
        expect(tree.getLinesRawContent(), 'a\r');
      }
    });

    test('sees what the text contains', () {
      (bool, bool, bool) flags(List<String> chunks) {
        final buffer = _factory(chunks).create(.lf);
        return (
          !buffer.mightContainNonBasicAscii,
          buffer.mightContainRtl,
          buffer.mightContainUnusualLineTerminators,
        );
      }

      expect(flags(['a\tb\r\n~ ']), (true, false, false));
      expect(flags(['a', 'é']), (false, false, false));
      expect(flags(['\u05d0', 'a', 'é']), (false, true, false));
      expect(flags(['\u2028', 'a', 'é']), (false, false, true));
      expect(flags(['\x1f']), (false, false, false));
      expect(flags(['\x7f']), (false, false, false));
    });
  });

  group('PieceTreeTextBufferFactory', () {
    String eol(String text, {bool crlf = false}) =>
        _factory([text]).create(crlf ? .crlf : .lf).pieceTree.eol;

    test('takes the default line ending only without a line ending', () {
      expect(eol('a'), '\n');
      expect(eol('a', crlf: true), '\r\n');
      expect(eol('a\nb', crlf: true), '\n');
      expect(eol('a\r\nb'), '\r\n');
    });

    test(r'takes \r\n if more than half of the line endings have a \r', () {
      expect(eol('\r\n\n'), '\n');
      expect(eol('\r\n\n\r\n'), '\r\n');
      expect(eol('\r\r\n\n'), '\r\n');
      expect(eol('\r'), '\r\n');
    });

    test('replaces other line endings only if asked', () {
      const mixed = 'a\r\nb\nc\rd\r\n';
      expect(
        _factory([mixed]).create(.lf).pieceTree.getLinesRawContent(),
        'a\r\nb\r\nc\r\nd\r\n',
      );
      expect(
        _factory([
          mixed,
        ], normalizeEol: false).create(.lf).pieceTree.getLinesRawContent(),
        mixed,
      );
      for (final text in ['a\nb\r\nc\n', 'a\nb\rc\n']) {
        expect(
          _factory([text]).create(.lf).pieceTree.getLinesRawContent(),
          'a\nb\nc\n',
        );
      }
    });

    test('makes any number of trees', () {
      final factory = _factory(['a\r\nb\n']);
      expect(factory.create(.lf).pieceTree.getLinesRawContent(), 'a\nb\n');
      expect(factory.create(.lf).pieceTree.getLinesRawContent(), 'a\nb\n');
    });

    test('gives the start of the first line', () {
      expect(_factory(['abc\ndef']).getFirstLineText(10), 'abc');
      expect(_factory(['abc\ndef']).getFirstLineText(3), 'abc');
      expect(_factory(['abc\ndef']).getFirstLineText(2), 'ab');
      expect(_factory(['a\r\nb']).getFirstLineText(10), 'a');
      expect(_factory([]).getFirstLineText(10), '');
    });
  });
}
