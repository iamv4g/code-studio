/// Remembers what caught a fault, so that a later round of the same pull request
/// need not try it again.
///
/// A fault counts as caught before when three things are the same as in the
/// round that caught it, compared by their content and not by the history of
/// git, which a rebase rewrites:
///
/// - the member with the fault, and the fault in it;
/// - what caught it. For a test that is its file with all that it imports outside
///   of the port. For a scenario of `parity` it is the Dart side with its
///   imports, and the stored inputs and upstream results. These also show a
///   change of the upstream side, or of code of the port that makes the inputs.
///   A fault that did not compile was caught by the compiler, which has no files;
/// - the tools, the versions of the packages and of Dart.
///
/// It does not see a change in other code of the port that hides the fault, or
/// with which it compiles. The nightly run does, because it tries every fault.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mutants.dart';

/// A fault and what caught it.
class const CaughtFault({
  required final String file,

  /// The [Mutant.id].
  required final String id,

  /// The [codeOf] the fault.
  required final String code,

  /// One of the names in [Catchers].
  required final String by,

  /// The round that caught it, for a reader.
  final String round = '',
}) {
  @override
  String toString() => '$file\t$id\t$code\t$by\t$round';

  static List<CaughtFault> parse(String content) => [
    for (final line in const LineSplitter().convert(content))
      if (line.split('\t') case [
        final file,
        final id,
        final code,
        final by,
        final round,
      ])
        CaughtFault(file: file, id: id, code: code, by: by, round: round),
  ];
}

/// What the rounds before caught, and the state of the catchers at that time.
typedef CaughtBefore = ({
  Map<(String file, String id), CaughtFault> faults,
  Catchers catchers,
});

/// The name of the file with the state of the catchers in a record. The other
/// files of the directory have the faults.
const statesFile = 'states.tsv';

/// Reads the record in [directory]. It is empty if there is none or if it cannot
/// be read, so that every fault is tried.
CaughtBefore readCaughtBefore(Directory directory) {
  try {
    final states = File('${directory.path}/$statesFile').readAsStringSync();
    return (
      faults: {
        for (final entity in directory.listSync())
          if (entity is File && entity.uri.pathSegments.last != statesFile)
            for (final fault in CaughtFault.parse(entity.readAsStringSync()))
              (fault.file, fault.id): fault,
      },
      catchers: Catchers.parse(states),
    );
  } on FileSystemException {
    return (faults: const {}, catchers: Catchers(const {}));
  }
}

/// Identifies the member of [source] with the fault [mutant], and the fault in
/// it. For a fault in no member it is the whole file.
String codeOf(Mutant mutant, String source) {
  final (start, end) = switch (mutant.memberLines) {
    (final first, final last) => (
      _startOfLine(source, first),
      _startOfLine(source, last + 1),
    ),
    null => (0, source.length),
  };
  final hash = ContentHash()
    ..addText('${mutant.offset - start} ${mutant.length} ${mutant.replacement}')
    ..addText(source.substring(start, end));
  return '$hash';
}

/// The offset of [line], which counts from 1, or the end of [source].
int _startOfLine(String source, int line) {
  var offset = 0;
  for (var at = 1; at < line; at++) {
    final end = source.indexOf('\n', offset);
    if (end < 0) return source.length;
    offset = end + 1;
  }
  return offset;
}

/// All that can catch a fault, each with a hash of its content.
class Catchers {
  Catchers(this._states);

  /// Reads the lines of [toString].
  factory Catchers.parse(String content) => Catchers({
    for (final line in const LineSplitter().convert(content))
      if (line.split('\t') case [final name, final state]) name: state,
  });

  final Map<String, String> _states;

  /// What takes part in every run.
  static const environment = 'environment';

  /// For a fault of which only is known that some scenario catches it: one that
  /// makes a loop without an end, or a crash.
  static const anyScenario = 'any scenario';

  /// For a fault that did not compile. Of its own it has no state.
  static const compiler = 'compiler';

  static const _scenario = 'scenario ';

  static String scenario(String name) => '$_scenario$name';

  static String test(String path) => path;

  /// Whether [name] is a test, and none of the others here.
  static bool isTest(String name) =>
      name != anyScenario && name != compiler && !name.startsWith(_scenario);

  /// Whether what is called [name] was there [earlier] and is still the same.
  bool hasSame(String name, {required Catchers earlier}) {
    bool same(String name) =>
        _states[name] != null && _states[name] == earlier._states[name];
    if (!same(environment)) return false;
    if (name == compiler) return true;
    if (name != anyScenario) return same(name);
    // A new scenario cannot hide what one of the others catches.
    final scenarios = earlier._states.keys.where(
      (name) => name.startsWith(_scenario),
    );
    return scenarios.isNotEmpty && scenarios.every(same);
  }

  @override
  String toString() =>
      [for (final MapEntry(:key, :value) in _states.entries) '$key\t$value\n']
          .join();
}

/// Reads the state of the [tests], and of the scenarios with their stored
/// [cases] and [results], in the repository at [root].
Future<Catchers> readCatchers({
  required Iterable<String> tests,
  required String cases,
  required String results,
  String root = '.',
}) async {
  String? read(String path) {
    final file = File('$root/$path');
    return file.existsSync() ? file.readAsStringSync() : null;
  }

  ContentHash hashOf(Iterable<String> paths) {
    final hash = ContentHash();
    for (final path in paths) {
      hash
        ..addText(path)
        ..addText(read(path) ?? '');
    }
    return hash;
  }

  final sides = <String, String>{
    for (final file in Directory('$root/parity/lib/scenarios').listSync())
      if (file is File && file.path.endsWith('.dart'))
        for (final match in _scenarioName.allMatches(file.readAsStringSync()))
          match[1]!: 'parity/lib/scenarios/${file.uri.pathSegments.last}',
  };
  final stored = await _hashBatches([cases, results]);
  return Catchers({
    Catchers.environment: '${hashOf(_environment)..addText(Platform.version)}',
    for (final path in {...tests})
      Catchers.test(path): '${hashOf(importsOutsideThePort(path, read))}',
    for (final MapEntry(key: name, value: hash) in stored.entries)
      // Without its Dart side it has no state, so that it never counts as the
      // same.
      if (sides[name] case final side?)
        Catchers.scenario(name):
            '${hash..addText('${hashOf(importsOutsideThePort(side, read))}')}',
  });
}

final _scenarioName = RegExp(r"String get name =>\s*'([^']+)'");

/// The files that take part in every run, besides the port.
const _environment = [
  'pubspec.lock',
  'packages/donaco/pubspec.yaml',
  'packages/fonaco/pubspec.yaml',
  'packages/dextmate/pubspec.yaml',
  'packages/avide_textmate/pubspec.yaml',
  // The version of the fixtures that tests read from `upstream/`.
  'port/upstream.json',
  'tools/mutate.dart',
  'tools/lib/caught.dart',
  'tools/lib/mutants.dart',
  'tools/lib/process_tree.dart',
  'tools/lib/test_report.dart',
  'parity/bin/replay.dart',
  'parity/lib/batches.dart',
  'parity/lib/compare.dart',
  'parity/lib/scenario.dart',
];

final _import = RegExp(r"^(?:import|export|part)\s+'([^']+)'", multiLine: true);

/// The file [path] and all that it imports, also through others, sorted.
///
/// Without the port itself, in which the faults are, and without other packages,
/// whose versions are in `pubspec.lock`.
List<String> importsOutsideThePort(
  String path,
  String? Function(String path) read,
) {
  const parity = 'package:code_studio_parity/';
  final found = <String>{};
  final open = [path];
  while (open.isNotEmpty) {
    final file = open.removeLast();
    if (!found.add(file)) continue;
    for (final match in _import.allMatches(read(file) ?? '')) {
      final target = match[1]!;
      if (target.startsWith(parity)) {
        open.add('parity/lib/${target.substring(parity.length)}');
      } else if (!target.contains(':')) {
        open.add(Uri.parse(file).resolve(target).path);
      }
    }
  }
  return found.toList()..sort();
}

/// A hash for each scenario of its lines in all of [paths].
Future<Map<String, ContentHash>> _hashBatches(List<String> paths) async {
  const newline = 0x0a, colon = 0x3a;
  final hashes = <String, ContentHash>{};
  for (final path in paths) {
    // A line starts with the name of its scenario: `{"range":[`.
    final start = BytesBuilder();
    ContentHash? hash;
    await for (final chunk in File(path).openRead()) {
      final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
      var from = 0;
      while (from < bytes.length) {
        if (hash == null) {
          final end = bytes.indexOf(colon, from);
          if (end < 0) {
            start.add(Uint8List.sublistView(bytes, from));
            break;
          }
          start.add(Uint8List.sublistView(bytes, from, end));
          final name = utf8.decode(start.takeBytes());
          hash = hashes[name.substring(2, name.length - 1)] ??= ContentHash();
          from = end;
        }
        final end = bytes.indexOf(newline, from);
        hash.add(bytes, from, end < 0 ? bytes.length : end + 1);
        if (end < 0) break;
        hash = null;
        from = end + 1;
      }
    }
  }
  return hashes;
}

/// The FNV-1a hash with 64 bits. It tells contents apart that differ by chance,
/// not those that somebody makes equal on purpose.
class ContentHash {
  int _state = 0xcbf29ce484222325;

  void add(Uint8List bytes, [int start = 0, int? end]) {
    var state = _state;
    for (var i = start; i < (end ?? bytes.length); i++) {
      state = (state ^ bytes[i]) * 0x100000001b3;
    }
    _state = state;
  }

  /// Adds [text] and its end, so that `ab`, `c` is not `a`, `bc`.
  void addText(String text) {
    add(utf8.encode(text));
    add(_end);
  }

  // No byte of UTF-8.
  static final _end = Uint8List.fromList(const [0xff]);

  @override
  String toString() =>
      (_state >>> 32).toRadixString(16).padLeft(8, '0') +
      (_state & 0xffffffff).toRadixString(16).padLeft(8, '0');
}
