import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/app_update.dart';
import 'package:gestao_gastos/main.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const methods = MethodChannel('gastos/updates');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
  });

  test('check returns null when no stable release is newer', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      expect(call.method, 'check');
      return null;
    });

    expect(await AppUpdates.check(), isNull);
  });

  test(
    'check parses metadata returned by the native release verifier',
    () async {
      messenger.setMockMethodCallHandler(methods, (call) async {
        expect(call.method, 'check');
        return {
          'version': '2.1.0',
          'tag': 'v2.1.0',
          'releaseNotes': 'Correções e melhorias.',
          'size': 123456,
        };
      });

      final update = await AppUpdates.check();

      expect(update?.version, '2.1.0');
      expect(update?.tag, 'v2.1.0');
      expect(update?.releaseNotes, 'Correções e melhorias.');
      expect(update?.size, 123456);
    },
  );

  test('install sends only the verified release tag to Android', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return null;
    });

    await AppUpdates.install(
      const AppUpdate(
        version: '2.1.0',
        tag: 'v2.1.0',
        releaseNotes: '',
        size: 123456,
      ),
    );

    expect(calls, hasLength(1));
    expect(calls.single.method, 'install');
    expect(calls.single.arguments, {'tag': 'v2.1.0'});
  });

  const updateErrors = {
    'network': 'Não foi possível verificar atualizações.',
    'rate_limit':
        'O GitHub limitou consultas temporariamente. Tente mais tarde.',
  };
  for (final error in updateErrors.entries) {
    testWidgets('shows the native ${error.key} update error', (tester) async {
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(methods, (call) async {
        calls.add(call.method);
        throw PlatformException(code: error.key, message: error.value);
      });
      await tester.pumpWidget(const ExpensesApp());
      await tester.pumpAndSettle();
      expect(find.text(error.value), findsNothing);

      await tester.tap(find.bySemanticsLabel('Perfil').last);
      await tester.pumpAndSettle();
      await _scrollUntilVisible(tester, 'Verificar atualizações');
      await tester.tap(find.text('Verificar atualizações'));
      await tester.pumpAndSettle();

      expect(find.text(error.value), findsOneWidget);
      expect(calls, ['check', 'check']);
    });
  }

  test('platform errors from the verified installer are propagated', () async {
    messenger.setMockMethodCallHandler(methods, (call) async {
      throw PlatformException(
        code: 'signature',
        message: 'Assinatura inválida.',
      );
    });

    expect(
      AppUpdates.check(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'signature',
        ),
      ),
    );
  });
}

Future<void> _scrollUntilVisible(WidgetTester tester, String text) async {
  final target = find.text(text);
  for (var attempt = 0; attempt < 8 && target.evaluate().isEmpty; attempt++) {
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
  }
  expect(target, findsWidgets);
}
