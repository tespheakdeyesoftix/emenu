import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/customers/customer_service.dart';
import 'package:emenu_pos/features/customers/widgets/add_customer_dialog_widget.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';

class _CustomerRegister extends RegisterController {
  _CustomerRegister(super.database) {
    snapshot.value = {
      'context': {
        'capabilities': {'customer_directory': true},
      },
    };
  }

  final created = <Json>[];

  @override
  Future<Json> requestCloudCustomers(Json input) async {
    if (input['operation'] == 'groups') return {'customer_groups': <Json>[]};
    expect(input['operation'], 'create');
    final fields = jsonObject(input['fields']);
    created.add(fields);
    return {'id': 'customer', ...fields};
  }
}

void main() {
  testWidgets(
    'mobile photo choices and collapsed customer fields work through save',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(420, 820);
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final register = _CustomerRegister(database);
      final service = CustomerService(register, directCloud: true);
      const picker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      final pickedSources = <int>[];
      messenger.setMockMethodCallHandler(picker, (call) async {
        expect(call.method, 'pickImage');
        pickedSources.add((call.arguments as Map)['source'] as int);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(picker, null));

      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AddCustomerDialogWidget(
                      service: service,
                      initial: const {'name': 'Sam', 'dob': '1988-02-03'},
                    ),
                  ),
                ),
                child: const Text('Open form'),
              ),
            ),
          ),
        ),
      );

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Open form'));
      final upload = find.widgetWithText(OutlinedButton, 'Upload photo');
      Future<void> openPicker() async {
        await tester.ensureVisible(upload);
        await tester.tap(upload);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }

      await openPicker();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(pickedSources, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(pickedSources, isEmpty);
      await openPicker();
      await tap(find.text('Take photo'));
      await openPicker();
      await tap(find.text('Choose from gallery'));
      expect(pickedSources, [
        ImageSource.camera.index,
        ImageSource.gallery.index,
      ]);

      expect(find.text('03/02/1988'), findsOneWidget);
      await tap(find.byIcon(Icons.calendar_today_outlined));
      expect(
        find.descendant(
          of: find.byType(DatePickerDialog),
          matching: find.text('03/02/1988'),
        ),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      final contact = find.text('Contact details');
      final account = find.text('Customer account');
      final phone = find.widgetWithText(TextFormField, 'Phone number');
      final membership = find.widgetWithText(CheckboxListTile, 'Membership');
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(phone, findsNothing);
      expect(membership, findsNothing);
      await tap(contact);
      await tester.enterText(phone, '012345678');
      await tap(contact);
      expect(phone, findsNothing);
      await tap(account);
      await tap(membership);
      await tap(account);
      expect(membership, findsNothing);
      await tap(save);
      expect(register.created, isEmpty);

      final code = find.widgetWithText(TextFormField, 'Customer code *');
      expect(code, findsOneWidget);
      expect(find.text('Membership requires a customer code'), findsOneWidget);
      await tester.enterText(code, 'C001');
      await tap(account);
      await tap(save);
      expect(
        register.created.single,
        containsPair('phone_number', '012345678'),
      );
      expect(register.created.single, containsPair('customer_code', 'C001'));
      expect(register.created.single, containsPair('is_membership', true));
      expect(register.created.single, containsPair('dob', '1988-02-03'));
    },
    variant: TargetPlatformVariant({TargetPlatform.android}),
  );
}
