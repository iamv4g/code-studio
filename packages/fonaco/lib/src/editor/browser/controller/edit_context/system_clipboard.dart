import 'package:donaco/donaco.dart';
import 'package:donaco/view.dart';
import 'package:flutter/services.dart';

/// The clipboard of the system, as Flutter gives it: only text. All editors share
/// it, so that one knows what another one has copied.
final IEditorClipboard systemClipboard = PlainTextClipboard(
  read: () async => (await Clipboard.getData(Clipboard.kTextPlain))?.text,
  write: (text) => Clipboard.setData(ClipboardData(text: text)),
);
