/// The [settings] with the names and the values of today, where they have those
/// of earlier versions. A new name that is set already keeps its value.
///
/// Null stands for an old name that has a new one now.
Map<String, Object?> migrateOptions(Map<String, Object?> settings) {
  final migration = _Migration(settings);
  for (final MapEntry(key: name, value: values) in _kNewValues.entries) {
    final value = migration.read(name);
    if (values.containsKey(value)) {
      migration.write(name, values[value]);
    }
  }
  _others.forEach((name, migrate) {
    if (migration.has(name)) {
      migrate(migration, migration.read(name));
    }
  });
  return migration.settings;
}

/// Settings, whose parts are named with dots.
class _Migration(Map<String, Object?> settings) {
  final Map<String, Object?> settings = {...settings};

  bool has(String name) {
    final (parent, last) = _find(name);
    return parent != null && parent.containsKey(last);
  }

  Object? read(String name) {
    final (parent, last) = _find(name);
    return parent?[last];
  }

  /// The object that holds a part, if there is one, and the name of the part in
  /// it.
  (Map<Object?, Object?>?, String) _find(String name) {
    final names = name.split('.');
    Map<Object?, Object?>? parent = settings;
    for (final name in names.take(names.length - 1)) {
      final value = parent?[name];
      parent = value is Map<Object?, Object?> ? value : null;
    }
    return (parent, names.last);
  }

  /// Sets a part and makes the objects that hold it.
  void write(String name, Object? value) {
    final names = name.split('.');
    Map<Object?, Object?> parent = settings;
    for (final name in names.take(names.length - 1)) {
      // A copy, since the settings of the caller stay as they are.
      final child = switch (parent[name]) {
        final Map<Object?, Object?> value => {...value},
        _ => <Object?, Object?>{},
      };
      parent[name] = child;
      parent = child;
    }
    parent[names.last] = value;
  }

  void writeIfUnset(String name, Object? value) {
    if (!has(name)) {
      write(name, value);
    }
  }

  /// Gives the value of [name] to [newName], unless that has one.
  void rename(String name, String newName, Object? value) {
    write(name, null);
    writeIfUnset(newName, value);
  }
}

/// Values that are written differently now.
const _kNewValues = <String, Map<Object?, Object?>>{
  'wordWrap': {true: 'on', false: 'off'},
  'lineNumbers': {true: 'on', false: 'off'},
  'cursorBlinking': {'visible': 'solid'},
  'renderWhitespace': {true: 'boundary', false: 'none'},
  'renderLineHighlight': {true: 'line', false: 'none'},
  'acceptSuggestionOnEnter': {true: 'on', false: 'off'},
  'tabCompletion': {false: 'off', true: 'onlySnippets'},
  'hover': {
    true: {'enabled': true},
    false: {'enabled': false},
  },
  'parameterHints': {
    true: {'enabled': true},
    false: {'enabled': false},
  },
  'autoIndent': {false: 'advanced', true: 'full'},
  'matchBrackets': {true: 'always', false: 'never'},
  'renderFinalNewline': {true: 'on', false: 'off'},
  'cursorSmoothCaretAnimation': {true: 'on', false: 'off'},
  'occurrencesHighlight': {true: 'singleFile', false: 'off'},
  'wordBasedSuggestions': {true: 'matchingDocuments', false: 'off'},
  'defaultColorDecorators': {true: 'auto', false: 'never'},
  'minimap.autohide': {true: 'mouseover', false: 'none'},
};

/// Whether JavaScript takes the value for true.
bool _isTruthy(Object? value) => switch (value) {
  null || false || 0 || '' => false,
  double(isNaN: true) => false,
  _ => true,
};

/// The other changes, in the order in which they are made.
final _others = <String, void Function(_Migration settings, Object? value)>{
  'autoClosingBrackets': (settings, value) {
    if (value == false) {
      settings
        ..write('autoClosingBrackets', 'never')
        ..writeIfUnset('autoClosingQuotes', 'never')
        ..writeIfUnset('autoSurround', 'never');
    }
  },
  'renderIndentGuides': (settings, value) => settings.rename(
    'renderIndentGuides',
    'guides.indentation',
    _isTruthy(value),
  ),
  'highlightActiveIndentGuide': (settings, value) => settings.rename(
    'highlightActiveIndentGuide',
    'guides.highlightActiveIndentation',
    _isTruthy(value),
  ),
  'suggest.filteredTypes': (settings, value) {
    if (value is Map<Object?, Object?>) {
      _kFilteredTypes.forEach((type, name) {
        if (value[type] == false) {
          settings.writeIfUnset('suggest.$name', false);
        }
      });
      settings.write('suggest.filteredTypes', null);
    }
  },
  'quickSuggestions': (settings, value) {
    if (value is bool) {
      final newValue = value ? 'on' : 'off';
      settings.write('quickSuggestions', {
        'comments': newValue,
        'strings': newValue,
        'other': newValue,
      });
    }
  },
  'experimental.stickyScroll.enabled': (settings, value) {
    if (value is bool) {
      settings.rename(
        'experimental.stickyScroll.enabled',
        'stickyScroll.enabled',
        value,
      );
    }
  },
  'experimental.stickyScroll.maxLineCount': (settings, value) {
    if (value is num) {
      settings.rename(
        'experimental.stickyScroll.maxLineCount',
        'stickyScroll.maxLineCount',
        value,
      );
    }
  },
  'editor.experimentalEditContextEnabled': (settings, value) {
    if (value is bool) {
      settings.rename(
        'editor.experimentalEditContextEnabled',
        'editor.editContext',
        value,
      );
    }
  },
  'codeActionsOnSave': (settings, value) {
    if (value is Map<Object?, Object?> &&
        value.values.any((it) => it is bool)) {
      settings.write('codeActionsOnSave', {
        for (final MapEntry(:key, :value) in value.entries)
          key: switch (value) {
            true => 'explicit',
            false => 'never',
            _ => value,
          },
      });
    }
  },
  'codeActionWidget.includeNearbyQuickfixes': (settings, value) {
    if (value is bool) {
      settings.rename(
        'codeActionWidget.includeNearbyQuickfixes',
        'codeActionWidget.includeNearbyQuickFixes',
        value,
      );
    }
  },
  'lightbulb.enabled': (settings, value) {
    if (value is bool) {
      settings.write('lightbulb.enabled', value ? null : 'off');
    }
  },
  'inlineSuggest.edits.codeShifting': (settings, value) {
    if (value is bool) {
      settings
        ..write('inlineSuggest.edits.codeShifting', null)
        ..write(
          'inlineSuggest.edits.allowCodeShifting',
          value ? 'always' : 'never',
        );
    }
  },
  'hover.enabled': (settings, value) {
    if (value is bool) {
      settings.write('hover.enabled', value ? 'on' : 'off');
    }
  },
};

const _kFilteredTypes = {
  'method': 'showMethods',
  'function': 'showFunctions',
  'constructor': 'showConstructors',
  'deprecated': 'showDeprecated',
  'field': 'showFields',
  'variable': 'showVariables',
  'class': 'showClasses',
  'struct': 'showStructs',
  'interface': 'showInterfaces',
  'module': 'showModules',
  'property': 'showProperties',
  'event': 'showEvents',
  'operator': 'showOperators',
  'unit': 'showUnits',
  'value': 'showValues',
  'constant': 'showConstants',
  'enum': 'showEnums',
  'enumMember': 'showEnumMembers',
  'keyword': 'showKeywords',
  'text': 'showWords',
  'color': 'showColors',
  'file': 'showFiles',
  'reference': 'showReferences',
  'folder': 'showFolders',
  'typeParameter': 'showTypeParameters',
  'snippet': 'showSnippets',
};
