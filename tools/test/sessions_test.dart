import 'dart:convert';

import 'package:code_studio_tools/sessions.dart';
import 'package:test/test.dart';

void main() {
  String answer(int read, {bool ofAgent = false}) => jsonEncode({
    'type': 'assistant',
    'isSidechain': ofAgent,
    'message': {
      'usage': {
        'input_tokens': 2,
        'cache_creation_input_tokens': 1000,
        'cache_read_input_tokens': read,
        'output_tokens': 400,
      },
    },
  });

  Session session(String id, {String status = 'busy', int? context}) =>
      Session(id: id, name: id, status: status, context: context);

  group('contextTokens', () {
    test('takes the last answer, with what comes from the cache', () {
      expect(contextTokens([answer(5000), answer(90000)]), 91002);
    });

    test('passes over agents, other lines and lines that are cut', () {
      expect(
        contextTokens([
          answer(5000),
          answer(90000, ofAgent: true),
          '{"type":"user","message":{"content":"\\"usage\\""}}',
          answer(70000).substring(20),
          '',
        ]),
        6002,
      );
    });

    test('passes over an answer that no model gave', () {
      final synthetic = jsonEncode({
        'type': 'assistant',
        'message': {
          'usage': {
            'input_tokens': 0,
            'cache_creation_input_tokens': 0,
            'cache_read_input_tokens': 0,
          },
        },
      });
      expect(contextTokens([answer(5000), synthetic]), 6002);
    });

    test('knows nothing without an answer', () {
      expect(contextTokens(['{"type":"user"}']), isNull);
    });
  });

  test('keeps the sessions of the repository and of its worktrees', () {
    final sessions = parseSessions(
      jsonEncode([
        {'sessionId': 'a', 'cwd': '/repo', 'name': 'One', 'status': 'idle'},
        {'sessionId': 'b', 'cwd': '/repo/.claude/worktrees/Two'},
        {'sessionId': 'c', 'cwd': '/repository', 'name': 'Other'},
      ]),
      root: '/repo',
      contextOf: (id) => id == 'a' ? 7 : null,
    );
    expect(
      [for (final s in sessions) (s.id, s.name, s.status, s.context)],
      [('a', 'One', 'idle', 7), ('b', 'b', 'unknown', null)],
    );
  });

  test('a session is full from the limit on', () {
    expect(session('a', context: kRenewalLimit - 1).concern, isNull);
    expect(session('a', context: kRenewalLimit).concern, contains('full'));
    expect(session('a').concern, isNull);
  });

  test('tells a concern once', () {
    final before = [
      session('a', context: kRenewalLimit),
      session('b', context: 10),
      session('c', status: 'waiting'),
    ];
    final now = [
      session('a', context: kRenewalLimit + 5000),
      session('b', context: kRenewalLimit),
      session('c', status: 'waiting'),
      session('d', status: 'waiting'),
    ];
    expect([for (final s in newConcerns(before, now)) s.id], ['b', 'd']);
    // One that waited and is full is a new concern when it goes on.
    expect(
      newConcerns([now[3]], [session('d', context: 300000)]),
      hasLength(1),
    );
  });

  test('lists the fullest first', () {
    expect(
      formatSessions([
        session('small', context: 50999),
        session('none', status: 'idle'),
        session('big', context: 316000),
      ]),
      ' 316k  busy      big is full: no new group, hand over\n'
      '  50k  busy      small\n'
      '    ?  idle      none',
    );
  });
}
