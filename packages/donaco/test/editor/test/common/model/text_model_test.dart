import 'dart:async';

import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/model.dart';
import 'package:donaco/src/editor/common/model/text_model.dart';
import 'package:donaco/src/editor/common/tokens/line_tokens.dart';
import 'package:test/test.dart';

import '../core/test_language_id_codec.dart';

// The upstream tests come with the class TextModel. These are our own.
void main() {
  String valueOf(ITextBufferFactory factory) =>
      factory.create(.lf).getLinesContent().join('|');

  group('createTextBufferFactoryFromStream', () {
    test('joins the chunks, also inside of a line ending', () async {
      final factory = await createTextBufferFactoryFromStream(
        Stream.fromIterable(['a\r', '\nb\ud83d', '\ude00']),
      );
      final buffer = factory.create(.lf);
      expect(buffer.eol, '\r\n');
      expect(buffer.getLinesContent(), ['a', 'b😀']);
    });

    test('keeps the byte order mark of the first chunk', () async {
      final factory = await createTextBufferFactoryFromStream(
        Stream.fromIterable(['\ufeffa', 'b']),
      );
      final buffer = factory.create(.lf);
      expect(buffer.bom, '\ufeff');
      expect(buffer.getLineContent(1), 'ab');
    });

    test('gives an error of the stream on', () async {
      final controller = StreamController<String>()
        ..add('a')
        ..addError(const FormatException('no'))
        ..add('b');
      await expectLater(
        createTextBufferFactoryFromStream(controller.stream),
        throwsFormatException,
      );
      expect(controller.hasListener, isFalse);
      await controller.close();
    });

    test('takes a stream without a text', () async {
      expect(
        valueOf(await createTextBufferFactoryFromStream(const Stream.empty())),
        '',
      );
    });
  });

  test('createTextBufferFactoryFromSnapshot reads to the end', () {
    expect(
      valueOf(
        createTextBufferFactoryFromSnapshot(_Snapshot(['a', '', 'b\n', 'c'])),
      ),
      'ab|c',
    );
    expect(valueOf(createTextBufferFactoryFromSnapshot(_Snapshot([]))), '');
  });

  test('indentOfLine counts spaces and tabs', () {
    expect(indentOfLine(''), 0);
    expect(indentOfLine('a \t'), 0);
    expect(indentOfLine(' \t a '), 3);
    expect(indentOfLine('\t\t'), 2);
    expect(indentOfLine('\u00a0a'), 0);
  });

  group('getLineTokensWithInjections', () {
    const red = TokenMetadata(3 << kForegroundOffset);
    const blue = TokenMetadata(5 << kForegroundOffset);
    final tokens = LineTokens.fromTextAndMetadata(const [
      (text: 'ab', metadata: red),
      (text: 'c', metadata: blue),
    ], TestLanguageIdCodec());

    List<(String, int)> describe(LineTokens tokens) => [
      for (var i = 0; i < tokens.count; i++)
        (tokens.getTokenText(i), tokens.getMetadata(i) as int),
    ];

    test('returns the tokens of a line without injected texts', () {
      expect(getLineTokensWithInjections(tokens, null, null), same(tokens));
      expect(getLineTokensWithInjections(tokens, [], []), same(tokens));
    });

    test('puts each text at its offset', () {
      final result = getLineTokensWithInjections(
        tokens,
        [
          const InjectedTextOptions(content: 'x'),
          InjectedTextOptions(
            content: 'yz!',
            tokens: TokenArray([
              const TokenInfo(1, blue),
              const TokenInfo(2, red),
            ]),
          ),
        ],
        [1, 3],
      );
      expect(result.lineContent, 'axbcyz!');
      expect(describe(result), [
        ('a', red as int),
        ('x', LineTokens.defaultTokenMetadata as int),
        ('b', red as int),
        ('c', blue as int),
        ('y', blue as int),
        ('z!', red as int),
      ]);
    });
  });
}

class _Snapshot(final List<String> _chunks) implements ITextSnapshot {
  int _index = 0;

  @override
  String? read() => _index < _chunks.length ? _chunks[_index++] : null;
}
