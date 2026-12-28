// Local only: compares one scenario with N inputs. some.dart SCENARIO CASES SEED
import 'dart:convert';
import 'dart:io';
import 'package:code_studio_parity/compare.dart';
import 'package:code_studio_parity/scenario.dart';
import 'package:code_studio_parity/scenarios.dart';
void main(List<String> a) {
  final s = scenarios.firstWhere((it) => it.name == a[0]);
  final rng = Rng(int.parse(a[2]));
  final inputs = [for (var i = 0; i < int.parse(a[1]); i++) jsonDecode(jsonEncode(s.generate(rng)))];
  File('parity/build/only/some.jsonl').writeAsStringSync('${jsonEncode({a[0]: inputs})}\n');
  final r = Process.runSync('node', ['parity/build/upstream.mjs', 'parity/build/only/some.jsonl', 'parity/build/only/someout.jsonl']);
  if (r.exitCode != 0) { print(r.stderr); exit(1); }
  final up = (jsonDecode(File('parity/build/only/someout.jsonl').readAsLinesSync().first) as Map)[a[0]] as List;
  final port = (jsonDecode(jsonEncode(runAll({a[0]: inputs}))) as Map)[a[0]] as List;
  final bad = [for (var i = 0; i < inputs.length; i++) if (findDifference(up[i], port[i], '') != null) i]
    ..sort((x, y) => jsonEncode(inputs[x]).length - jsonEncode(inputs[y]).length);
  print('${inputs.length} inputs, ${bad.length} differ, ${up.where((it) => '$it'.contains('threw')).length} threw');
  final signs = port.where((it) => jsonEncode(it).contains('true') || jsonEncode(it).contains('false')).length;
  print('$signs with a sign');
  for (final i in bad.take(3)) print('${jsonEncode(inputs[i])}\n up   ${jsonEncode(up[i])}\n port ${jsonEncode(port[i])}');
}
