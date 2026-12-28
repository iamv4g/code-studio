import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'session_bus.dart';

/// Asks the system whether a screen reader runs. It only reads.
///
/// A system that does not know it, or that has not what is called here, has none.
Future<bool> askForScreenReader({
  String? system,
  ISystemCalls calls = const _NativeCalls(),
  Map<String, String>? environment,
}) async {
  try {
    return switch (system ?? Platform.operatingSystem) {
      'macos' => calls.askWorkspace('isVoiceOverEnabled'),
      'windows' => _hasFlag(calls) || _hasNarrator(calls),
      // Since at-spi2-core 2.61 this says whether a program listens. In older ones
      // it goes on with the first start of Orca, and never off.
      'linux' =>
        // Its timer is none of a widget test, whose clock stands still.
        await Zone.root.run<Future<bool?>>(
              () => readSessionBusFlag(
                service: 'org.a11y.Bus',
                path: '/org/a11y/bus',
                interface: 'org.a11y.Status',
                property: 'IsEnabled',
                environment: environment ?? Platform.environment,
              ),
            ) ??
            false,
      _ => false,
    };
  } on ArgumentError {
    return false; // A function is not there.
  }
}

/// `SPI_GETSCREENREADER`, which NVDA sets while it runs.
bool _hasFlag(ISystemCalls calls) {
  final flag = Uint32List(1);
  return calls.systemParametersInfo(0x46, 0, flag, 0) != 0 && flag[0] != 0;
}

/// Narrator does not set that flag. Microsoft says nothing of this value, by which
/// Chromium finds it.
bool _hasNarrator(ISystemCalls calls) {
  const currentUser = -0x7fffffff;
  const isNumber = 0x10;
  final value = Uint32List(1);
  final error = calls.regGetValue(
    currentUser,
    r'Software\Microsoft\Narrator\NoRoam',
    'RunningState',
    isNumber,
    value,
    Uint32List.fromList([value.lengthInBytes]),
  );
  return error == 0 && value[0] != 0;
}

/// What is called of the systems. A test has others.
abstract interface class ISystemCalls {
  /// Asks the `NSWorkspace` of macOS something that is true or false.
  bool askWorkspace(String selector);

  /// `SystemParametersInfoW` of Windows.
  int systemParametersInfo(
    int action,
    int parameter,
    Uint32List value,
    int change,
  );

  /// `RegGetValueW` of Windows, which writes the number into [value].
  int regGetValue(
    int key,
    String path,
    String name,
    int flags,
    Uint32List value,
    Uint32List size,
  );
}

class const _NativeCalls() implements ISystemCalls {
  @override
  bool askWorkspace(String selector) => _ask(
    _send(
      _objcClass(_toC('NSWorkspace').address),
      _selector(_toC('sharedWorkspace').address),
    ),
    _selector(_toC(selector).address),
  );

  @override
  int systemParametersInfo(
    int action,
    int parameter,
    Uint32List value,
    int change,
  ) => _systemParametersInfo(action, parameter, value.address, change);

  @override
  int regGetValue(
    int key,
    String path,
    String name,
    int flags,
    Uint32List value,
    Uint32List size,
  ) => _regGetValue(
    key,
    _toWide(path).address,
    _toWide(name).address,
    flags,
    nullptr,
    value.address,
    size.address,
  );
}

Uint8List _toC(String text) => utf8.encode('$text\x00');
Uint16List _toWide(String text) => .fromList('$text\x00'.codeUnits);

@Native<Pointer<Void> Function(Pointer<Uint8>)>(
  symbol: 'objc_getClass',
  isLeaf: true,
)
external Pointer<Void> _objcClass(Pointer<Uint8> name);

@Native<Pointer<Void> Function(Pointer<Uint8>)>(
  symbol: 'sel_registerName',
  isLeaf: true,
)
external Pointer<Void> _selector(Pointer<Uint8> name);

@Native<Pointer<Void> Function(Pointer<Void>, Pointer<Void>)>(
  symbol: 'objc_msgSend',
)
external Pointer<Void> _send(Pointer<Void> object, Pointer<Void> selector);

@Native<Bool Function(Pointer<Void>, Pointer<Void>)>(symbol: 'objc_msgSend')
external bool _ask(Pointer<Void> object, Pointer<Void> selector);

@Native<Int32 Function(Uint32, Uint32, Pointer<Uint32>, Uint32)>(
  symbol: 'SystemParametersInfoW',
  isLeaf: true,
)
external int _systemParametersInfo(
  int action,
  int parameter,
  Pointer<Uint32> value,
  int change,
);

@Native<
  Int32 Function(
    IntPtr,
    Pointer<Uint16>,
    Pointer<Uint16>,
    Uint32,
    Pointer<Void>,
    Pointer<Uint32>,
    Pointer<Uint32>,
  )
>(symbol: 'RegGetValueW', isLeaf: true)
external int _regGetValue(
  int key,
  Pointer<Uint16> path,
  Pointer<Uint16> name,
  int flags,
  Pointer<Void> type,
  Pointer<Uint32> value,
  Pointer<Uint32> size,
);
