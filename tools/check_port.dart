/// Checks that the packages in pure Dart are platform-free and that the ledger tells the truth.
///
/// Usage: dart run tools/check_port.dart
library;

import 'dart:io';

import 'package:code_studio_tools/constants.dart';
import 'package:code_studio_tools/interfaces.dart';
import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/mutants.dart';
import 'package:code_studio_tools/purity.dart';
import 'package:code_studio_tools/repository.dart';
import 'package:code_studio_tools/test_systems.dart';

void main() {
  final problems = <String>[];

  for (final package in kPurePackages) {
    for (final file in dartFiles('packages/$package/lib')) {
      final source = file.readAsStringSync();
      for (final uri in findForbiddenImports(source, package: package)) {
        problems.add('${file.path}: $package may not use $uri');
      }
    }
  }
  for (final file in dartFiles('packages/dextmate/lib/src/regex')) {
    for (final uri in findImportsFromOutside(file.readAsStringSync())) {
      problems.add('${file.path}: the regular expressions may not use $uri');
    }
  }

  for (final file in dartFiles('packages')) {
    for (final problem in checkConstantNames(file.readAsStringSync())) {
      problems.add('${file.path}: $problem');
    }
  }

  for (final file in dartFiles('packages/fonaco/test')) {
    final source = file.readAsStringSync();
    for (final problem in checkTestSystems(file.path, source)) {
      problems.add('${file.path}: $problem');
    }
  }

  final tests = readPortedTests();
  problems.addAll(tests.problems);

  final units = parseUnits(File('port/ledger/units.tsv').readAsStringSync());
  final counts = {for (final status in UnitStatus.values) status: 0};
  for (final unit in units) {
    counts[unit.status] = counts[unit.status]! + 1;
    void report(String problem) => problems.add('${unit.upstream}: $problem');
    for (final path in unit.missingFiles((path) => File(path).existsSync())) {
      report('no file "$path"');
    }
    switch (unit.status) {
      case UnitStatus.todo:
        break;
      case UnitStatus.skip:
        if (unit.note.isEmpty) report('a skipped unit needs a reason');
      case UnitStatus.partial:
        if (unit.dart.isEmpty) report('a partial unit needs its Dart file');
        if (unit.note.isEmpty) report('a partial unit must name what is open');
      case UnitStatus.verified:
        if (unit.dart.isEmpty) report('a verified unit needs its Dart file');
        if (unit.testPaths.isEmpty) report('a verified unit needs a test');
        for (final path in unit.testPaths) {
          if (!tests.complete.contains(path)) report('$path is not complete');
        }
    }
  }

  problems.addAll(checkSplitTests(units, tests.split));
  problems.addAll(checkPackageTests(units, tests.upstream, tests.declared));
  problems.addAll(
    checkTestPlaces(units, [
      for (final file in dartFiles('packages')) file.path,
    ], parseOtherTests(File('port/ledger/other_tests.tsv').readAsStringSync())),
  );

  problems.addAll(
    checkExplainedMutants(
      parseExplainedMutants(
        File('port/ledger/equivalent_mutants.tsv').readAsStringSync(),
      ),
      (path) => File(path).existsSync() ? File(path).readAsStringSync() : null,
    ),
  );

  final interfaces = readInterfaceRows();
  final declarations = readPackageDeclarations();
  problems.addAll(checkInterfaceNames(declarations));
  problems.addAll(
    checkInterfaces(
      // The interfaces of the packages that VS Code uses are not looked at.
      units: [
        for (final unit in units)
          if (isOfVsCode(unit.upstream)) unit,
      ],
      uses: readInterfaceUses(),
      rows: interfaces,
      declarations: declarations,
      namesakes: readNamesakes(),
    ),
  );
  final open = interfaces.where((r) => r.decision == InterfaceDecision.open);

  stdout.writeln(
    'Units: ${counts.entries.map((e) => '${e.value} ${e.key.name}').join(', ')}.'
    '\nUpstream tests matched by name: ${tests.ofVsCode.matched} of '
    '${tests.ofVsCode.total}, and of its packages ${tests.ofPackages.matched} of '
    '${tests.ofPackages.total}.'
    '\nInterfaces: ${interfaces.length - open.length} decided, '
    '${open.length} open.',
  );

  final status = File('port/STATUS.md');
  if (!status.existsSync() ||
      status.readAsStringSync() != buildStatus(units, tests)) {
    problems.add('port/STATUS.md is old: run `dart run tools/status.dart`');
  }
  problems.forEach(stderr.writeln);
  if (problems.isNotEmpty) exit(1);
}
