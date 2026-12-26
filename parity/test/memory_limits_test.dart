import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/memory_limits.dart';
import 'package:test/test.dart';

void main() {
  final limits = MemoryLimits.fromJson({
    'vm': 1,
    'vmRows': {'large: opened': 1.05},
    'webTolerance': 1.05,
    'webRows': {'large: opened': 0.9, 'large: tokens': 1.2},
  });
  const vm = {'large: opened': 1.04, 'large: tokens': 1.0};
  const web = {'large: opened': 0.94, 'large: tokens': 1.25};

  test('what is within the limits passes', () {
    final (:failures, :warnings) = limits.check(vm: vm, web: web);
    expect(failures, isEmpty);
    expect(warnings, isEmpty);
  });

  test('more than the limit on the VM fails', () {
    final (:failures, :warnings) = limits.check(
      vm: {'large: opened': 1.06, 'large: tokens': 1.01},
      web: web,
    );
    expect(failures, hasLength(2));
    expect(warnings, isEmpty);
  });

  test('more than before on the web only warns', () {
    final (:failures, :warnings) = limits.check(
      vm: vm,
      web: {...web, 'large: tokens': 1.27},
    );
    expect(failures, isEmpty);
    expect(warnings.single, startsWith('large: tokens'));
  });

  test('a row that was not measured fails', () {
    expect(limits.check(vm: const {}, web: web).failures, hasLength(1));
    expect(limits.check(vm: vm, web: const {}).failures, hasLength(2));
  });

  test('a row on the web without a number fails', () {
    final failures = limits
        .check(vm: vm, web: {...web, 'new: row': 1})
        .failures;
    expect(failures.single, startsWith('new: row'));
  });

  test('a share that is no number fails', () {
    expect(
      limits.check(vm: {...vm, 'large: tokens': double.nan}, web: web).failures,
      hasLength(1),
    );
  });

  test('the limits of this repository can be read', () {
    final json = jsonDecode(File('../port/gates.json').readAsStringSync());
    final limits = MemoryLimits.fromJson(
      (json as Map<String, Object?>)['memory']! as Map<String, Object?>,
    );
    expect(limits.vm, 1);
    expect(limits.webRows, isNotEmpty);
  });
}
