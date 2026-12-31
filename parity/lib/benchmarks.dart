/// What the programs that compare speed and memory with upstream share.
library;

import 'dart:convert';
import 'dart:io';

import 'esbuild.dart';

/// Bundles the TypeScript at [source] for Node, with [only] as the constant of
/// that name.
Future<void> bundle(String source, String target, {String only = ''}) =>
    runProgram(esbuild, [
      source,
      '--bundle',
      '--platform=node',
      '--format=esm',
      // It finds its wasm beside itself.
      '--external:@vscode/diff',
      '--alias:sinon=./parity/upstream/sinonStandIn.ts',
      '--log-level=warning',
      '--tsconfig-raw={"compilerOptions":{"experimentalDecorators":true,'
          '"useDefineForClassFields":false}}',
      '--define:only=${jsonEncode(only)}',
      '--outfile=$target',
    ]);

/// The argument that gives [only] to `parity/benchmark/measure.dart`. It is
/// encoded, because `dart compile` cuts a value at each comma.
String defineOnly(String only) => '-Donly=${Uri.encodeComponent(only)}';

/// Compiles the Dart program at [source] to JavaScript, with -O4 as a release
/// build of Flutter does it, and writes `NAME.cjs`, which starts it in Node.
Future<void> compileForNode(
  String source,
  String target, {
  String only = '',
}) async {
  await runProgram('dart', [
    'compile',
    'js',
    '-O4',
    defineOnly(only),
    '-o',
    '$target.js',
    source,
  ]);
  File('$target.cjs').writeAsStringSync(
    // The clock of Dart has steps of 1 ms where it finds no `window`.
    'globalThis.self = globalThis.window = globalThis;\n'
    'globalThis.dartMainRunner = main => main(process.argv.slice(2));\n'
    'require("./${target.split('/').last}.js");\n',
  );
}

/// The lines of [output] with a name, a tab and a value.
Map<String, String> parseRows(String output) => {
  for (final line in const LineSplitter().convert(output))
    if (line.split('\t') case [final name, final value]) name: value,
};

/// Runs [executable] and returns what it prints. Ends this program when it
/// fails.
Future<String> runProgram(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    stderr.writeln('$executable failed:\n${result.stdout}${result.stderr}');
    exit(2);
  }
  return result.stdout as String;
}
