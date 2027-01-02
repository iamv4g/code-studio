import 'dart:async';

import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/completion_model.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_item.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_list.dart';
import 'package:donaco/src/editor/contrib/suggest/browser/suggest_memory.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

import '../../../../../base/test/common/utils.dart';
import '../../../../test/browser/whole_editor.dart';
import 'suggest_items.dart';

void main() {
  ensureNoErrorsAreReportedInTestSuite();

  late List<String> said;
  late CodeEditor editor;
  late SuggestList list;
  late List<String> focused;
  late int changes;
  late int askedForFocus;

  setUp(() {
    said = [];
    focused = [];
    changes = askedForFocus = 0;
    editor = createWholeEditor(
      'abc',
      services: createTestServices(announce: said.add, contributions: const []),
    );
    editor.position = const Position(1, 3);
    editor.onDidAskForFocus.listen((_) => askedForFocus++);
    list = SuggestList(editor, SuggestMemory())
      ..onDidFocus.listen((it) => focused.add(it.item.completion.label))
      ..onDidChange.listen((_) => changes++);
    addTearDown(list.dispose);
  });

  CompletionModel items(int count) => createCompletionModel([
    for (var i = 0; i < count; i++)
      createSuggestItem('item${'$i'.padLeft(3, '0')}', 0),
  ], '');

  CompletionModel one(
    CompletionItem item, [
    ProviderResult<CompletionItem> Function(CompletionItem, CancellationToken)?
    resolve,
  ]) => createCompletionModel([
    SuggestItem(
      item,
      SuggestAnswer(
        TestProvider((_, _, _, _) => null, resolve: resolve),
        CompletionList([item]),
        const Position(1, 1),
      ),
      defaultRange: const Range(1, 1, 1, 1),
      defaultInsertRange: const Range(1, 1, 1, 1),
    ),
  ], '');

  void show(
    CompletionModel model, {
    int index = 0,
    bool isAuto = false,
    bool isFrozen = false,
    bool hasFocus = true,
  }) => list.show(
    model,
    index: index,
    isAuto: isAuto,
    isFrozen: isFrozen,
    hasFocus: hasFocus,
  );

  test('tells the user who asked that the providers work', () {
    fakeAsync((time) {
      const delay = Duration(milliseconds: 50);
      list.showTriggered(isAuto: true, delay: delay);
      expect(time.pendingTimers, isEmpty);
      list.showTriggered(isAuto: false, delay: delay);
      time.elapse(const Duration(milliseconds: 49));
      expect(list.state, SuggestListState.hidden);
      time.elapse(const Duration(milliseconds: 1));
      expect(list.state, SuggestListState.loading);
      expect(list.message, 'Loading...');
      expect(list.position, const Position(1, 3));
      expect(changes, 1);

      show(items(0));
      expect(list.state, SuggestListState.empty);
      expect(list.message, 'No suggestions.');
      expect(said, ['Loading...', 'No suggestions.']);
      expect(list.focused, isNull);

      // It is there already.
      list.showTriggered(isAuto: false, delay: delay);
      expect(time.pendingTimers, isEmpty);
      list.hide();
      expect(list.isVisible, isFalse);
      expect(list.message, isNull);
    });
  });

  test('does not say so when the answer or the end comes before', () {
    fakeAsync((time) {
      const delay = Duration(milliseconds: 50);
      for (final end in [() => show(items(1)), list.hide, list.dispose]) {
        list
          ..hide()
          ..showTriggered(isAuto: false, delay: delay);
        end();
        expect(time.pendingTimers, isEmpty);
      }
      expect(said, isEmpty);
    });
  });

  test('nothing that nobody asked for is not shown', () {
    show(items(0), isAuto: true);
    expect(list.state, SuggestListState.hidden);
  });

  test('keeps what fitted while nothing does', () {
    final model = items(3);
    show(model, index: 1);
    expect(list.state, SuggestListState.open);
    show(model, isFrozen: true);
    expect(list.state, SuggestListState.frozen);
    expect(list.focusedIndex, 1);
    expect(list.items, hasLength(3));
    show(model);
    expect(list.state, SuggestListState.open);

    // There is nothing to keep in one that is empty or not there.
    for (final before in [() => show(items(0)), list.hide]) {
      before();
      show(model, isFrozen: true);
      expect(list.focusedIndex, 0);
      expect(list.state, SuggestListState.frozen);
    }
  });

  test('goes by lines, and around at the ends', () {
    show(items(3));
    list
      ..focusNext()
      ..focusNext()
      ..focusNext()
      ..focusPrevious()
      ..focusFirst()
      ..focusLast();
    expect(focused, [
      'item000',
      'item001',
      'item002',
      'item000',
      'item002',
      'item000',
      'item002',
    ]);
  });

  test('without the focus the first step is to the first item', () {
    for (final step in [
      list.focusNext, list.focusPrevious, list.focusFirst, //
    ]) {
      show(items(3), hasFocus: false);
      expect(list.focused, isNull);
      step();
      expect(list.focusedIndex, 0);
    }
  });

  test('without items nothing happens', () {
    show(items(0));
    list
      ..focusNext()
      ..focusPreviousPage()
      ..focusNextPage()
      ..focusLast()
      ..toggleDetails()
      ..toggleDetailsFocus()
      ..toggleExplaining()
      ..select(0);
    expect(list.focused, isNull);
    expect(list.areDetailsVisible, isFalse);
  });

  test('goes by pages: to the end of this one, and then to the next', () {
    list.visibleCount = 10;
    show(items(25));
    final places = <(int?, double)>[];
    void step(void Function() go) {
      go();
      places.add((list.focusedIndex, list.scrollTop));
    }

    for (var i = 0; i < 4; i++) {
      step(list.focusNextPage);
    }
    expect(places, [(9, 0), (19, 10), (24, 15), (24, 15)]);
    places.clear();
    for (var i = 0; i < 4; i++) {
      step(list.focusPreviousPage);
    }
    expect(places, [(15, 15), (5, 5), (0, 0), (0, 0)]);

    // From where the wheel went.
    places.clear();
    list.scrollTop = 7.6;
    step(list.focusNextPage);
    list.scrollTop = 7.6;
    step(list.focusPreviousPage);
    expect(places, [(16, 7.6), (8, 7.6)]);
  });

  test('keeps the item with the focus in view', () {
    list.visibleCount = 4.5;
    show(items(20), index: 10);
    expect(list.scrollTop, closeTo(9.67, 0.001));
    for (var i = 0; i < 4; i++) {
      list.focusNext();
    }
    expect(list.focusedIndex, 14);
    expect(list.scrollTop, 10.5);
    list
      ..focusPrevious()
      ..focusPrevious()
      ..focusPrevious()
      ..focusPrevious();
    expect(list.scrollTop, 10);
    list
      ..focusLast()
      ..visibleCount = 100;
    expect(list.scrollTop, 0);
  });

  test('has room for twelve items before a view says more', () {
    expect((list.position, list.longestLabel), (const Position(1, 1), 0));
    expect(list.scrollTop, 0);
    show(items(30), hasFocus: false);
    expect(list.scrollTop, 0);
    show(items(30));
    expect((list.scrollTop, list.longestLabel), (0, 'item000'.length));
    expect(list.position, const Position(1, 3));
    list.focusNextPage();
    expect(list.focusedIndex, 11);
    list.focusNextPage();
    list.hide();
    expect((list.scrollTop, list.longestLabel), (0, 0));
    show(items(30), index: 1);
    expect(list.scrollTop, closeTo(0.67, 0.001));
    list.visibleCount = 0.4;
    expect(list.visibleCount, 1);
  });

  test('a short list is one page', () {
    show(items(3), index: 1);
    list.focusNextPage();
    expect(list.focusedIndex, 2);
    list.focusPreviousPage();
    expect(list.focusedIndex, 0);
  });

  test('a click takes an item, and the text keeps the focus', () {
    final taken = <int>[];
    list.onDidSelect.listen((it) => taken.add(it.index));
    show(items(3));
    list.select(2);
    expect(taken, [2]);
    expect(list.focusedIndex, 0);
    expect(askedForFocus, 1);
  });

  group('details', () {
    const item = CompletionItem(
      label: 'foo',
      kind: .method,
      insertText: 'foo',
      detail: 'int foo()',
      documentation: MarkdownString('More'),
    );
    const bare = CompletionItem(
      label: 'foo',
      kind: .method,
      insertText: 'foo',
      detail: 'foo',
    );

    test('are shown for all lists until the user has enough', () {
      final storage = _Storage();
      final memory = SuggestMemory(storage);
      addTearDown(memory.dispose);
      final first = SuggestList(editor, memory);
      final second = SuggestList(editor, memory);
      for (final it in [first, second]) {
        addTearDown(it.dispose);
        it.show(
          one(item),
          index: 0,
          isAuto: false,
          isFrozen: false,
          hasFocus: true,
        );
      }
      expect(first.detailsItem, isNull);
      first.toggleDetails();
      expect(second.detailsItem?.completion, item);
      expect(SuggestMemory(storage).areDetailsVisible, isTrue);
      second.toggleDetails();
      expect(first.detailsItem, isNull);
      expect(SuggestMemory(storage).areDetailsVisible, isFalse);
    });

    test('have a documentation, or a detail that is not the label', () {
      for (final (detail, documentation, hasMore) in [
        (null, null, false),
        ('', null, false),
        ('foo', null, false),
        ('int', null, true),
        (null, const PlainText('more'), true),
      ]) {
        show(
          one(
            CompletionItem(
              label: 'foo',
              kind: .method,
              insertText: 'foo',
              detail: detail,
              documentation: documentation,
            ),
          ),
        );
        list.toggleDetails();
        expect(list.areDetailsVisible, hasMore);
        if (hasMore) list.toggleDetails();
      }
    });

    test('need something to show, or somebody who wants to see all', () {
      show(one(bare));
      list.toggleDetails();
      expect(list.areDetailsVisible, isFalse);
      list.toggleDetailsFocus();
      expect(list.state, SuggestListState.open);

      list.toggleExplaining();
      expect(list.isExplaining, isTrue);
      expect(list.detailsItem, isNotNull);
      list.toggleExplaining();
      expect(list.detailsItem, isNull);
      list
        ..toggleExplaining()
        ..hide();
      expect(list.isExplaining, isFalse);
    });

    test('get the keys and give them back', () {
      final moves = <SuggestDetailsMove>[];
      list.onDidMoveInDetails.listen(moves.add);
      show(one(item));
      list.toggleDetailsFocus();
      expect(list.state, SuggestListState.details);
      expect(list.areDetailsVisible, isTrue);
      list
        ..focusNextPage()
        ..focusPreviousPage()
        ..focusFirst()
        ..focusLast();
      expect(moves, const <SuggestDetailsMove>[
        .pageDown,
        .pageUp,
        .top,
        .bottom,
      ]);
      expect(askedForFocus, 0);

      list.toggleDetailsFocus();
      expect(list.state, SuggestListState.open);
      expect(askedForFocus, 1);
      list
        ..toggleDetailsFocus()
        ..focusNext();
      expect(list.state, SuggestListState.open);
      list
        ..toggleDetailsFocus()
        ..toggleDetails();
      expect(list.state, SuggestListState.open);
      expect(askedForFocus, 3);

      // Where the user is now is not known.
      list
        ..toggleDetailsFocus()
        ..hide();
      expect(askedForFocus, 3);
    });

    test('come from the provider, which can take its time', () {
      fakeAsync((time) {
        final answer = Completer<CompletionItem>();
        show(one(bare, (_, _) => answer.future));
        time.elapse(const Duration(milliseconds: 249));
        expect(list.areDetailsLoading, isFalse);
        time.elapse(const Duration(milliseconds: 1));
        expect(list.areDetailsLoading, isTrue);
        final before = changes;
        answer.complete(item);
        time.flushMicrotasks();
        expect(list.areDetailsLoading, isFalse);
        expect(changes, before + 1);
        expect(list.focused?.item.completion.detail, 'int foo()');
        expect(time.pendingTimers, isEmpty);
      });
    });

    test('are not asked for anymore when the focus goes on', () {
      fakeAsync((time) {
        final tokens = <CancellationToken>[];
        ProviderResult<CompletionItem> never(
          CompletionItem item,
          CancellationToken token,
        ) {
          tokens.add(token);
          return Completer<CompletionItem>().future;
        }

        for (final end in [() => show(items(1)), list.hide, list.dispose]) {
          show(one(bare, never));
          time.elapse(const Duration(seconds: 1));
          expect(list.areDetailsLoading, isTrue);
          end();
          expect(tokens.removeLast().isCancellationRequested, isTrue);
          expect(list.areDetailsLoading, isFalse);
          expect(time.pendingTimers, isEmpty);
        }
      });
    });
  });

  test('a screen reader hears the kind, and the details if they are shown', () {
    String say(CompletionItem item) {
      final model = one(item);
      show(model);
      return list.describe(model.items.single);
    }

    CompletionItem item({String? detail, String? description}) =>
        CompletionItem(
          label: 'foo',
          labelDetail: detail,
          labelDescription: description,
          kind: .method,
          insertText: 'foo',
          detail: 'int',
          documentation: const MarkdownString(' More'),
        );
    expect(say(item()), 'foo, Method');
    expect(say(item(detail: '(a)')), 'foo (a), Method');
    expect(say(item(description: 'dart:io')), 'foo, dart:io, Method');
    list.toggleDetails();
    expect(
      say(item(detail: '(a)', description: 'dart:io')),
      'foo (a), dart:io, Method, docs: int More',
    );
  });

  test('a page up goes to the first item of which all is to be seen', () {
    list
      ..show(
        items(30),
        index: 0,
        isAuto: false,
        isFrozen: false,
        hasFocus: true,
      )
      ..visibleCount = 10.7
      ..focusLast();
    expect(list.scrollTop, closeTo(19.3, 1e-9));
    list.focusPreviousPage();
    expect(list.focusedIndex, 20);
    expect(list.scrollTop, closeTo(19.3, 1e-9));
  });
}

class _Storage() implements ISuggestMemoryStorage {
  final _values = <(String, bool), String>{};

  @override
  String? read(String key, {required bool isShared}) =>
      _values[(key, isShared)];

  @override
  void write(String key, String value, {required bool isShared}) =>
      _values[(key, isShared)] = value;
}
