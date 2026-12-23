// Upstream: src/vs/editor/test/common/model/linesTextBuffer/linesTextBufferBuilder.test.ts

import 'package:donaco/src/base/common/strings.dart';
import 'package:donaco/src/editor/common/model/piece_tree_text_buffer/piece_tree_text_buffer_builder.dart';
import 'package:test/test.dart';

void _testTextBufferFactory(
  String text,
  String eol, {
  required bool mightContainNonBasicAscii,
  required bool mightContainRtl,
}) {
  final builder = PieceTreeTextBufferBuilder()..acceptChunk(text);
  final textBuffer = builder.finish().create(.lf);

  expect(textBuffer.mightContainNonBasicAscii, mightContainNonBasicAscii);
  expect(textBuffer.mightContainRtl, mightContainRtl);
  expect(textBuffer.eol, eol);
}

void main() {
  group('ModelBuilder', () {
    test('t1', () {
      _testTextBufferFactory(
        '',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('t2', () {
      _testTextBufferFactory(
        'Hello world',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('t3', () {
      _testTextBufferFactory(
        'Hello world\nHow are you?',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('t4', () {
      _testTextBufferFactory(
        'Hello world\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('carriage return detection (1 \\r\\n 2 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\nIs everything good today?\nDo you enjoy the weather?',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('carriage return detection (2 \\r\\n 1 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\r\nIs everything good today?\nDo you enjoy the weather?',
        '\r\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('carriage return detection (3 \\r\\n 0 \\n)', () {
      _testTextBufferFactory(
        'Hello world\r\nHow are you?\r\nIs everything good today?\r\nDo you enjoy the weather?',
        '\r\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('BOM handling', () {
      _testTextBufferFactory(
        '${utf8BomCharacter}Hello world!',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });

    test('RTL handling 2', () {
      _testTextBufferFactory(
        'Hello world!זוהי עובדה מבוססת שדעתו',
        '\n',
        mightContainNonBasicAscii: true,
        mightContainRtl: true,
      );
    });

    test('RTL handling 3', () {
      _testTextBufferFactory(
        'Hello world!זוהי \nעובדה מבוססת שדעתו',
        '\n',
        mightContainNonBasicAscii: true,
        mightContainRtl: true,
      );
    });

    test('ASCII handling 1', () {
      _testTextBufferFactory(
        'Hello world!!\nHow do you do?',
        '\n',
        mightContainNonBasicAscii: false,
        mightContainRtl: false,
      );
    });
    test('ASCII handling 2', () {
      _testTextBufferFactory(
        'Hello world!!\nHow do you do?Züricha📚📚b',
        '\n',
        mightContainNonBasicAscii: true,
        mightContainRtl: false,
      );
    });
  });
}
