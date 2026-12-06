import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferências visuais do app. A chave é independente do livro-caixa para que
/// uma atualização de perfil nunca regrave ou apague os lançamentos locais.
class AppPreferences extends ChangeNotifier {
  AppPreferences({SharedPreferencesAsync? storage})
    : _overrideStorage = storage;

  static final AppPreferences instance = AppPreferences();
  static const storageKey = 'gastos.preferences.v1';

  final SharedPreferencesAsync? _overrideStorage;
  SharedPreferencesAsync get _storage =>
      _overrideStorage ?? SharedPreferencesAsync();

  String _name = 'Mariana';
  int _avatar = 0;
  String? _customAvatarPath;
  ThemeMode _themeMode = ThemeMode.dark;
  bool _hideAmounts = false;
  bool _sounds = false;
  bool _haptics = true;
  Future<void> _pendingWrite = Future<void>.value();

  String get name => _name;
  int get avatar => _avatar;
  String? get customAvatarPath => _customAvatarPath;
  ThemeMode get themeMode => _themeMode;
  bool get hideAmounts => _hideAmounts;
  bool get sounds => _sounds;
  bool get haptics => _haptics;

  Future<void> load() async {
    final raw = await _storage.getString(storageKey);
    if (raw == null) {
      _resetToDefaults();
      notifyListeners();
      return;
    }

    try {
      final saved = jsonDecode(raw);
      if (saved is! Map<String, dynamic>) {
        _resetToDefaults();
        notifyListeners();
        return;
      }
      _name = _validName(saved['name']);
      _avatar = _validAvatar(saved['avatar']);
      _customAvatarPath = _validPath(saved['customAvatarPath']);
      _themeMode = _themeFrom(saved['themeMode']);
      _hideAmounts = saved['hideAmounts'] == true;
      _sounds = saved['sounds'] == true;
      _haptics = saved['haptics'] != false;
      notifyListeners();
    } on FormatException {
      // Preferências inválidas voltam aos padrões sem tocar no livro-caixa.
      _resetToDefaults();
      notifyListeners();
    }
  }

  void _resetToDefaults() {
    _name = 'Mariana';
    _avatar = 0;
    _customAvatarPath = null;
    _themeMode = ThemeMode.dark;
    _hideAmounts = false;
    _sounds = false;
    _haptics = true;
  }

  Future<void> update({
    String? name,
    int? avatar,
    String? customAvatarPath,
    bool clearCustomAvatar = false,
    ThemeMode? themeMode,
    bool? hideAmounts,
    bool? sounds,
    bool? haptics,
  }) {
    final write = _pendingWrite.then((_) async {
      final nextName = name == null ? _name : _validName(name);
      final nextAvatar = avatar == null ? _avatar : _validAvatar(avatar);
      final nextCustomAvatarPath = clearCustomAvatar
          ? null
          : customAvatarPath == null
          ? _customAvatarPath
          : _validPath(customAvatarPath);
      final nextThemeMode = themeMode ?? _themeMode;
      final nextHideAmounts = hideAmounts ?? _hideAmounts;
      final nextSounds = sounds ?? _sounds;
      final nextHaptics = haptics ?? _haptics;
      final payload = jsonEncode({
        'name': nextName,
        'avatar': nextAvatar,
        'customAvatarPath': nextCustomAvatarPath,
        'themeMode': nextThemeMode.name,
        'hideAmounts': nextHideAmounts,
        'sounds': nextSounds,
        'haptics': nextHaptics,
      });
      await _storage.setString(storageKey, payload);
      _name = nextName;
      _avatar = nextAvatar;
      _customAvatarPath = nextCustomAvatarPath;
      _themeMode = nextThemeMode;
      _hideAmounts = nextHideAmounts;
      _sounds = nextSounds;
      _haptics = nextHaptics;
      notifyListeners();
    });
    _pendingWrite = write.catchError((Object _) {});
    return write;
  }

  static String _validName(Object? value) {
    if (value is! String) return 'Mariana';
    final cleaned = value.trim();
    return cleaned.isEmpty
        ? 'Mariana'
        : String.fromCharCodes(cleaned.runes.take(40));
  }

  static int _validAvatar(Object? value) =>
      value is int && value >= 0 && value <= 3 ? value : 0;

  static String? _validPath(Object? value) =>
      value is String && value.trim().isNotEmpty ? value.trim() : null;

  static ThemeMode _themeFrom(Object? value) => switch (value) {
    'light' => ThemeMode.light,
    'system' => ThemeMode.system,
    _ => ThemeMode.dark,
  };
}
