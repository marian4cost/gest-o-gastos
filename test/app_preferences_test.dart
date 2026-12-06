import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/app_preferences.dart';
import 'package:gestao_gastos/design_system.dart';
import 'package:gestao_gastos/profile_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

const _ledgerKey = 'gastos.ledger.v2';

void main() {
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
  });

  test('defaults are local and independent from the ledger key', () async {
    final storage = SharedPreferencesAsync();
    const ledger = '{"entries":[{"id":"saved-entry"}]}';
    await storage.setString(_ledgerKey, ledger);
    final preferences = AppPreferences(storage: storage);

    await preferences.load();

    expect(preferences.name, 'Mariana');
    expect(preferences.avatar, 0);
    expect(preferences.customAvatarPath, isNull);
    expect(preferences.themeMode, ThemeMode.dark);
    expect(preferences.hideAmounts, isFalse);
    expect(preferences.sounds, isFalse);
    expect(preferences.haptics, isTrue);
    expect(await storage.getString(_ledgerKey), ledger);
    expect(await storage.getString(AppPreferences.storageKey), isNull);
  });

  test(
    'updates persist and can be loaded by a new preferences instance',
    () async {
      final storage = SharedPreferencesAsync();
      final preferences = AppPreferences(storage: storage);
      await preferences.load();

      await preferences.update(
        name: '  Mariana Costa  ',
        avatar: 3,
        customAvatarPath: '/data/user/0/app/files/avatar.jpg',
        themeMode: ThemeMode.system,
        hideAmounts: true,
        sounds: true,
        haptics: false,
      );

      final saved = AppPreferences(storage: storage);
      await saved.load();
      expect(saved.name, 'Mariana Costa');
      expect(saved.avatar, 3);
      expect(saved.customAvatarPath, '/data/user/0/app/files/avatar.jpg');
      expect(saved.themeMode, ThemeMode.system);
      expect(saved.hideAmounts, isTrue);
      expect(saved.sounds, isTrue);
      expect(saved.haptics, isFalse);
    },
  );

  test('choosing an included avatar clears the custom photo', () async {
    final storage = SharedPreferencesAsync();
    final preferences = AppPreferences(storage: storage);
    await preferences.update(customAvatarPath: '/local/photo.jpg');

    await preferences.update(avatar: 1, clearCustomAvatar: true);

    expect(preferences.avatar, 1);
    expect(preferences.customAvatarPath, isNull);
    final payload =
        jsonDecode((await storage.getString(AppPreferences.storageKey))!)
            as Map<String, dynamic>;
    expect(payload['customAvatarPath'], isNull);
  });

  test(
    'rapid independent changes are serialized without losing a field',
    () async {
      final storage = SharedPreferencesAsync();
      final preferences = AppPreferences(storage: storage);

      await Future.wait([
        preferences.update(name: 'Mariana Costa'),
        preferences.update(sounds: true),
        preferences.update(themeMode: ThemeMode.light),
      ]);

      expect(preferences.name, 'Mariana Costa');
      expect(preferences.sounds, isTrue);
      expect(preferences.themeMode, ThemeMode.light);
      final saved = AppPreferences(storage: storage);
      await saved.load();
      expect(saved.name, 'Mariana Costa');
      expect(saved.sounds, isTrue);
      expect(saved.themeMode, ThemeMode.light);
    },
  );

  test('invalid saved values safely fall back to defaults', () async {
    final storage = SharedPreferencesAsync();
    await storage.setString(
      AppPreferences.storageKey,
      jsonEncode({
        'name': ' ',
        'avatar': 9,
        'themeMode': 'neon',
        'hideAmounts': 'yes',
        'sounds': 1,
        'haptics': false,
      }),
    );
    final preferences = AppPreferences(storage: storage);

    await preferences.load();

    expect(preferences.name, 'Mariana');
    expect(preferences.avatar, 0);
    expect(preferences.themeMode, ThemeMode.dark);
    expect(preferences.hideAmounts, isFalse);
    expect(preferences.sounds, isFalse);
    expect(preferences.haptics, isFalse);
  });

  testWidgets(
    'profile renders persisted preference controls and local actions',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final storage = SharedPreferencesAsync();
      final preferences = AppPreferences(storage: storage);
      await preferences.load();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('gastos/profile'),
            (call) async => call.method == 'appVersion' ? '3.0.0' : null,
          );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              const MethodChannel('gastos/profile'),
              null,
            );
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: neoTheme(Brightness.dark),
          home: Scaffold(
            body: ProfilePage(
              preferences: preferences,
              onStatements: () {},
              onExport: () {},
              onRestore: () {},
              onCheckUpdate: () {},
              onEnableNotices: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Trocar avatar'), findsOneWidget);
      expect(find.text('Aparência'), findsOneWidget);
      expect(find.text('Escuro'), findsOneWidget);
      expect(find.text('Claro'), findsOneWidget);
      expect(find.text('Sistema'), findsOneWidget);
      expect(find.text('Sons'), findsOneWidget);
      expect(find.text('Vibração'), findsOneWidget);
      await tester.tap(find.byTooltip('Editar perfil'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Mariana QA');
      await tester.tap(find.text('Salvar').last);
      await tester.pumpAndSettle();
      expect(preferences.name, 'Mariana QA');
      await tester.scrollUntilVisible(find.text('Extratos'), 280);
      expect(find.text('Extratos'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Verificar atualizações'), 280);
      expect(find.text('Verificar atualizações'), findsOneWidget);
    },
  );
}
