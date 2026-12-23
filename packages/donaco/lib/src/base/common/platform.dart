/// The systems whose conventions the editor follows.
enum OperatingSystem { windows, macintosh, linux }

/// The system on which the user works.
///
/// Upstream finds it out by itself. This package cannot, because pure Dart
/// knows neither the process nor the browser, so the application sets it
/// before it uses the editor.
OperatingSystem operatingSystem = .linux;

bool get isWindows => operatingSystem == .windows;
