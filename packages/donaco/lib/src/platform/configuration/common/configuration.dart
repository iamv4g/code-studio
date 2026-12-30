import '../../../base/common/event.dart';
import '../../../base/common/uri.dart';

/// Where a value of the configuration is asked for.
class const ConfigurationOverrides({
  /// The id of the language whose own settings win over the common ones.
  final String? overrideIdentifier,

  /// The text whose folder can have settings of its own.
  final ResourceUri? resource,
});

/// What changed in the configuration.
class const ConfigurationChange({
  /// The settings that changed for all languages.
  required final List<String> keys,

  /// The settings that changed for one language.
  final List<({String overrideIdentifier, List<String> keys})> overrides =
      const [],
});

abstract interface class IConfigurationChangeEvent {
  ConfigurationChange get change;
}

/// Gives the values of the settings, which an application keeps.
///
/// Only what the editor needs so far.
abstract interface class IConfigurationService {
  Event<IConfigurationChangeEvent> get onDidChangeConfiguration;

  /// The value of the setting [section], or null if there is none.
  ///
  /// It comes from a file that a user writes, so that it can be any value of
  /// JSON. Who asks for it has to check what it got.
  Object? getValue(String section, [ConfigurationOverrides? overrides]);
}
