import 'package:code_studio_tools/purity.dart';
import 'package:test/test.dart';

void main() {
  test('accepts pure libraries', () {
    expect(
      findForbiddenImports('''
import 'dart:math' as math;
import 'package:collection/collection.dart';
import '../range.dart' show Range;
'''),
      isEmpty,
    );
  });

  test('rejects platform libraries', () {
    expect(
      findForbiddenImports('''
import 'dart:io';
export "dart:ui";
import 'package:flutter/widgets.dart';
import 'stub.dart' if (dart.library.js_interop) 'package:web/web.dart';
'''),
      [
        'dart:io',
        'dart:ui',
        'package:flutter/widgets.dart',
        'package:web/web.dart',
      ],
    );
  });
}
