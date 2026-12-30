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

  test('dextmate knows nothing of donaco', () {
    const source = '''
import 'dart:typed_data';
import 'package:donaco/donaco.dart';
import 'package:meta/meta.dart';
import 'package:dextmate/dextmate.dart';
''';
    expect(findForbiddenImports(source, package: 'dextmate'), [
      'package:donaco/donaco.dart',
    ]);
  });

  test('avide_textmate joins the two, and neither knows it', () {
    const source = '''
import 'dart:async';
import 'dart:io';
import 'package:avide_textmate/avide_textmate.dart';
import 'package:dextmate/dextmate.dart';
import 'package:donaco/donaco.dart';
import 'package:fonaco/fonaco.dart';
''';
    expect(findForbiddenImports(source, package: 'avide_textmate'), [
      'dart:io',
      'package:fonaco/fonaco.dart',
    ]);
    const own = "import 'package:avide_textmate/avide_textmate.dart';";
    for (final package in ['donaco', 'dextmate']) {
      expect(findForbiddenImports(own, package: package), hasLength(1));
    }
    expect(kPurePackages, ['donaco', 'dextmate', 'avide_textmate']);
  });

  test('finds what comes from outside the directory', () {
    expect(
      findImportsFromOutside('''
import 'dart:typed_data';
import 'package:meta/meta.dart';
import 'node.dart';
import '../grammar.dart';
export 'package:dextmate/dextmate.dart';
'''),
      ['../grammar.dart', 'package:dextmate/dextmate.dart'],
    );
  });
}
