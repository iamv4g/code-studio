// Upstream: upstream_packages/vscode-textmate/src/tests/json.test.ts
import 'dart:convert';

import 'package:test/test.dart';

// Upstream has a reader of its own for the lines of the rules, and otherwise
// takes `JSON.parse`. Here `dart:convert` reads the grammars.
void main() {
  void isValid(String json, Object? expected) =>
      expect(jsonDecode(json), expected);

  void isInvalid(String json) =>
      expect(() => jsonDecode(json), throwsFormatException, reason: json);

  test('JSON Invalid body', () {
    isInvalid('{}[]');
    isInvalid('*');
  });

  test('JSON Trailing Whitespace', () {
    isValid('{}\n\n', {});
  });

  test('JSON Objects', () {
    isValid('{}', {});
    isValid('{"key": "value"}', {'key': 'value'});
    isValid(
      '{"key1": true, "key2": 3, "key3": [null], "key4": { "nested": {}}}',
      {
        'key1': true,
        'key2': 3,
        'key3': [null],
        'key4': {'nested': <String, Object?>{}},
      },
    );
    isValid('{"constructor": true }', {'constructor': true});

    isInvalid('{');
    isInvalid('{3:3}');
    isInvalid("{'key': 3}");
    isInvalid('{"key" 3}');
    isInvalid('{"key":3 "key2": 4}');
    isInvalid('{"key":42, }');
    isInvalid('{"key:42');
  });

  test('JSON Arrays', () {
    isValid('[]', []);
    isValid('[1, 2]', [1, 2]);
    isValid('[1, "string", false, {}, [null]]', [
      1,
      'string',
      false,
      <String, Object?>{},
      [null],
    ]);

    isInvalid('[');
    isInvalid('[,]');
    isInvalid('[1 2]');
    isInvalid('[true false]');
    isInvalid('[1, ]');
    isInvalid('[[]');
    isInvalid('["something"');
    isInvalid('[magic]');
  });

  test('JSON Strings', () {
    isValid('["string"]', ['string']);
    isValid(r'["\"\\\/\b\f\n\r\t\u1234\u12AB"]', [
      '"\\/\b\f\n\r\t\u1234\u12AB',
    ]);
    isValid(r'["\\"]', [r'\']);

    isInvalid('["');
    isInvalid('["]');
    isInvalid(r'["\z"]');
    isInvalid(r'["\u"]');
    isInvalid(r'["\u123"]');
    isInvalid(r'["\u123Z"]');
    isInvalid("['string']");
  });

  test('Numbers', () {
    isValid('[0, -1, 186.1, 0.123, -1.583e+4, 1.583E-4, 5e8]', [
      ...[0, -1, 186.1, 0.123, -15830, 0.0001583, 500000000],
    ]);
  });

  test('JSON misc', () {
    isValid('{}', {});
    isValid('[null]', [null]);
    isValid('{"a":true}', {'a': true});
    isValid('{\n\t"key" : {\n\t"key2": 42\n\t}\n}', {
      'key': {'key2': 42},
    });
    isValid('{"key":[{"key2":42}]}', {
      'key': [
        {'key2': 42},
      ],
    });
    isValid('{\n\t\n}', {});
    isValid('{\n"first":true\n\n}', {'first': true});
    isValid('{\n"key":32,\n\n"key2":45}', {'key': 32, 'key2': 45});
    isValid('{"a": 1,\n\n"d": 2}', {'a': 1, 'd': 2});
    isValid('{"a": 1, "a": 2}', {'a': 2});
    isValid('{"a": { "a": 2, "a": 3}}', {
      'a': {'a': 3},
    });
    isValid('[{ "a": 2, "a": 3}]', [
      {'a': 3},
    ]);
    isValid('{"key1":"first string", "key2":["second string"]}', {
      'key1': 'first string',
      'key2': ['second string'],
    });

    isInvalid('{\n"key":32,\nerror\n}');
  });
}
