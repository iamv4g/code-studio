import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/browser/controller/wheel_zoom.dart';
import 'package:donaco/src/editor/common/view_model/view_context.dart';
import 'package:test/test.dart';

import '../../../platform/theme/test/common/test_theme_service.dart';
import '../../test/browser/test_code_editor.dart';

const WheelKeys kNone = (alt: false, ctrl: false, meta: false, shift: false);
const WheelKeys kCtrl = (alt: false, ctrl: true, meta: false, shift: false);

void main() {
  late DisposableStore store;
  late List<void Function()> frames;
  late int now;

  setUp(() {
    store = DisposableStore();
    frames = [];
    now = 1000;
  });
  tearDown(() {
    store.dispose();
    editorZoom.level = 0;
    operatingSystem = .linux;
  });

  void withZoom(
    void Function(WheelZoom zoom, TestCodeEditor editor) body, {
    bool isOn = true,
  }) => withTestCodeEditor(
    'one',
    options: EditorOptions(mouseWheelZoom: isOn),
    (editor) => body(
      WheelZoom(
        ViewContext(editor.configuration, TestColorTheme(), editor.viewModel),
        scheduleAtNextAnimationFrame: (callback) {
          frames.add(callback);
          return toDisposable(() => frames.remove(callback));
        },
        now: () => now,
      ),
      editor,
    ),
  );

  void nextFrame() {
    final callbacks = frames.toList();
    frames.clear();
    for (final callback in callbacks) {
      callback();
    }
  }

  test('a notch of the wheel zooms by one level, up makes the text larger', () {
    withZoom((zoom, editor) {
      zoom.turnWheel(0, 1, kCtrl)!();
      nextFrame();
      expect(editorZoom.level, 1);
      // How far it turned does not count.
      for (var i = 0; i < 2; i++) {
        zoom.turnWheel(0, -3, kCtrl)!();
      }
      nextFrame();
      expect(editorZoom.level, -1);
    });
  });

  test('a turn to the side does not zoom', () {
    withZoom((zoom, _) {
      expect(zoom.turnWheel(1, 0, kCtrl), isNull);
    });
  });

  test('does nothing for a user who has not switched it on', () {
    withZoom((zoom, editor) {
      expect(zoom.turnWheel(0, 1, kCtrl), isNull);
      expect(zoom.turnWheel(0, 0.3, kCtrl), isNull);
      expect(zoom.begin(kCtrl), isFalse);
      expect(frames, isEmpty);
      editor.configuration.updateOptions(EditorOptions(mouseWheelZoom: true));
      expect(zoom.begin(kCtrl), isTrue);
    }, isOn: false);
  });

  test('needs Ctrl, or Cmd on macOS, and no other key', () {
    withZoom((zoom, _) {
      for (final (system, expected) in const <(OperatingSystem, Set<String>)>[
        (.linux, {'c'}),
        (.windows, {'c'}),
        (.macintosh, {'c', 'm', 'cm'}),
      ]) {
        operatingSystem = system;
        expect({
          for (final keys in const ['', 'c', 'm', 'cm', 'ca', 'cs', 'ma', 'ms'])
            if (zoom.begin((
              alt: keys.contains('a'),
              ctrl: keys.contains('c'),
              meta: keys.contains('m'),
              shift: keys.contains('s'),
            )))
              keys,
        }, expected);
      }
    });
  });

  test('the first turn of a trackpad decides for the whole gesture', () {
    withZoom((zoom, _) {
      expect(zoom.turnWheel(0, 0.3, kNone), isNull);
      now += 50;
      // As when the text still moves after the fingers have left.
      expect(zoom.turnWheel(0, 0.3, kCtrl), isNull);
      now += 51;
      zoom.turnWheel(0, 0.3, kCtrl)!();
      now += 50;
      zoom.turnWheel(0, 0.7, kNone)!();
      nextFrame();
      expect(editorZoom.level, closeTo(0.2, 1e-9));
      // The next one goes on from there.
      now += 51;
      zoom.turnWheel(0, -0.5, kCtrl)!();
      nextFrame();
      expect(editorZoom.level, closeTo(0.1, 1e-9));
    });
  });

  test('what another widget has taken does not zoom', () {
    withZoom((zoom, _) {
      expect(zoom.turnWheel(0, 1, kCtrl), isNotNull);
      expect((editorZoom.level, frames.length), (0, 0));
    });
  });

  test('five notches of two fingers zoom by one level', () {
    withZoom((zoom, _) {
      editorZoom.level = 2;
      expect(zoom.begin(kCtrl), isTrue);
      zoom
        ..moveBy(4)
        ..moveBy(3.5);
      nextFrame();
      expect(editorZoom.level, 3.5);
    });
  });

  test('each movement of a pinch zooms by one level', () {
    withZoom((zoom, _) {
      editorZoom.level = 2;
      zoom
        ..begin(kCtrl)
        ..pinchTo(1.1)
        ..pinchTo(1.1)
        ..pinchTo(1.5);
      nextFrame();
      expect(editorZoom.level, 4);
      zoom.pinchTo(1.4);
      nextFrame();
      expect(editorZoom.level, 3);
      // The next one begins anew.
      zoom
        ..begin(kCtrl)
        ..pinchTo(1.1);
      nextFrame();
      expect(editorZoom.level, 4);
    });
  });

  test('changes the text once for each frame', () {
    withZoom((zoom, _) {
      final levels = <double>[];
      store.add(editorZoom.onDidChange.listen(levels.add));
      zoom.begin(kCtrl);
      for (var i = 0; i < 10; i++) {
        zoom.moveBy(1);
      }
      expect(frames, hasLength(1));
      nextFrame();
      expect(levels, [2]);
      expect(frames, isEmpty);
      // A gesture that begins before the frame counts on.
      zoom
        ..moveBy(5)
        ..begin(kCtrl)
        ..moveBy(5);
      nextFrame();
      expect(levels, [2, 4]);
    });
  });

  test('each notch counts, whatever comes before the next frame', () {
    withZoom((zoom, _) {
      editorZoom.level = 20;
      zoom.turnWheel(0, 1, kCtrl)!();
      zoom.turnWheel(0, -1, kCtrl)!();
      expect(editorZoom.level, 19);
      // Another command sets it back.
      zoom.turnWheel(0, 1, kCtrl)!();
      editorZoom.level = 0;
      nextFrame();
      expect(editorZoom.level, 0);
      // What two fingers did before is not lost.
      zoom
        ..begin(kCtrl)
        ..moveBy(10);
      zoom.turnWheel(0, 1, kCtrl)!();
      expect((editorZoom.level, frames.length), (3, 0));
    });
  });

  test('two fingers do nothing before a gesture begins or after its end', () {
    withZoom((zoom, editor) {
      zoom
        ..moveBy(5)
        ..pinchTo(2)
        ..begin(kNone)
        ..moveBy(5)
        ..pinchTo(2);
      expect(frames, isEmpty);
      zoom
        ..begin(kCtrl)
        ..moveBy(5)
        ..stop()
        ..moveBy(5)
        ..pinchTo(2);
      expect(frames, isEmpty);
      // The next one begins where the text is.
      zoom
        ..begin(kCtrl)
        ..moveBy(5);
      nextFrame();
      expect(editorZoom.level, 1);
      editorZoom.level = 0;
      zoom.begin(kCtrl);
      editor.configuration.updateOptions(EditorOptions(mouseWheelZoom: false));
      zoom.moveBy(5);
      expect((editorZoom.level, frames.length), (0, 0));
    });
  });

  test('leaves no frame behind', () {
    withZoom((zoom, _) {
      zoom
        ..begin(kCtrl)
        ..moveBy(5)
        ..dispose();
      expect(frames, isEmpty);
    });
  });
}
