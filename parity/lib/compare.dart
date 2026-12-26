/// Compares the results of two implementations.
library;

import 'dart:convert';

/// The smallest input on which the implementations differ.
typedef Mismatch = ({String scenario, String input, String detail, int count});

/// Compares [actual] with [expected] for every input of [cases].
List<Mismatch> compareResults(
  Map<String, Object?> cases,
  Map<String, Object?> expected,
  Map<String, Object?> actual,
) {
  final mismatches = <Mismatch>[];
  for (final MapEntry(key: name, value: inputs) in cases.entries) {
    inputs as List<Object?>;
    final want = expected[name] as List<Object?>? ?? const [];
    final got = actual[name] as List<Object?>? ?? const [];
    if (want.length != inputs.length || got.length != inputs.length) {
      mismatches.add((
        scenario: name,
        input: '',
        detail:
            '${inputs.length} inputs, ${want.length} upstream results, '
            '${got.length} port results',
        count: 1,
      ));
      continue;
    }
    String? smallest;
    var detail = '';
    var count = 0;
    for (var i = 0; i < inputs.length; i++) {
      final difference =
          findDifference(want[i], got[i], '') ??
          // The other results of this input would not be compared.
          (_threw(got[i]) ? 'both throw: catch it with attempt' : null);
      if (difference == null) continue;
      count++;
      final input = jsonEncode(inputs[i]);
      if (smallest == null || input.length < smallest.length) {
        smallest = input;
        detail = difference;
      }
    }
    if (smallest != null) {
      mismatches.add((
        scenario: name,
        input: smallest,
        detail: detail,
        count: count,
      ));
    }
  }
  return mismatches;
}

/// As [compareResults], for the texts of the results as `jsonEncode` writes them.
///
/// Decoding the results of upstream takes about as long as running the port. Two
/// equal texts have equal results, so only the others are decoded: the texts can
/// differ for equal results, as `1.0` of the VM and `1` of JavaScript do.
List<Mismatch> compareTexts(
  Map<String, Object?> cases,
  String expected,
  String actual,
) {
  // An input for which both throw counts as a mismatch, see [compareResults].
  if (expected == actual && !actual.contains('"threw":true')) return const [];
  return compareResults(
    cases,
    jsonDecode(expected) as Map<String, Object?>,
    jsonDecode(actual) as Map<String, Object?>,
  );
}

/// Combines the mismatches of several batches into one for each scenario.
List<Mismatch> mergeMismatches(Iterable<Mismatch> mismatches) {
  final merged = <String, Mismatch>{};
  for (final next in mismatches) {
    merged.update(next.scenario, (known) {
      final smallest = next.input.length < known.input.length ? next : known;
      return (
        scenario: known.scenario,
        input: smallest.input,
        detail: smallest.detail,
        count: known.count + next.count,
      );
    }, ifAbsent: () => next);
  }
  return [...merged.values];
}

bool _threw(Object? result) =>
    result is Map<String, Object?> && result['threw'] == true;

/// The first place where [got] is not [want], both as JSON, or null.
String? findDifference(Object? want, Object? got, String path) {
  if (want is List<Object?> && got is List<Object?>) {
    if (want.length != got.length) {
      return 'at $path: upstream has ${want.length} items, '
          'the port ${got.length}';
    }
    for (var i = 0; i < want.length; i++) {
      final difference = findDifference(want[i], got[i], '$path[$i]');
      if (difference != null) return difference;
    }
    return null;
  }
  if (want is Map<String, Object?> && got is Map<String, Object?>) {
    for (final key in {...want.keys, ...got.keys}) {
      if (want.containsKey(key) != got.containsKey(key)) {
        return 'at $path: only one side has "$key"';
      }
      final difference = findDifference(want[key], got[key], '$path.$key');
      if (difference != null) return difference;
    }
    return null;
  }
  if (want == got) return null;
  return 'at $path: upstream ${jsonEncode(want)}, port ${jsonEncode(got)}';
}
