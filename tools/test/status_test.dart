import 'package:code_studio_tools/imports.dart';
import 'package:code_studio_tools/interfaces.dart';
import 'package:code_studio_tools/ledger.dart';
import 'package:code_studio_tools/status.dart';
import 'package:test/test.dart';

void main() {
  test('resolves relative imports', () {
    expect(
      readImports('src/vs/editor/common/core/range.ts', '''
import { IPosition, Position } from './position.js';
import type { Event } from '../../../base/common/event.js';
import {
	a,
} from './many.js';
import './side.css';
import assert from 'assert';
export * from './position.js';
'''),
      [
        'src/vs/base/common/event.ts',
        'src/vs/editor/common/core/many.ts',
        'src/vs/editor/common/core/position.ts',
      ],
    );
  });

  final stages = [
    Stage(title: 'One', issue: 1, paths: ['core/']),
    Stage(title: 'Two', issue: 2, paths: ['']),
  ];

  Unit unit(String path, UnitStatus status, int lines, [String note = '']) =>
      Unit(
        upstream: path,
        package: 'donaco',
        status: status,
        lines: lines,
        note: note,
      );

  test('shows progress, problems and what is next', () {
    final status = formatStatus(
      units: [
        unit('core/a.ts', UnitStatus.verified, 10),
        unit('core/b.ts', UnitStatus.partial, 10, 'surrogates'),
        unit('core/c.ts', UnitStatus.todo, 10),
        unit('core/d.ts', UnitStatus.todo, 10),
        unit('view.ts', UnitStatus.todo, 20),
        unit('ai.ts', UnitStatus.skip, 99, 'out of scope'),
      ],
      stages: stages,
      dependencies: {
        'core/c.ts': ['core/b.ts'],
        'core/d.ts': ['core/a.ts'],
      },
      testsMatched: 3,
      testsTotal: 7,
    );
    expect(status, contains('**16.6% verified**'));
    expect(status, contains('1 of 5 files and 3 of 7 upstream tests'));
    expect(status, contains('| One | 25.0% | 1 of 4 | 1 |'));
    expect(status, contains('- `core/b.ts`: surrogates'));
    expect(
      status.indexOf('`core/d.ts` (10 lines): ready'),
      lessThan(status.indexOf('`core/c.ts` (10 lines): needs `core/b.ts`')),
    );
    expect(status, isNot(contains('`view.ts`')));
  });

  test('lists the interfaces that wait for the owner', () {
    String of(List<InterfaceRow> open) => formatStatus(
      units: [unit('core/a.ts', UnitStatus.verified, 1)],
      stages: stages,
      dependencies: {},
      testsMatched: 0,
      testsTotal: 0,
      openInterfaces: open,
    );
    expect(of([]), isNot(contains('Interfaces')));
    final row = InterfaceRow(
      upstream: 'core/a.ts',
      name: 'IA',
      decision: InterfaceDecision.open,
      reason: 'markers',
    );
    expect(of([row]), contains('- `IA` in `core/a.ts`: markers'));
  });

  test('100% means finished', () {
    String of(UnitStatus last) => formatStatus(
      units: [
        unit('core/a.ts', UnitStatus.verified, 99999),
        unit('core/b.ts', last, 1),
      ],
      stages: stages,
      dependencies: {},
      testsMatched: 0,
      testsTotal: 0,
    );
    expect(of(UnitStatus.todo), contains('**99.9% verified**'));
    expect(of(UnitStatus.verified), contains('**100.0% verified**'));
    expect(of(UnitStatus.verified), contains('Every unit in scope'));
  });
}
