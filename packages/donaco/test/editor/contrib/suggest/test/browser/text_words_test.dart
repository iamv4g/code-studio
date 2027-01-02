import 'dart:math';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/text_words.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/common/test_text_model.dart';

/// A definition of words that counts the lines that it reads.
class _Definition() implements Pattern {
  final RegExp _definition = RegExp(r'\w+');
  int lines = 0;

  @override
  Iterable<Match> allMatches(String input, [int start = 0]) {
    lines++;
    return _definition.allMatches(input, start);
  }

  @override
  Match? matchAsPrefix(String input, [int start = 0]) =>
      _definition.matchAsPrefix(input, start);
}

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late _Definition definition;
  setUp(() => definition = _Definition());

  (ITextModel, TextWords) create(List<String> lines, {int limit = 10000}) {
    final text = createTextModel(lines.join('\n'));
    final words = TextWords(text, definition, limit: limit);
    addTearDown(() {
      words.dispose();
      if (!text.isDisposed) text.dispose();
    });
    return (text, words);
  }

  /// How many lines were read for it.
  Future<int> read(TextWords words) async {
    definition.lines = 0;
    expect(await words.read(TimeSlices()), isTrue);
    return definition.lines;
  }

  List<String> wordsOf(ITextModel text) => {
    for (final match in RegExp(r'\w+').allMatches(text.getValue())) match[0]!,
  }.where((word) => int.tryParse(word) == null).toList()..sort();

  void edit(ITextModel text, List<TextReplacement> changes) => text.applyEdits([
    for (final TextReplacement(:range, :text) in changes) .replace(range, text),
  ]);

  List<String> numbered(int count) => [
    for (var i = 1; i <= count; i++) 'line w$i',
  ];

  test('nothing is read before somebody asks, and then once', () async {
    final (_, words) = create(['foo bar', 'foo 12']);
    expect(words.words, isEmpty);
    expect(definition.lines, 0);
    expect(await read(words), 2);
    expect(words.words, ['foo', 'bar']);
    expect(await read(words), 0);
  });

  test('a change reads the lines around it again', () async {
    final (text, words) = create(numbered(5000));
    expect(await read(words), 5000);
    expect(words.words, hasLength(5001));
    edit(text, [const .new(.new(3000, 6, 3000, 11), 'foo')]);
    expect(await read(words), 256);
    expect(words.words, contains('foo'));
    expect(words.words, isNot(contains('w3000')));
    // In the first and in the last one.
    edit(text, [
      const .new(.new(5000, 1, 5000, 5), 'end'),
      const .new(.new(1, 1, 1, 5), 'start'),
    ]);
    expect(await read(words), 256 + 5000 % 256);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('a word goes with the last place', () async {
    final (text, words) = create([...numbered(600), 'foo', 'foo']);
    await read(words);
    edit(text, [const .new(.new(602, 1, 602, 4), '')]);
    await read(words);
    expect(words.words, contains('foo'));
    edit(text, [const .new(.new(601, 1, 601, 4), '')]);
    await read(words);
    expect(words.words, isNot(contains('foo')));
    // It is in many blocks.
    expect(words.words, contains('line'));
  });

  test('nothing more is read when there are enough', () async {
    final (text, words) = create(numbered(5000), limit: 257);
    expect(await read(words), 512);
    expect(words.words, hasLength(513));
    expect(await read(words), 0);
    // What was not read does not matter.
    edit(text, [const .new(.new(100, 1, 512, 1), '')]);
    // The lines that are left, and the next part.
    expect(await read(words), 100 + 256);
    expect(words.words, contains('w512'));
    edit(text, [.new(.new(2, 1, text.lineCount, 1), '')]);
    await read(words);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('a line ends with as many as are wanted', () async {
    final line = [for (var i = 0; i < 9000; i++) 'w$i'].join(' ');
    final (text, words) = create([line, 'foo'], limit: 700);
    expect(await read(words), 1);
    expect(words.words, hasLength(701));
    edit(text, [.new(.new(1, 1, 1, line.length + 1), 'bar')]);
    expect(await read(words), 2);
    expect(words.words, ['bar', 'foo']);
  });

  test('a change that goes past what was read', () async {
    final (text, words) = create(numbered(2000), limit: 300);
    expect(await read(words), 512);
    edit(text, [const .new(.new(2, 1, 1500, 1), 'foo ')]);
    await read(words);
    expect(words.words, hasLength(greaterThan(300)));
    edit(text, [.new(.new(3, 1, text.lineCount, 1), '')]);
    await read(words);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('much that is new does not touch what follows', () async {
    final (text, words) = create(numbered(5000));
    await read(words);
    final more = [for (var i = 0; i < 3000; i++) 'more$i'].join('\n');
    edit(text, [.new(const .new(300, 1, 300, 1), more)]);
    expect(await read(words), 256 + 2999);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('a change in the first line of a part leaves the part before', () async {
    final (text, words) = create(numbered(1000));
    await read(words);
    edit(text, [const .new(.new(257, 1, 257, 1), 'foo ')]);
    expect(words.words, contains('w256'));
    expect(words.words, isNot(contains('w257')));
    expect(await read(words), 256);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('one line more than whole parts is read too', () async {
    final (text, words) = create(numbered(1000));
    await read(words);
    edit(text, [.new(const .new(300, 1, 300, 1), '\n' * 513)]);
    expect(await read(words), 769);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('much that is new is read only if it is needed', () async {
    final (text, words) = create(numbered(1000), limit: 900);
    await read(words);
    final more = [for (var i = 0; i < 3000; i++) 'more$i'].join('\n');
    edit(text, [.new(const .new(300, 1, 300, 1), more)]);
    // 744 words are left, and one part has what is missing.
    expect(await read(words), 256);
    // What the user types there is read.
    edit(text, [const .new(.new(2000, 1, 2000, 1), 'typed ')]);
    expect(await read(words), 256);
    expect(words.words, contains('typed'));
  });

  test('another line ending changes nothing', () async {
    final (text, words) = create(numbered(1000));
    await read(words);
    text.setEol(.crlf);
    expect(await read(words), 0);
  });

  test('as much as two parts stays one', () async {
    final (text, words) = create(numbered(1000));
    await read(words);
    edit(text, [.new(const .new(300, 1, 300, 1), '\n' * 256)]);
    expect(await read(words), 512);
    edit(text, [const .new(.new(300, 1, 300, 1), 'foo')]);
    expect(await read(words), 512);
    edit(text, [const .new(.new(300, 1, 300, 1), '\n')]);
    expect(await read(words), 513);
    edit(text, [const .new(.new(300, 1, 300, 1), 'foo')]);
    expect(await read(words), 256);
  });

  test('many changes at once', () async {
    final (text, words) = create(numbered(3000));
    List<TextReplacement> changes(int count) => [
      for (var line = count; line > 0; line--)
        .new(.new(line, 1, line, 5), 'foo$line'),
    ];
    await read(words);
    edit(text, changes(999));
    expect(await read(words), 1024);
    expect(words.words.toList()..sort(), wordsOf(text));
    edit(text, changes(1500));
    await read(words);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('another value', () async {
    final (text, words) = create(numbered(300));
    await read(words);
    text.setValue('bar');
    expect(words.words, isEmpty);
    expect(await read(words), 1);
    expect(words.words, ['bar']);
  });

  test('one who hears of a change first gets the new words', () async {
    final text = createTextModel(numbered(1000).join('\n'));
    addTearDown(text.dispose);
    late TextWords words;
    Future<bool>? answer;
    final listener = text.onDidChangeContent.listen((_) {
      answer = words.read(TimeSlices());
    });
    addTearDown(listener.dispose);
    words = TextWords(text, definition, limit: 10000);
    addTearDown(words.dispose);
    await read(words);
    edit(text, [const .new(.new(1, 1, 400, 1), 'foo ')]);
    expect(await answer, isTrue);
    expect(words.words.toList()..sort(), wordsOf(text));
    // The event of the change itself came after that, and takes nothing away.
    expect(await read(words), 0);
    listener.dispose();
    edit(text, [const .new(.new(300, 1, 300, 1), 'bar ')]);
    expect(await read(words), 256);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  test('one who asks between two changes of one event', () async {
    final (text, words) = create(numbered(2000));
    await read(words);
    Future<bool>? answer;
    text.pushEditOperations(
      const [],
      [const .replace(.new(1, 1, 300, 1), 'foo ')],
      (_) {
        answer = words.read(TimeSlices());
        edit(text, [const .new(.new(600, 1, 600, 1), 'bar ')]);
        return null;
      },
    );
    expect(await answer, isTrue);
    await read(words);
    expect(words.words.toList()..sort(), wordsOf(text));
    edit(text, [const .new(.new(900, 1, 900, 1), 'baz ')]);
    expect(await read(words), 256);
    expect(words.words.toList()..sort(), wordsOf(text));
  });

  group('in slices', () {
    final short1000 = [for (var i = 0; i < 1000; i++) 'w$i'];

    /// Each is over at once.
    TimeSlices short() => TimeSlices(length: Duration.zero);

    test('a long line too, and a change begins it anew', () async {
      final line = [for (var i = 0; i < 2000; i++) 'w$i'].join(' ');
      final (text, words) = create([line]);
      final answer = words.read(short());
      expect(words.words, isEmpty);
      text.setValue('foo');
      expect(await answer, isTrue);
      expect(words.words, ['foo']);
    });

    test('numbers and signs too', () async {
      for (final part in ['1,', ' ']) {
        final (text, words) = create([part * 100000]);
        final answer = words.read(short());
        text.setValue('foo');
        expect(await answer, isTrue);
        expect(words.words, ['foo'], reason: part);
      }
    });

    test('a change in between', () async {
      final (text, words) = create(short1000);
      final answer = words.read(short());
      expect(words.words, hasLength(256));
      edit(text, [const .new(.new(1, 1, 300, 1), 'foo ')]);
      expect(await answer, isTrue);
      expect(words.words.toList()..sort(), wordsOf(text));
    });

    test('two at the same time count each word once', () async {
      final (text, words) = create([
        for (var i = 0; i < 1000; i++) 'w$i x y z',
      ]);
      await [words.read(short()), words.read(short())].wait;
      expect(words.words.toList()..sort(), wordsOf(text));
      text.setValue('foo');
      await read(words);
      edit(text, [const .new(.new(1, 1, 1, 4), 'bar')]);
      await read(words);
      expect(words.words, ['bar']);
    });

    test('two that read the same long line', () async {
      final line = [for (var i = 0; i < 2000; i++) 'w$i'].join(' ');
      final (text, words) = create([line]);
      await [words.read(short()), words.read(short())].wait;
      edit(text, [.new(.new(1, 1, 1, line.length + 1), 'foo')]);
      await read(words);
      expect(words.words, ['foo']);
    });

    test('they end when nobody waits any more', () async {
      final (_, words) = create(short1000);
      final source = CancellationTokenSource();
      addTearDown(source.dispose);
      final answer = words.read(short(), token: source.token);
      source.cancel();
      expect(await answer, isFalse);
      expect(words.words, hasLength(256));
      // What was read stays.
      expect(await read(words), 1000 - 256);
    });

    test('they end with the text', () async {
      final (text, words) = create(numbered(1000));
      final answer = words.read(short());
      text.dispose();
      expect(await answer, isFalse);
    });
  });

  test('after random changes they are those of the text', () async {
    final random = Random(1);
    for (var round = 0; round < 30; round++) {
      final limit = round.isEven ? 10000 : random.nextInt(1000);
      final (text, words) = create(limit: limit, [
        for (var i = random.nextInt(1500); i >= 0; i--)
          'w${random.nextInt(900)} w${random.nextInt(900)}',
      ]);
      for (var step = 0; step < 12; step++) {
        final changes = <TextReplacement>[];
        var end = text.lineCount + 1;
        while (end > 1 && changes.length < 4) {
          final last = 1 + random.nextInt(end - 1);
          final first = max(
            1,
            last - (random.nextBool() ? 0 : random.nextInt(700)),
          );
          changes.add(
            .new(
              text.validateRange(.new(first, 2, last, 5)),
              [
                for (
                  var i = random.nextBool() ? 0 : random.nextInt(600);
                  i >= 0;
                  i--
                )
                  'n${random.nextInt(300)}',
              ].join(random.nextBool() ? '\n' : ' '),
            ),
          );
          end = first;
        }
        edit(text, changes);
        if (random.nextBool()) {
          await read(words);
          final found = words.words.toList()..sort();
          if (found.length <= limit) {
            expect(found, wordsOf(text));
          } else {
            expect(wordsOf(text), containsAll(found));
          }
        }
      }
    }
  });
}
