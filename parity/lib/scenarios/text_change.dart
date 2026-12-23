import 'dart:typed_data';

import 'package:donaco/src/editor/common/core/string_builder.dart';
import 'package:donaco/src/editor/common/core/text_change.dart';

import '../scenario.dart';
import 'string_edit.dart';

/// Covers `textChange.ts` and `decodeUTF16LE` of `stringBuilder.ts`.
class TextChangeScenario extends Scenario {
  const TextChangeScenario();

  static const _units = [
    ...[0x61, 0x62, 0x0a, 0x0d, 0xd83d, 0xde00, 0xd83d, 0xde00],
    ...[0xfeff, 0xfffe, 0xffff, 0xd800, 0xdbff, 0xdc00, 0xdfff, 0xe000],
  ];

  @override
  String get name => 'textChange';

  @override
  Object? generate(Rng rng) {
    List<Object?> edit() => [
      for (var i = rng.below(5); i > 0; i--)
        [
          rng.below(1000),
          if (rng.below(3) == 0) null else rng.below(1000),
          StringEditScenario.text(rng, 4),
        ],
    ];
    return {
      'text': StringEditScenario.text(rng, 16),
      'e1': edit(),
      'e2': edit(),
      'units': [
        for (var i = rng.below(8); i > 0; i--) _units[rng.below(_units.length)],
      ],
      'position': rng.below(2) == 0 ? rng.below(0x100000000) : rng.below(9),
      // Upstream reads code units at even offsets only.
      'offset': 2 * rng.below(4),
      // Edits after the second, as while someone types
      'more': [for (var i = rng.below(13); i > 0; i--) edit()],
    };
  }

  static (List<TextChange>, String) _changes(Object? raw, String text) {
    final edits = StringEditScenario.replacements(raw, text.length);
    final result = <TextChange>[];
    var delta = 0;
    for (final e in edits) {
      final start = e.replaceRange.start;
      result.add(
        TextChange(
          start,
          e.replaceRange.substring(text),
          start + delta,
          e.newText,
        ),
      );
      delta += e.lengthDelta;
    }
    final buffer = StringBuffer();
    var last = 0;
    for (final change in result) {
      buffer
        ..write(text.substring(last, change.oldPosition))
        ..write(change.newText);
      last = change.oldEnd;
    }
    buffer.write(text.substring(last));
    return (result, buffer.toString());
  }

  static List<Object?> _describe(TextChange change) => [
    '$change',
    change.oldPosition,
    change.oldText,
    change.oldLength,
    change.oldEnd,
    change.newPosition,
    change.newText,
    change.newLength,
    change.newEnd,
    change.writeSize,
  ];

  @override
  Object? run(Object? input) {
    input as Map<String, Object?>;
    final text = input['text']! as String;
    final (c1, after) = _changes(input['e1'], text);
    final (c2, afterSecond) = _changes(input['e2'], after);
    var chain = compressConsecutiveTextChanges(c1, c2);
    var current = afterSecond;
    for (final raw in input['more']! as List<Object?>) {
      final (changes, next) = _changes(raw, current);
      chain = compressConsecutiveTextChanges(chain, changes);
      current = next;
    }
    final units = (input['units']! as List<Object?>).cast<int>();
    final position = input['position']! as int;
    final offset = input['offset']! as int;

    final change = TextChange(
      position,
      String.fromCharCodes(units),
      offset,
      text,
    );
    final buffer = Uint8List(offset + change.writeSize);
    final end = change.write(buffer, offset);
    final read = TextChange.read(buffer, offset);
    return [
      [
        for (final change in compressConsecutiveTextChanges(c1, c2))
          _describe(change),
      ],
      [
        for (final change in compressConsecutiveTextChanges(c2, c1))
          _describe(change),
      ],
      [for (final change in chain) _describe(change)],
      identical(compressConsecutiveTextChanges(null, c2), c2),
      identical(compressConsecutiveTextChanges(c1, c2), c2),
      end,
      buffer,
      read.end,
      read.change.oldPosition,
      read.change.oldText.codeUnits,
      read.change.newPosition,
      read.change.newText,
      decodeUtf16Le(
        ByteData.sublistView(buffer),
        offset + 12,
        units.length,
      ).codeUnits,
    ];
  }
}
