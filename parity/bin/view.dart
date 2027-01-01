/// Compares the view of `fonaco` with that of VS Code in Chrome: which lines are
/// in view and where, how far the view has scrolled, and where characters are.
/// Numbers are compared, not pictures.
///
/// Usage: dart run parity/bin/view.dart [--cases=N] [--seed=N] [--part=I/N]
///     [--as-linux]
///
/// On macOS a press with Ctrl opens the menu and Cmd takes the place of Ctrl, so
/// that some faults show only on Linux and Windows. With `--as-linux` both sides
/// take the machine for one with Linux. The fonts stay those of the machine.
///
/// The number of inputs defaults to `port/gates.json`. port/notes/view.md says what
/// the inputs leave out and why.
///
/// With `--part` it compares only one of N parts of the inputs, for CI, which
/// compares the parts side by side. All parts together have the inputs of the
/// whole run, and an input keeps its number.
///
/// Both use the font of the tests. Needs `upstream/` and `npm ci --prefix parity`.
/// The browser is that of `port/chrome.json`, which opens no window; it is fetched
/// when it is not there.
///
/// The inputs and both answers stay in `parity/build/view/SEED`, those of a part in
/// `SEED-I`, only when some differ.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_parity/batches.dart';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/esbuild.dart';
import 'package:code_studio_parity/key_inputs.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/view_inputs.dart';

typedef _Json = Map<String, Object?>;

Future<void> main(List<String> arguments) async {
  final gates = jsonDecode(File('port/gates.json').readAsStringSync()) as _Json;
  var random = (gates['view']! as _Json)['cases']! as int;
  var seed = 1;
  var asLinux = false;
  var part = const Part.whole();
  for (final argument in arguments) {
    switch (argument.split('=')) {
      case ['--cases', final value]:
        random = int.parse(value);
      case ['--seed', final value]:
        seed = int.parse(value);
      case ['--part', final value]:
        part = Part.parse(value);
      case ['--as-linux']:
        asLinux = true;
      default:
        stderr.writeln('Unknown argument $argument');
        exit(64);
    }
  }

  final folder = Directory(
    'parity/build/view/$seed${part.count == 1 ? '' : '-${part.number}'}',
  )..createSync(recursive: true);
  final rng = Rng.forScenario(seed, 'view');
  final keyRng = Rng.forScenario(seed, 'viewKeys');
  final withKeys = (random + 1) ~/ 2;
  final zoneRng = Rng.forScenario(seed, 'viewZonesInView');
  final withZones = (random + 1) ~/ 2;
  final widgetRng = Rng.forScenario(seed, 'viewWidgets');
  final withWidgets = (random + 1) ~/ 2;
  final overviewRng = Rng.forScenario(seed, 'viewOverviewRulers');
  final overviews = (random + 3) ~/ 4;
  final pairRng = Rng.forScenario(seed, 'viewPairs');
  final pairs = (random + 3) ~/ 4;
  final markRng = Rng.forScenario(seed, 'viewMarks');
  final marks = (random + 3) ~/ 4;
  final foldRng = Rng.forScenario(seed, 'viewFolds');
  final folds = (random + 3) ~/ 4;
  final all = [
    for (var i = 0; i < random; i++) createViewInput(rng),
    for (var i = 0; i < withKeys; i++)
      createKeyInput(keyRng, isMac: Platform.isMacOS && !asLinux),
    for (var i = 0; i < withZones; i++) createZoneInput(zoneRng),
    for (var i = 0; i < withWidgets; i++) createWidgetInput(widgetRng),
    for (var i = 0; i < pairs; i++) createPairInput(pairRng),
    for (var i = 0; i < overviews; i++) createOverviewInput(overviewRng),
    for (var i = 0; i < marks; i++) createMarkInput(markRng),
    for (var i = 0; i < folds; i++) createFoldInput(foldRng),
    ...knownViewInputs,
  ];
  for (final (index, input) in all.indexed) {
    // Time passes until the marks are there.
    input['options'] = {
      'cursorBlinking': 'solid',
      ...input['options']! as _Json,
    };
    input['colors'] = {
      ...guideColors,
      ...markColors,
      ...input['colors']! as _Json,
    };
    for (final step in (input['steps']! as List<Object?>).cast<_Json>()) {
      final mouse = step['mouse'] as List<Object?>?;
      if ((mouse?.lastOrNull as _Json?)?['kind']
          case 'down' || 'move' || 'frame') {
        stderr.writeln(
          'Input $index holds a button at the end of a step. How far the page '
          'then scrolls depends on the time.',
        );
        exit(2);
      }
    }
  }
  final own = part.of(all);
  final inputs = [for (final (_, input) in own) input];
  final count = inputs.length;
  final inputsFile = File(
    '${folder.path}/inputs.jsonl',
  )..writeAsStringSync([for (final it in inputs) '${jsonEncode(it)}\n'].join());
  final upstream = File('${folder.path}/upstream.jsonl');
  final port = File('${folder.path}/port.jsonl');

  await _run(esbuild, [
    'parity/view/page.ts',
    '--bundle',
    '--format=iife',
    '--log-level=error',
    '--loader:.ttf=dataurl',
    '--loader:.svg=dataurl',
    '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
        '"useDefineForClassFields":false}}',
    '--outdir=${folder.path}',
  ]);
  final chrome = await _run('dart', ['run', 'tools/fetch_chrome.dart']);
  await _run('node', [
    'parity/view/chrome.mjs',
    chrome.trim(),
    folder.path,
    'packages/fonaco/test/fonts/JetBrainsMono-Regular.ttf',
    inputsFile.path,
    upstream.path,
    if (asLinux) '--as-linux',
  ]);
  await _run(
    Platform.isWindows ? 'flutter.bat' : 'flutter',
    // One test answers all inputs, and would have 10 minutes for any number.
    ['test', '--no-pub', '--ignore-timeouts', 'test/comparison'],
    directory: 'packages/fonaco',
    environment: {
      'VIEW_INPUTS': inputsFile.absolute.path,
      'VIEW_UPSTREAM': upstream.absolute.path,
      'VIEW_OUTPUTS': port.absolute.path,
      if (asLinux) 'VIEW_AS_LINUX': 'true',
    },
  );

  final [expected, actual] = [
    for (final file in [upstream, port])
      [for (final line in file.readAsLinesSync()) jsonDecode(line) as _Json],
  ];
  // How often the mouse was exactly between two places, and a hair decided.
  final besides = actual.fold(
    0,
    (sum, it) => sum + (it.remove('besides')! as int),
  );
  if (random < 1 ||
      count < 1 ||
      expected.length != count ||
      actual.length != count) {
    stderr.writeln('${expected.length} and ${actual.length} of $count answers');
    exit(2);
  }
  var leftOut = 0;
  for (final (index, answer) in expected.indexed) {
    final results = (answer['results']! as List<Object?>).cast<_Json>();
    final length = comparableResults(inputs[index], results);
    if (length < results.length) {
      leftOut += results.length - length;
      for (final it in [answer, actual[index]]) {
        it['results'] = (it['results']! as List<Object?>).sublist(0, length);
      }
    }
  }
  final differences = [
    for (var i = 0; i < count; i++)
      if (findDifference(expected[i], actual[i], '') case final difference?)
        (
          index: own[i].$1,
          difference: difference,
          input: jsonEncode(inputs[i]),
        ),
  ]..sort((a, b) => a.input.length.compareTo(b.input.length));
  for (final (:index, :difference, input: _) in differences.take(10)) {
    stdout.writeln('Input $index $difference');
  }
  if (differences.firstOrNull case final smallest?) {
    stdout.writeln('The smallest is ${smallest.index}: ${smallest.input}');
  }
  stdout.writeln(
    'view: $random inputs of seed $seed, $withKeys with keys, $withZones with '
    'zones, $withWidgets with widgets, $pairs with two editors, $overviews with a ruler beside it, $marks with marks, $folds with folded lines and '
    '${knownViewInputs.length} known ones '
    'compared${asLinux ? ' as on Linux' : ''}, ${part.count == 1 ? '' : 'part $part with $count of ${all.length}, '}'
    '${differences.length} differ'
    '${leftOut > 0 ? ', $leftOut steps left out' : ''}'
    '${besides == 0 ? '' : '; $besides times the mouse a hair beside'}',
  );
  if (differences.isNotEmpty) exit(1);
  folder.deleteSync(recursive: true);
}

Future<String> _run(
  String executable,
  List<String> arguments, {
  String? directory,
  Map<String, String>? environment,
}) async {
  final result = await Process.run(
    executable,
    arguments,
    workingDirectory: directory,
    environment: environment,
  );
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
  return result.stdout as String;
}
