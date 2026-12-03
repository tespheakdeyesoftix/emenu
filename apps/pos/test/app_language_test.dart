import 'package:drift/native.dart';
import 'package:emenu_pos/core/app_language.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/ui/shared_widgets.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

// Exercise the real app/login without starting register network services.
class _LoginRegister extends RegisterController {
  _LoginRegister(super.database);
  @override
  // The login-only fixture deliberately skips register background services.
  // ignore: must_call_super
  void onInit() {}
  @override
  void onReady() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    Get.reset();
    Get.locale = null;
    AppLanguage.current.value = null;
  });
  tearDown(() {
    Get.reset();
    Get.locale = null;
    AppLanguage.current.value = null;
  });

  test('new devices and unsupported preferences default to Khmer', () async {
    expect(await const AppLanguage().restore(), const Locale('km'));
    FlutterSecureStorage.setMockInitialValues({AppLanguage.storageKey: 'fr'});
    expect(await const AppLanguage().restore(), const Locale('km'));
  });

  test('both languages survive fresh preference instances', () async {
    for (final code in ['en', 'km']) {
      await AppLanguage().save(Locale(code));
      expect(AppLanguage.current.value, Locale(code));
      expect(await AppLanguage().restore(), Locale(code));
    }
  });

  test('unsupported language does not overwrite saved choice', () async {
    await const AppLanguage().save(const Locale('en'));
    expect(
      () => const AppLanguage().save(const Locale('fr')),
      throwsArgumentError,
    );
    expect(await const AppLanguage().restore(), const Locale('en'));
    expect(AppLanguage.current.value, const Locale('en'));
  });

  for (final style in ['text', 'icon', 'withIcon']) {
    testWidgets('$style language button saves both language choices', (
      tester,
    ) async {
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('km'),
          translations: PosTranslations(),
          home: Scaffold(
            body: LanguageButton(
              iconOnly: style == 'icon',
              withIcon: style == 'withIcon',
            ),
          ),
        ),
      );
      for (final code in ['en', 'km']) {
        await tester.runAsync(() async {
          await tester.tap(find.byType(LanguageButton));
          // Let Get's reassemble finish outside a test-generated frame.
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pumpAndSettle();
        expect(Get.locale, Locale(code));
        expect(await const AppLanguage().restore(), Locale(code));
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    });
  }

  testWidgets('login language survives app rebuild and restart', (
    tester,
  ) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    void mountRegister() {
      Get.put<RegisterController>(
        _LoginRegister(db)..stage.value = RegisterStage.activation,
      );
    }

    mountRegister();
    final initialLocale = await const AppLanguage().restore();
    await tester.pumpWidget(PosApp(initialLocale: initialLocale));
    await tester.pumpAndSettle();
    expect(Get.locale, const Locale('km'));
    await tester.runAsync(() async {
      await tester.tap(find.byType(LanguageButton));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(Get.locale, const Locale('en'));

    // A parent rebuild must not restore the original startup language.
    await tester.pumpWidget(PosApp(initialLocale: initialLocale));
    await tester.pumpAndSettle();
    expect(Get.locale, const Locale('en'));

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    Get.reset();
    Get.locale = null;
    mountRegister();
    await tester.pumpWidget(
      PosApp(initialLocale: await const AppLanguage().restore()),
    );
    await tester.pumpAndSettle();
    expect(Get.locale, const Locale('en'));
    expect(find.byType(LanguageButton), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
