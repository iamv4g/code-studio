/// Which characters not to compare when Node has another version of Unicode
/// than the tables of the port.
library;

import 'dart:convert';
import 'dart:io';

import 'package:donaco/src/base/common/collation_data.dart';
import 'package:donaco/src/base/common/letter_case.dart';

import 'assigned_characters.dart';

/// Asks the Node that runs upstream for its version of Unicode, and returns the
/// characters on which that and the one of the port do not agree: none when it is
/// the same.
Future<Set<int>> findOtherCharacters() async {
  final result = await Process.run('node', ['parity/characters.mjs']);
  if (result.exitCode != 0) {
    stderr.writeln('node failed:\n${result.stderr}');
    exit(2);
  }
  final {
    'unicode': version as String,
    'assigned': assigned as List<Object?>,
    'cases': cases as Map<String, Object?>,
  } = jsonDecode(result.stdout as String) as Map<String, Object?>;
  if (kCollationVersion.startsWith('$version.')) return const {};
  final others = otherCharacters(
    readAssignedCharacters(kAssignedCharacters),
    assigned.cast(),
    caseOfNode: (character) => cases['$character'] as String? ?? '',
  );
  stdout.writeln(
    'Node has Unicode $version and the port $kCollationVersion: '
    'the inputs of changeCase and collation have others in place of '
    '${others.length} characters, see port/README.md.',
  );
  return others;
}

/// The characters that only one of two versions of Unicode has, and those whose
/// upper or lower case is one of these.
///
/// Unicode promises that an old letter only gets another case that is new, and that
/// a character is taken apart as before. The place of an old character in the order
/// and its kind could change. Neither did from 17 to 18, so that the comparison
/// tells it when it happens.
///
/// [ours] and [ofNode] have where characters begin to be there and where they end,
/// in turns.
Set<int> otherCharacters(
  List<int> ours,
  List<int> ofNode, {
  required String Function(int character) caseOfNode,
}) {
  final ends = [...ours, ...ofNode]..sort();
  final onlyInOne = <int>{
    // Between two neighbors both versions stay as they are. After an odd number
    // of ends of both together, one of them has the characters.
    for (var i = 0; i + 1 < ends.length; i += 2)
      for (var x = ends[i]; x < ends[i + 1]; x++) x,
  };
  return {
    ...onlyInOne,
    for (var i = 0; i < ours.length; i += 2)
      for (var x = ours[i]; x < ours[i + 1]; x++)
        if (_casesOf(x) case final cases
            when '$cases${caseOfNode(x)}'.runes.any(onlyInOne.contains))
          x,
  };
}

String _casesOf(int character) {
  final text = String.fromCharCode(character);
  return '${toUpperCase(text)}${toLowerCase(text)}';
}

/// Reads what `tools/collation_table.dart` wrote.
List<int> readAssignedCharacters(String table) {
  final result = <int>[];
  var end = 0;
  var factor = 1;
  for (final unit in table.codeUnits) {
    final digit = unit - 0x28;
    if (digit < 60) {
      end += digit * factor;
      result.add(end);
      factor = 1;
    } else {
      end += digit * factor;
      factor *= 27;
    }
  }
  return result;
}
