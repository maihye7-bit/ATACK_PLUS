import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How the application picks its interface language.
enum AppLocaleMode {
  system('system'),
  french('fr'),
  arabic('ar');

  const AppLocaleMode(this.storageValue);

  /// Value stored in local preferences.
  final String storageValue;

  static AppLocaleMode fromStorage(String? value) {
    return switch (value) {
      'fr' => AppLocaleMode.french,
      'ar' => AppLocaleMode.arabic,
      _ => AppLocaleMode.system,
    };
  }
}

/// Locale used when the device language is not supported.
const Locale appFallbackLocale = Locale('fr');

/// Resolves the device language list into one of the supported locales.
///
/// The device languages are checked in order. The first supported language
/// wins: Arabic for `ar`, French for `fr`. When none is supported, French is
/// used.
Locale resolveAppLocale(List<Locale>? deviceLocales) {
  if (deviceLocales != null) {
    for (final locale in deviceLocales) {
      if (locale.languageCode == 'ar') return const Locale('ar');
      if (locale.languageCode == 'fr') return const Locale('fr');
    }
  }
  return appFallbackLocale;
}

/// Persists the language preference across application restarts.
abstract interface class LocalePreferenceStore {
  Future<AppLocaleMode> load();

  Future<void> save(AppLocaleMode mode);
}

/// Stores the language preference in the platform preferences store.
class SharedPreferencesLocalePreferenceStore implements LocalePreferenceStore {
  static const String storageKey = 'app_locale_mode';

  @override
  Future<AppLocaleMode> load() async {
    final preferences = await SharedPreferences.getInstance();
    return AppLocaleMode.fromStorage(preferences.getString(storageKey));
  }

  @override
  Future<void> save(AppLocaleMode mode) async {
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(storageKey, mode.storageValue);
    if (!saved) {
      throw StateError('Could not persist the locale preference.');
    }
  }
}

/// Holds the current language mode and notifies listeners when it changes.
class AppLocaleSettings extends ChangeNotifier {
  AppLocaleSettings({
    required this.store,
    AppLocaleMode initialMode = AppLocaleMode.system,
  }) : _mode = initialMode,
       _persistedMode = initialMode;

  final LocalePreferenceStore store;
  AppLocaleMode _mode;
  AppLocaleMode _persistedMode;
  bool _disposed = false;

  /// Incremented on every accepted user choice. A pending [load] that started
  /// before a choice must not overwrite it.
  int _selectionRevision = 0;

  /// Identifies the latest user choice, so an older failed save never reverts
  /// a newer selection.
  int _latestRequestId = 0;

  /// Serializes saves so concurrent choices are persisted in order.
  Future<void> _saveQueue = Future<void>.value();

  AppLocaleMode get mode => _mode;

  /// Explicit locale for manual choices, or null to follow the device.
  Locale? get locale => switch (_mode) {
    AppLocaleMode.system => null,
    AppLocaleMode.french => const Locale('fr'),
    AppLocaleMode.arabic => const Locale('ar'),
  };

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// Restores the saved preference.
  ///
  /// A read failure keeps the system mode. A value loaded after the user
  /// already changed the mode is ignored.
  Future<void> load() async {
    if (_disposed) return;
    final revisionAtStart = _selectionRevision;
    final AppLocaleMode saved;
    try {
      saved = await store.load();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    if (revisionAtStart != _selectionRevision) return;
    _persistedMode = saved;
    if (saved == _mode) return;
    _mode = saved;
    _notify();
  }

  /// Applies [mode] immediately and saves it.
  ///
  /// Saves are serialized. When saving fails, the previous saved mode is
  /// restored only if this choice is still the latest one. Returns whether the
  /// save succeeded.
  Future<bool> setMode(AppLocaleMode mode) async {
    if (_disposed) return false;
    if (mode == _mode) return true;
    _selectionRevision++;
    final requestId = ++_latestRequestId;
    _mode = mode;
    _notify();
    final completer = Completer<bool>();
    _saveQueue = _saveQueue.then((_) async {
      if (_disposed) {
        completer.complete(false);
        return;
      }
      try {
        await store.save(mode);
        if (!_disposed) _persistedMode = mode;
        completer.complete(true);
      } catch (_) {
        if (!_disposed && requestId == _latestRequestId) {
          _mode = _persistedMode;
          _notify();
        }
        completer.complete(false);
      }
    });
    return completer.future;
  }
}

/// Makes [AppLocaleSettings] available to the widget tree above `MaterialApp`.
class AppLocaleScope extends InheritedNotifier<AppLocaleSettings> {
  const AppLocaleScope({
    required AppLocaleSettings controller,
    required super.child,
    super.key,
  }) : super(notifier: controller);

  static AppLocaleSettings of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppLocaleScope>();
    assert(scope != null, 'No AppLocaleScope found above this widget.');
    return scope!.notifier!;
  }
}
