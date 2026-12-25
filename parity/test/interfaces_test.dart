import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'measures what upstream uses as an interface',
    skip: Directory('node_modules/typescript').existsSync()
        ? false
        : 'needs `npm ci --prefix parity`',
    () async {
      final root = Directory.systemTemp.createTempSync('interfaces');
      addTearDown(() => root.deleteSync(recursive: true));
      void write(String name, String source) =>
          File('${root.path}/$name').writeAsStringSync(source);
      write('range.ts', '''
export interface IRange { a: number; b: number }
export class Range { constructor(public a: number, public b: number) {} }
export class Selection extends Range {}
export interface IMarker { a: number; b: number; text: string }
export interface IRun { run(): void; name: string; callback: () => void }
class Runner implements IRun { run() {} name = ''; callback = () => {} }
class FastRunner extends Runner {}
export namespace Space { export interface IInner { x: number } }
''');
      write('use.ts', '''
import { IRange, Range, Selection, IMarker } from './range.js';
declare function take(range: IRange | string): void;
declare function takeAll(ranges: readonly IRange[]): void;
declare function takeAny(value: IRange | { x: number }): void;
export function use(m: IMarker, r: IRange, p: { x: number }, some: boolean) {
  take({ a: 1, b: 2 });
  take(new Range(1, 2));
  take(new Selection(1, 2));
  take(r);
  take(some ? m : r);
  takeAll([m]);
  const markers: IMarker[] = [m];
  takeAll(markers);
  takeAny(p);
}
export function generic<T extends IRange>(value: T) { take(value); }
''');
      write('skipped.ts', '''
import { IRun } from './range.js';
export class Ignored implements IRun { run() {} name = ''; callback = () => {} }
''');
      write(
        'main.ts',
        "export * from './use.js'; export * from './skipped.js'; "
            'export class IRun {} export class Other {}',
      );

      final process = await Process.start('node', ['interfaces.mjs']);
      final output = process.stdout.transform(utf8.decoder).join();
      final errors = process.stderr.transform(utf8.decoder).join();
      process.stdin.write(
        jsonEncode({
          'root': root.path,
          'units': ['range.ts', 'main.ts'],
          'skipped': ['skipped.ts'],
        }),
      );
      await process.stdin.close();
      expect(await process.exitCode, 0, reason: await errors);
      final written = jsonDecode(await output) as Map<String, Object?>;
      final result = written['interfaces']! as Map<String, Object?>;
      // Range and Other have the name of no interface.
      expect(written['namesakes'], {
        'main.ts': ['IRun'],
      });
      expect(result['main.ts'], isEmpty);
      expect(result['range.ts'], {
        'IRange': {
          'members': 2,
          'methods': 0,
          'anonymous': 1,
          'implementers': <String>[],
          'pair': {
            'Range': ['use.ts:7'],
            'Selection': ['use.ts:8'],
          },
          'others': {
            'IMarker': ['use.ts:10', 'use.ts:11', 'use.ts:13'],
          },
        },
        'IMarker': {
          'members': 3,
          'methods': 0,
          'anonymous': 0,
          'implementers': <String>[],
          'pair': <String, Object?>{},
          'others': <String, Object?>{},
        },
        'IRun': {
          'members': 3,
          'methods': 1,
          'anonymous': 0,
          'implementers': ['FastRunner', 'Runner'],
          'pair': <String, Object?>{},
          'others': <String, Object?>{},
        },
        'Space.IInner': {
          'members': 1,
          'methods': 0,
          'anonymous': 0,
          'implementers': <String>[],
          'pair': <String, Object?>{},
          'others': <String, Object?>{},
        },
      });
    },
  );
}
