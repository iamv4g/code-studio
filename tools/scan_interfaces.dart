/// Measures how upstream uses its interfaces.
///
/// Usage: dart run tools/scan_interfaces.dart [NAME...]
///
/// Writes `port/ledger/interfaces.json` and `port/ledger/namesakes.json`. With
/// names it only prints what is known about those interfaces, with every place
/// where another type is used as one of them. Needs `upstream/` and
/// `npm ci --prefix parity`. The packages that VS Code uses are not looked at.
library;

import 'dart:convert';
import 'dart:io';

import 'package:code_studio_tools/interfaces.dart';
import 'package:code_studio_tools/ledger.dart';

Future<void> main(List<String> names) async {
  final units = [
    for (final unit in parseUnits(
      File('port/ledger/units.tsv').readAsStringSync(),
    ))
      if (isOfVsCode(unit.upstream)) unit,
  ];
  final process = await Process.start('node', ['parity/interfaces.mjs']);
  final output = process.stdout.transform(utf8.decoder).join();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(
    jsonEncode({
      'root': Directory('upstream').absolute.path,
      'units': [
        for (final unit in units)
          if (unit.status != UnitStatus.skip) unit.upstream,
      ],
      'skipped': [
        for (final unit in units)
          if (unit.status == UnitStatus.skip) unit.upstream,
      ],
    }),
  );
  await process.stdin.close();
  if (await process.exitCode != 0) {
    stderr.writeln(await errors);
    exit(1);
  }
  final result = jsonDecode(await output) as Map<String, Object?>;
  final json = result['interfaces']! as Map<String, Object?>;
  if (names.isEmpty) {
    _write(parseInterfaceUses(json));
    File('port/ledger/namesakes.json').writeAsStringSync(
      '${const JsonEncoder.withIndent(' ').convert(result['namesakes'])}\n',
    );
  } else {
    for (final name in names) {
      _print(json, name);
    }
  }
}

/// One interface per line, so that a diff shows which one changed.
void _write(InterfaceUses uses) {
  String file(MapEntry<String, Map<String, InterfaceUse>> entry) {
    final lines = [
      for (final MapEntry(key: name, value: use) in entry.value.entries)
        '  ${jsonEncode(name)}: ${jsonEncode(use)}',
    ];
    return ' ${jsonEncode(entry.key)}: '
        '${lines.isEmpty ? '{}' : '{\n${lines.join(',\n')}\n }'}';
  }

  File('port/ledger/interfaces.json')
      .writeAsStringSync('{\n${uses.entries.map(file).join(',\n')}\n}\n');

  final counts = <String, int>{};
  for (final use in uses.values.expand((interfaces) => interfaces.values)) {
    final key = use.suggestion?.name ?? 'to look at';
    counts[key] = (counts[key] ?? 0) + 1;
  }
  stdout.writeln(
    'By the figures: '
    '${counts.entries.map((e) => '${e.value} ${e.key}').join(', ')}.',
  );
}

void _print(Map<String, Object?> json, String name) {
  var found = false;
  for (final MapEntry(key: path, value: interfaces) in json.entries) {
    final measured =
        (interfaces! as Map<String, Object?>)[name] as Map<String, Object?>?;
    if (measured == null) continue;
    found = true;
    final use = InterfaceUse.fromJson(measured);
    stdout.writeln(
      '$path $name\n'
      '  members: ${use.members}, of them methods: ${use.methods}\n'
      '  implementers: ${use.implementers.join(', ')}\n'
      '  object literals and unnamed types: ${use.anonymous}\n'
      '  class of the same name: ${use.pair}\n'
      '  by the figures: ${use.suggestion?.name ?? 'someone has to look'}',
    );
    final others = measured['others']! as Map<String, Object?>;
    for (final MapEntry(key: type, value: places) in others.entries) {
      stdout.writeln('  $type is used as it:');
      for (final place in places! as List<Object?>) {
        stdout.writeln('    $place');
      }
    }
  }
  if (!found) {
    stderr.writeln('No interface $name in the ledger\'s files.');
    exitCode = 1;
  }
}
