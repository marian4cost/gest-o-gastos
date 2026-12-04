import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_gastos/app_update.dart';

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
