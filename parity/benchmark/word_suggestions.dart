import 'dart:async';

import 'package:code_studio_parity/cursor_setup.dart';
import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/text_words.dart';

import 'measure.dart';

Future<void> _median(String name, Future<int> Function() run) async {
  if (!isWanted(name)) return;
  final times = [for (var i = 0; i < 9; i++) await run()]..sort();
  print('$name, ns\t${times[4] * 1000}');
}

/// The words of the open texts, as in `word_suggestions.ts`. There the worker of the
/// editor reads them, without the time to send the text to it.
///
/// Ours has the pauses between the slices in it. `longest` is the longest of them, which
/// holds up everything else.
Future<void> main() async {
  for (final (kind, different) in [
    ('many words', 1000003),
    ('few words', 50),
  ]) {
    for (final count in [1000, 100000]) {
      final value = [
        for (var i = 0; i < count; i++)
          "  final name${i * 7919 % different} = call(value${i * 31 % different}, 'text', $i);",
      ].join('\n');
      ITextModel create() =>
          createModel(value, Configurations(const LanguageConfiguration()));
      var longest = 0;
      Future<int> ask(TextWords words) async {
        final clock = Stopwatch()..start();
        var last = 0;
        final ticks = Timer.periodic(Duration.zero, (_) {
          final now = clock.elapsedMicroseconds;
          if (now - last > longest) longest = now - last;
          last = now;
        });
        await words.read(TimeSlices());
        keep(words.words.length);
        ticks.cancel();
        return clock.elapsedMicroseconds;
      }

      await _median('$count lines, $kind: the first list', () async {
        final text = create();
        final words = TextWords(text, kDefaultWordRegExp, limit: 10000);
        final time = await ask(words);
        words.dispose();
        text.dispose();
        return time;
      });
      final text = create();
      final words = TextWords(text, kDefaultWordRegExp, limit: 10000);
      await ask(words);
      await _median('$count lines, $kind: a list after a letter', () async {
        final clock = Stopwatch()..start();
        text.applyEdits([.insert(const Position(500, 1), 'x')]);
        await ask(words);
        return clock.elapsedMicroseconds;
      });
      print('$count lines, $kind: longest, ns\t${longest * 1000}');
    }
  }
}
