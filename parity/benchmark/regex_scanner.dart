import 'package:tonaco/src/regex/expression.dart';
import 'package:tonaco/src/regex/scanner.dart';

import 'measure.dart';

/// The same as in `regex_scanner.ts`: expressions as a grammar has them.
const _kPatterns = [
  r'\s*+(//).*$',
  r'/\*',
  r'\*/',
  r'\b(?:if|else|for|while|do|switch|case|default|break|continue|return|throw|try|catch|finally)\b',
  r'(?<![\w$.])(?:var|let|const|final|static|public|private|abstract|async|await|new|import|export)(?![\w$])',
  r'\b(class|interface|enum|extends|implements)\s+([A-Za-z_$][\w$]*)',
  r'(?<!\.)\b(?:true|false|null|undefined|this|super)\b',
  r'\b0[xX]\h[\h_]*\b',
  r'(?<![\w$])(?:\d[\d_]*)(?:\.\d+)?(?:[eE][+-]?\d+)?\b',
  r'"(?:[^"\\\n]|\\.)*+"',
  r"'(?:[^'\\\n]|\\.)*+'",
  r'`',
  r'\$\{',
  r'(?<=[=(,\[!&|?:]|^|return)\s*(/)(?![/*])(?=(?:[^/\\\[\n]|\\.|\[(?:[^\]\\\n]|\\.)*\])+/[gimsuy]*)',
  r'([A-Za-z_$][\w$]*)\s*(?=\()',
  r'(\.)\s*([A-Za-z_$][\w$]*)(?!\s*\()',
  r'\b[A-Z][\w$]*\b(?=\s*[<\s])',
  r'(?=(?:async\s+)?(?:\((?:[^()]|\([^()]*\))*\)|[A-Za-z_$][\w$]*)\s*=>)',
  r'=>',
  r'===?|!==?|<=|>=|&&|\|\||\?\?',
  r'[-+*/%&|^~<>=!?]',
  r'@[A-Za-z_$][\w$]*',
  r'[{}()\[\]]',
  r'[;,:]',
  r'\b[A-Za-z_$][\w$]*\b',
];

/// Lines of code, the same as in `regex_scanner.ts`.
const _kLines = [
  r"import { value } from './some/module.js';",
  r'',
  r'/** What a line of comment says, with some words. */',
  r'export class Example extends Base {',
  r'  private readonly items = new Map<string, number>();',
  r'  constructor(name, size = 0x1f, factor = 1.5e3) {',
  r'    super(name);',
  r'    this.size = size * factor; // the size in all units',
  r'    for (let i = 0; i < size; i++) {',
  r'      if (this.items.has(name) && i !== 12) continue;',
  r'      this.items.set(`${name}`, i ?? 1000);',
  r'    }',
  r'  }',
  r'  @override',
  r'  find(text) {',
  r'    const match = /^[a-z]+\/(\d+)$/.exec(text.trim());',
  r'''    return match === null ? undefined : other(match[1], "found: \"it\"", 'one');''',
  r'  }',
  r'  every = async (first, second) => await first.map((item) => item.value + second.länge);',
  r'                    deepIndentation.of(a.chain).that.goes.on(and, on);',
  r'}',
];

Scanner _newScanner() =>
    Scanner([for (final pattern in _kPatterns) Expression(pattern)]);

/// Finds one match after the other in [text], as a grammar does.
int _tokens(Scanner scanner, ScannedLine line, String text) {
  line.start(text);
  var sum = 0;
  var at = 0;
  while (at < text.length) {
    final match = scanner.find(line, at);
    if (match == null) break;
    sum = (sum * 31 + match.index * 7 + match.start + match.end) % 1000003;
    at = match.end > at ? match.end : at + 1;
  }
  return sum;
}

void main() {
  final line = ScannedLine();
  final scanner = _newScanner();
  final texts = [for (final text in _kLines) '$text\n'];
  final long = _kLines.join(' ');
  var sum = 0;
  for (final text in texts) {
    sum = (sum * 31 + _tokens(scanner, line, text)) % 1000003;
  }
  check('lines', sum);
  check('a long line', _tokens(scanner, line, long * 10));

  measure('lines: all matches of one', texts.length, (_) {
    for (final text in texts) {
      sum += _tokens(scanner, line, text) & 1;
    }
  });
  for (final count in [1, 10, 100]) {
    if (!isWanted('long')) break;
    final text = long * count;
    measure(
      'long: all matches in 1000 of ${text.length} characters',
      text.length ~/ 1000,
      (_) {
        sum += _tokens(scanner, line, text) & 1;
      },
    );
  }
  measure('new: a scanner with its first line', 1, (_) {
    sum += _tokens(_newScanner(), line, texts[8]) & 1;
  });
  measure('new: a scanner with all lines', 1, (_) {
    final scanner = _newScanner();
    for (final text in texts) {
      sum += _tokens(scanner, line, text) & 1;
    }
  });
  keep(sum);
}
