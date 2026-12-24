import 'dart:typed_data';

import 'package:donaco/src/editor/common/encoded_token_attributes.dart';
import 'package:donaco/src/editor/common/languages.dart';
import 'package:donaco/src/editor/common/model.dart';

/// The state between two lines: whether a comment is open.
class const CommentState({required final bool isOpen}) implements IState {
  @override
  IState clone() => CommentState(isOpen: isOpen);

  @override
  bool equals(IState other) => other is CommentState && isOpen == other.isOpen;

  @override
  String toString() => isOpen ? 'comment' : 'code';
}

/// A tokenizer that only knows the comments between `/*` and `*/`, and throws
/// for a line that has `throw`.
class CommentTokenizer implements ITokenizationSupport {
  /// The lines it was called for.
  final List<String> lines = [];

  /// How often it was called.
  int calls = 0;

  /// Returns [lines] and empties them.
  List<String> takeLines() {
    final result = [...lines];
    lines.clear();
    return result;
  }

  @override
  bool backgroundTokenizerShouldOnlyVerifyTokens = false;

  IBackgroundTokenizer? Function(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  )
  onCreateBackgroundTokenizer = (_, _) => null;

  @override
  IBackgroundTokenizer? createBackgroundTokenizer(
    ITextModel textModel,
    IBackgroundTokenizationStore store,
  ) => onCreateBackgroundTokenizer(textModel, store);

  @override
  IState getInitialState() => const CommentState(isOpen: false);

  @override
  TokenizationResult tokenize(
    String line,
    IState state, {
    required bool hasEol,
  }) => throw UnimplementedError();

  @override
  EncodedTokenizationResult tokenizeEncoded(
    String line,
    IState state, {
    required bool hasEol,
  }) {
    calls++;
    lines.add(hasEol ? line : '$line without its end');
    if (line.contains('throw')) {
      throw StateError('throw');
    }
    var isOpen = (state as CommentState).isOpen;
    // Whether the token at each start is a comment
    final starts = {0: isOpen};
    var end = 0;
    while (true) {
      final delimiter = line.indexOf(isOpen ? '*/' : '/*', end);
      if (delimiter < 0) {
        break;
      }
      // Both delimiters belong to the comment.
      end = delimiter + 2;
      isOpen = !isOpen;
      if (isOpen) {
        starts[delimiter] = true;
      } else if (end < line.length) {
        starts[end] = false;
      }
    }
    final tokens = [
      for (final MapEntry(key: start, value: isComment) in starts.entries) ...[
        start,
        (isComment ? StandardTokenType.comment : StandardTokenType.other)
                    .index <<
                kTokenTypeOffset |
            1,
      ],
    ];
    return EncodedTokenizationResult(
      Uint32List.fromList(tokens),
      const [],
      CommentState(isOpen: isOpen),
    );
  }
}
