import 'package:donaco/donaco.dart';
import 'package:donaco/src/editor/common/languages/language_configuration.dart';
import 'package:donaco/src/editor/common/languages/language_configuration_registry.dart';

class TestLanguageConfigurationService()
    extends Disposable
    implements ILanguageConfigurationService {
  this {
    registerDisposable(_registry);
    registerDisposable(_onDidChange);
    registerDisposable(
      _registry.onDidChange.listen(
        (event) => _onDidChange.fire(.new(event.languageId)),
      ),
    );
  }

  final _registry = LanguageConfigurationRegistry();

  final _onDidChange = Emitter<LanguageConfigurationServiceChangeEvent>();
  @override
  Event<LanguageConfigurationServiceChangeEvent> get onDidChange =>
      _onDidChange.event;

  @override
  IDisposable register(
    String languageId,
    LanguageConfiguration configuration, {
    int priority = 0,
  }) => _registry.register(languageId, configuration, priority: priority);

  @override
  ResolvedLanguageConfiguration getLanguageConfiguration(String languageId) =>
      _registry.getLanguageConfiguration(languageId) ??
      ResolvedLanguageConfiguration('unknown', const .new());
}
