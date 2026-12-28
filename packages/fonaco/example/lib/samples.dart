/// The files that the example can open. Each is made when it is opened.
enum Sample(final String label, final String Function() create) {
  small('Small', _createSmall),
  millionLines('A million lines', _createMillionLines),
  longLines('Long lines', _createLongLines),
}

String _createSmall() => '''
import 'package:donaco/donaco.dart';

/// Tiếng Việt, 中文, العربية and 👩‍👩‍👧 are in one line.
void main() {
  final greeting = 'Xin chào';
  for (var i = 0; i < 3; i++) {
\tprint('\$greeting \$i'); // indented with a tab
  }
}
''';

const _kWords = [
  'const',
  'value',
  '=>',
  'Tiếng',
  'return',
  'list[i]',
  '===',
  '{ name }',
];

String _createMillionLines() {
  final buffer = StringBuffer();
  for (var line = 1; line <= 1000000; line++) {
    buffer.write('  ' * (line % 4));
    for (var i = 0; i < 3 + line % 9; i++) {
      buffer
        ..write(_kWords[(line * 7 + i * 5) % _kWords.length])
        ..write(' ');
    }
    buffer.writeln('// $line');
  }
  return buffer.toString();
}

String _createLongLines() => [
  for (var line = 1; line <= 100; line++)
    [
      for (var i = 0; i < 20000; i++)
        _kWords[(line * 3 + i * 5) % _kWords.length],
    ].join(' '),
].join('\n');
