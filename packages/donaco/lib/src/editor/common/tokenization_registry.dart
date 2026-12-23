import '../../base/common/color.dart';
import '../../base/common/event.dart';
import '../../base/common/lifecycle.dart';
import 'encoded_token_attributes.dart';
import 'languages.dart';

class TokenizationRegistry<TSupport extends Object>()
    implements ITokenizationRegistry<TSupport> {
  final Map<String, TSupport> _tokenizationSupports = {};
  final Map<String, _TokenizationSupportFactoryData<TSupport>> _factories = {};

  final _onDidChange = Emitter<TokenizationSupportChangedEvent>();
  @override
  Event<TokenizationSupportChangedEvent> get onDidChange => _onDidChange.event;

  @override
  List<EditorColor>? get colorMap => _colorMap;
  List<EditorColor>? _colorMap;

  @override
  void handleChange(List<String> languageIds) =>
      _onDidChange.fire(.new(changedLanguages: languageIds));

  @override
  IDisposable register(String languageId, TSupport support) {
    _tokenizationSupports[languageId] = support;
    handleChange([languageId]);
    return toDisposable(() {
      if (!identical(_tokenizationSupports[languageId], support)) {
        return;
      }
      _tokenizationSupports.remove(languageId);
      handleChange([languageId]);
    });
  }

  @override
  TSupport? get(String languageId) => _tokenizationSupports[languageId];

  @override
  IDisposable registerFactory(
    String languageId,
    ILazyTokenizationSupport<TSupport> factory,
  ) {
    _factories[languageId]?.dispose();
    final data = _TokenizationSupportFactoryData(this, languageId, factory);
    _factories[languageId] = data;
    return toDisposable(() {
      if (!identical(_factories[languageId], data)) {
        return;
      }
      _factories.remove(languageId);
      data.dispose();
    });
  }

  @override
  Future<TSupport?> getOrCreate(String languageId) async {
    // check first if the support is already set
    if (get(languageId) case final support?) {
      return support;
    }

    final factory = _factories[languageId];
    if (factory == null || factory.isResolved) {
      // no factory or factory.resolve already finished
      return null;
    }

    await factory.resolve();
    return get(languageId);
  }

  @override
  bool isResolved(String languageId) =>
      get(languageId) != null || (_factories[languageId]?.isResolved ?? true);

  @override
  void setColorMap(List<EditorColor> colorMap) {
    _colorMap = colorMap;
    _onDidChange.fire(
      .new(
        changedLanguages: [..._tokenizationSupports.keys],
        changedColorMap: true,
      ),
    );
  }

  @override
  EditorColor? get defaultBackground =>
      _colorMap?.elementAtOrNull(ColorId.defaultBackground.value);
}

class _TokenizationSupportFactoryData<TSupport extends Object>(
  final TokenizationRegistry<TSupport> _registry,
  final String _languageId,
  final ILazyTokenizationSupport<TSupport> _factory,
) extends Disposable {
  bool _isDisposed = false;

  bool get isResolved => _isResolved;
  bool _isResolved = false;

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }

  Future<void> resolve() => _resolved;

  late final Future<void> _resolved = _create();

  Future<void> _create() async {
    final value = await _factory.tokenizationSupport;
    _isResolved = true;
    if (value != null && !_isDisposed) {
      registerDisposable(_registry.register(_languageId, value));
    }
  }
}
