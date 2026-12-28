import 'dart:io';

/// The program, from the root of the repository. What npm has beside it for the
/// shell cannot be started on Windows.
final String esbuild = Platform.isWindows
    ? 'parity/node_modules/@esbuild/win32-x64/esbuild.exe'
    : 'parity/node_modules/.bin/esbuild';
