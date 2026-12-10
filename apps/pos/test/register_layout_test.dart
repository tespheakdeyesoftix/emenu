import 'dart:io';

import 'package:emenu_pos/shared/app_theme.dart';
import 'package:drift/native.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_authority.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale_controller.dart';
import 'package:emenu_pos/auths/login_binding.dart';
import 'package:emenu_pos/auths/login_screen.dart';
import 'package:emenu_pos/auths/login_service.dart';
import 'package:emenu_pos/features/customers/customer_screen.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_actions.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_item_row.dart';
import 'package:emenu_pos/features/sales/sale/widgets/cart_footer.dart';
import 'package:emenu_pos/features/sales/sale/widgets/bill_table_chip.dart';
import 'package:emenu_pos/features/sales/sale/widgets/product_card.dart';
import 'package:emenu_pos/features/sales/sale/widgets/product_options_dialog.dart';
import 'package:emenu_pos/ui/register_app.dart';
import 'package:emenu_pos/features/sales/sale/widgets/sale_cart.dart';
import 'package:emenu_pos/features/sales/sale/widgets/select_table_number_widget.dart';
import 'package:emenu_pos/features/sales/sale/sell_view.dart';
import 'package:emenu_pos/features/sales/table/table_plan_view.dart';
import 'package:emenu_pos/features/sales/table/widgets/table_card.dart';
import 'package:emenu_pos/ui/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';

class _StaffRegister extends RegisterController {
  _StaffRegister(super.database);

  (String, String?, String?)? saved;

  @override
  Json get operatingContext => {'business_date': '2026-12-02'};

  @override
  Future<String?> loadOwnUsername() async => 'bakery-${operator.value!.id}';

  @override
  Future<Json?> saveOwnProfile(String id, {String? username, String? displayName}) async {
    saved = (id, username, displayName);
    if (displayName != null) operator.value = operator.value!.copyWith(displayName: displayName);
    return {'user_id': id, 'username': username ?? 'bakery-$id'};
  }
}

class _SubmitRegister extends RegisterController {
  _SubmitRegister(super.database);

  final submissions = <(RegisterAction, Json)>[];
  bool rejectSubmission = false;

  @override
  Json get operatingContext => {
    'business_date': '2026-11-18',
    'working_day_id': null,
    'shift_id': null,
  };

  @override
  Future<Json> sendCommand(RegisterAction action, Json body) async {
    submissions.add((action, body));
    if (rejectSubmission) throw const FormatException('TABLE_OCCUPIED');
    return {};
  }
}

class _PinLoginService extends LoginService {
  _PinLoginService(super.register);

  final attempts = <(String, String)>[];

  @override
  Future<void> unlock(String operatorId, String pin) async {
    attempts.add((operatorId, pin));
    register.message.value = 'INVALID_PIN';
  }
}

class _CustomerRegister extends RegisterController {
  _CustomerRegister(super.database);
  final photos = <String, Json>{};

  @override
  Json get operatingContext => {'business_date': '2026-12-03'};

  @override
  Future<Json> requestCustomers(Json input) async {
    if (input['operation'] == 'groups') return {'customer_groups': []};
    final id = input['customer_id'] as String? ?? 'added-customer';
    if (input['operation'] == 'photo') return photos[id]!;
    final rows = customers.where((row) => row['id'] != id).toList();
    if (input['operation'] == 'delete') {
      photos.remove(id);
      snapshot.value = {...snapshot.value!, 'customers': rows};
      return {'success': true};
    }
    final fields = jsonObject(input['fields']);
    final upload = fields.remove('photo_upload');
    if (upload != null) photos[id] = jsonObject(upload);
    if (fields.containsKey('photo')) photos.remove(id);
    final saved = {
      ...?customers.where((row) => row['id'] == id).firstOrNull,
      ...fields,
      'has_uploaded_photo': photos.containsKey(id) ? 1 : 0,
      'id': id,
    };
    snapshot.value = {
      ...snapshot.value!,
      'customers': [...rows, saved],
    };
    return saved;
  }
}

void main() {
  testWidgets('shift connection and refresh stay in the app bar across sizes', (tester) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    addTearDown(Get.reset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1440, 900);
    final register = RegisterController(db);
    final data = _tableSnapshot('disabled');
    data['context']['profile']['config']['cashier_shift_enabled'] = true;
    register.snapshot.value = data;
    register.tab.value = RegisterController.shiftTab;
    register.online.value = true;
    await tester.pumpWidget(GetMaterialApp(
      translations: PosTranslations(),
      locale: const Locale('en'),
      home: RegisterShell(register),
    ));
    for (final width in [1440.0, 390.0]) {
      tester.view.physicalSize = Size(width, 900);
      for (final connected in [true, false]) {
        register.online.value = connected;
        await tester.pumpAndSettle();
        final toolbar = find.byKey(const ValueKey('register-toolbar'));
        final wifi = find.byIcon(connected ? Icons.wifi : Icons.wifi_off);
        final refresh = find.byTooltip('refresh'.tr);
        expect(find.descendant(of: toolbar, matching: wifi), findsOneWidget);
        expect(find.descendant(of: toolbar, matching: refresh).hitTestable(), findsOneWidget);
        expect(refresh, findsOneWidget);
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('add and scan customer from the full-screen cart', (tester) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final register = _CustomerRegister(database);
    final data = _tableSnapshot('optional');
    data['context']['capabilities'] = {'customer_directory': true};
    data['customers'] = [
      {'id': 'walk', 'name': 'Walk-in', 'is_walk_in': 1},
      {'id': 'member', 'name': 'Member', 'customer_code': 'MEM-123'},
    ];
    register.snapshot.value = data;
    register.online.value = true;
    register.add(const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 300}));
    await tester.pumpWidget(GetMaterialApp(
      theme: AppTheme.light.copyWith(platform: TargetPlatform.windows),
      locale: const Locale('en'), translations: PosTranslations(),
      home: RegisterShell(register),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CartFooter));
    await tester.pumpAndSettle();
    final addCustomer = find.byTooltip('Add customer');
    final scanCustomer = find.byTooltip('Scan customer code');
    expect(tester.getSize(addCustomer).width, greaterThanOrEqualTo(48));
    expect(tester.getSize(scanCustomer).width, greaterThanOrEqualTo(48));
    register.online.value = false;
    await tester.pump();
    await tester.tap(addCustomer);
    await tester.pumpAndSettle();
    expect(find.text('Reconnect to add a customer.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    register.online.value = true;
    await tester.pump();
    await tester.tap(addCustomer);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Customer name *'), 'New diner');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(register.customerId.value, 'added-customer');
    await tester.tap(scanCustomer);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'MEM-123');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(register.customerId.value, 'member');
    expect(find.byKey(const ValueKey('sale-cart-modal')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Customer management opens the searchable directory with customer CRUD',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 820);
      final register = _CustomerRegister(database);
      register.stage.value = RegisterStage.ready;
      register.operator.value = const RegisterOperator(
        id: 'manager',
        email: 'manager@example.test',
        displayName: 'Manager',
        role: 'manager',
        failedPins: 0,
        accessRevoked: false,
      );
      final base = _tableSnapshot('disabled');
      register.snapshot.value = {
        ...base,
        'context': {
          ...jsonObject(base['context']),
          'capabilities': {
            'customer_directory': true,
            'customer_photo_upload': true,
            'customer_credit': true,
          },
        },
        'customers': [
          {'id': 'walk', 'name': 'Walk-in', 'is_walk_in': 1},
          {
            'id': 'regular',
            'name': 'Regular customer',
            'phone_number': '012345678',
            'customer_group_name': 'Regulars',
            'is_membership': 1,
          },
        ],
      };
      register.online.value = true;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Customers'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerScreen), findsOneWidget);
      await tester.tap(find.byTooltip('Manage'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Customer management'));
      await tester.pumpAndSettle();
      expect(register.tab.value, RegisterController.customersTab);
      expect(find.byType(CustomerScreen), findsOneWidget);
      expect(find.text('2 customers'), findsOneWidget);
      expect(find.text('Regulars'), findsOneWidget);
      expect(find.text('Member'), findsOneWidget);
      final search = find.byType(TextField);
      await tester.enterText(search, '01234');
      await tester.pumpAndSettle();
      expect(find.text('Regular customer'), findsOneWidget);
      expect(find.text('1 customer'), findsOneWidget);
      expect(find.byKey(const ValueKey('walk')), findsNothing);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.text('2 customers'), findsOneWidget);
      expect(find.byKey(const ValueKey('walk')), findsOneWidget);

      await tester.tap(find.byTooltip('Add customer'));
      await tester.pumpAndSettle();
      expect(find.text('Personal details'), findsOneWidget);
      expect(find.text('Contact details'), findsOneWidget);
      expect(find.text('Customer account'), findsOneWidget);
      final name = find.widgetWithText(TextFormField, 'Customer name *');
      await tester.enterText(name, 'New diner');
      const imagePicker = MethodChannel('plugins.flutter.io/image_picker');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(imagePicker, (call) async {
        expect(call.method, 'pickImage');
        return File('android/app/src/main/res/mipmap-mdpi/ic_launcher.png')
            .absolute
            .path;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(imagePicker, null));
      final upload = tester.widget<OutlinedButton>(
        find.ancestor(
          of: find.text('Upload photo'),
          matching: find.byWidgetPredicate(
            (widget) => widget is OutlinedButton,
          ),
        ),
      );
      await tester.runAsync(upload.onPressed! as Future<void> Function());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove photo'), findsOneWidget);
      final membership = find.widgetWithText(CheckboxListTile, 'Membership');
      await tester.ensureVisible(membership);
      await tester.pumpAndSettle();
      await tester.tap(membership);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(
        find.text('Membership requires a customer code').hitTestable(),
        findsOneWidget,
      );
      final code = find.widgetWithText(TextFormField, 'Customer code *');
      await tester.ensureVisible(code);
      await tester.pumpAndSettle();
      await tester.enterText(code, 'MEM-123');
      final credit = find.widgetWithText(CheckboxListTile, 'Allow credit');
      await tester.ensureVisible(credit);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(credit).value, isFalse);
      await tester.tap(credit);
      await tester.pumpAndSettle();
      final gender = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Gender',
      );
      await tester.ensureVisible(gender);
      await tester.pumpAndSettle();
      await tester.tap(gender);
      await tester.pumpAndSettle();
      expect(find.text('Male').last.hitTestable(), findsOneWidget);
      await tester.tap(find.text('Female').last);
      await tester.pumpAndSettle();
      final birthDate = find.widgetWithText(InkWell, 'Date of birth');
      await tester.ensureVisible(birthDate);
      await tester.pumpAndSettle();
      await tester.tap(birthDate);
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final added = register.sales.customerDirectory.byId('added-customer')!;
      expect(added['customer_code'], 'MEM-123');
      expect(added['is_membership'], true);
      expect(added['allow_credit'], true);
      expect(added['gender'], 'Female');
      expect(added['dob'], DateTime.now().toIso8601String().substring(0, 10));
      expect(added['has_uploaded_photo'], 1);
      expect(register.photos['added-customer']!['content_type'], 'image/png');
      expect(
        register.sales.customerDirectory.byId('added-customer')?['name'],
        'New diner',
      );
      await tester.tap(find.text('New diner'));
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(credit).value, isTrue);
      final removePhoto = find.byTooltip('Remove photo');
      await tester.ensureVisible(removePhoto);
      await tester.pumpAndSettle();
      await tester.tap(removePhoto);
      await tester.pumpAndSettle();
      expect(removePhoto, findsNothing);
      await tester.ensureVisible(credit);
      await tester.pumpAndSettle();
      await tester.tap(credit);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(credit).value, isFalse);
      await tester.ensureVisible(name);
      await tester.pumpAndSettle();
      await tester.enterText(name, 'Updated diner');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('Edit customer'), findsNothing);
      expect(register.photos.containsKey('added-customer'), isFalse);
      expect(
        register.sales.customerDirectory.byId(
          'added-customer',
        )?['allow_credit'],
        false,
      );

      await tester.tap(find.text('Updated diner'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete customer'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Updated diner'), findsNothing);
      expect(register.sales.customerDirectory.byId('added-customer'), isNull);

      tester.view.physicalSize = const Size(430, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back to Sell'));
      await tester.pumpAndSettle();
      expect(find.byType(SellView), findsOneWidget);
    },
  );

  testWidgets('PIN sign-in supports touch entry and keyboard submission', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 680);

    final controller = RegisterController(database);
    final login = _PinLoginService(controller);
    FlutterSecureStorage.setMockInitialValues({});
    Get.put<LoginService>(login);
    controller.stage.value = RegisterStage.locked;
    controller.installation.value = const RegisterInstallation(
      id: 1,
      apiOrigin: 'http://127.0.0.1:8787',
      businessSlug: 'fixture',
      businessId: 'business',
      branchId: 'branch',
      profileId: 'profile',
    );
    controller.staff.add(
      const RegisterOperator(
        id: 'cashier',
        email: 'cashier@example.test',
        displayName: 'Cashier',
        role: 'editor',
        failedPins: 0,
        accessRevoked: false,
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        initialBinding: LoginBinding(controller),
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        builder: (_, child) => RegisterFeedbackLayer(controller: controller, child: child!),
        home: const LoginScreen(),
      ),
    );
    await tester.pumpAndSettle();

    final field = find.widgetWithText(TextField, '6-digit PIN');
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    final pin = tester.widget<TextField>(field).controller!;
    expect(find.byIcon(Icons.circle_outlined), findsNWidgets(6));
    expect(tester.widget<TextField>(field).obscureText, isTrue);
    expect(signIn, findsNothing);
    Future<void> tap(Finder button) async {
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(OutlinedButton, '9'));
    await tap(find.byTooltip('Clear PIN entry'));
    expect(pin.text, isEmpty);

    for (final digit in '01239'.split('')) {
      await tap(find.widgetWithText(OutlinedButton, digit));
    }
    expect(login.attempts, isEmpty);
    await tap(find.byTooltip('Delete PIN digit'));
    expect(pin.text, '0123');
    await tap(find.widgetWithText(OutlinedButton, '4'));
    expect(pin.text, '01234');
    expect(find.byIcon(Icons.circle), findsNWidgets(5));
    expect(find.byIcon(Icons.circle_outlined), findsOneWidget);
    expect(login.attempts, isEmpty);
    await tap(find.widgetWithText(OutlinedButton, '5'));
    expect(login.attempts, [('cashier', '012345')]);
    expect(pin.text, isEmpty);
    expect(find.byIcon(Icons.circle_outlined), findsNWidgets(6));
    expect(find.text('Incorrect PIN'), findsOneWidget);
    final toast = find.byKey(const ValueKey('register-toast'));
    expect(find.descendant(of: toast, matching: find.text('Incorrect PIN')), findsOneWidget);
    await tap(find.descendant(of: toast, matching: find.byType(IconButton)));
    expect(controller.message.value, isNull);

    await tester.ensureVisible(field);
    await tester.enterText(field, '12x3456');
    await tester.pumpAndSettle();
    expect(pin.text, isEmpty);
    expect(login.attempts.last, ('cashier', '123456'));
    expect(login.attempts, hasLength(2));

    await tap(find.widgetWithText(TextButton, 'Sign in with password'));
    final password = find.widgetWithText(TextField, 'Password');
    expect(tester.widget<TextField>(password).controller!.text, isEmpty);
    expect(find.widgetWithText(OutlinedButton, '1'), findsNothing);
    expect(find.text('Log in using PIN'), findsOneWidget);
    await tap(find.text('Log in using PIN'));
    expect(find.widgetWithText(TextField, '6-digit PIN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (apiOrigin, useDefaults) in [
    ('http://127.0.0.1:8787', true),
    ('https://pos.example.test', false),
  ]) {
    testWidgets('bakery debug sign-in prefills only on loopback ($apiOrigin)', (
      tester,
    ) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      final controller = RegisterController(database);
      controller.stage.value = RegisterStage.locked;
      controller.installation.value = RegisterInstallation(
        id: 1,
        apiOrigin: apiOrigin,
        businessSlug: 'pheakdey-backery',
        businessId: 'business',
        branchId: 'branch',
        profileId: 'profile',
      );

      await tester.pumpWidget(
        GetMaterialApp(
          initialBinding: LoginBinding(controller),
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const LoginScreen(),
        ),
      );
      await tester.pumpAndSettle();

      final account = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Username, email or phone'),
      );
      final password = tester.widget<TextField>(
        find.widgetWithText(TextField, 'Password'),
      );
      expect(
        account.controller!.text,
        useDefaults ? 'cashier@pheakdey-backery.example.test' : '',
      );
      expect(password.controller!.text, useDefaults ? '12345678' : '');
      expect(password.obscureText, isTrue);
    });
  }

  for (final width in [1150.0, 420.0]) {
    testWidgets('operators edit only their own profile names at width $width', (
      tester,
    ) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      final controller = _StaffRegister(database);
      controller.operator.value = const RegisterOperator(
        id: 'manager',
        email: 'manager@example.test',
        displayName: 'Manager',
        role: 'manager',
        failedPins: 0,
        accessRevoked: false,
      );
      controller.snapshot.value = {
        'context': {
          'profile': {
            'name': 'Main',
            'config': {'table_mode': 'disabled'},
          },
          'business': {'currency': 'USD'},
          'capabilities': {'staff_usernames': true},
        },
        'catalog': {'products': []},
        'tables': [],
        'customers': [],
      };
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Staff usernames'), findsNothing);
      if (width >= 800) {
        await tester.tap(find.byTooltip('Profile'));
      } else {
        await tester.tap(find.byIcon(Icons.menu));
        await tester.pumpAndSettle();
        expect(find.text('Staff usernames'), findsNothing);
        final profileTile = find.descendant(of: find.byType(Drawer),
            matching: find.widgetWithText(ListTile, 'Manager'));
        await tester.ensureVisible(profileTile);
        await tester.tap(profileTile);
      }
      await tester.pumpAndSettle();
      expect(find.text('Role: Manager'), findsOneWidget);
      expect(find.text('Username: bakery-manager'), findsOneWidget);
      final ownSetting = find.widgetWithText(ListTile, 'Edit display name and username');
      final logout = find.widgetWithText(OutlinedButton, 'Logout');
      expect(tester.getSize(logout).width, tester.getSize(ownSetting).width);
      await tester.ensureVisible(ownSetting);
      await tester.tap(ownSetting);
      await tester.pumpAndSettle();
      expect(find.text('Cashier'), findsNothing);
      final nameField = find.widgetWithText(TextField, 'Display name');
      expect(tester.widget<TextField>(nameField).controller!.text, 'Manager');
      await tester.enterText(nameField, '   ');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(controller.saved, isNull);
      await tester.enterText(nameField, 'Front Desk');
      await tester.enterText(
        find.widgetWithText(TextField, 'Username'),
        'front-till',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(controller.saved, ('manager', 'front-till', 'Front Desk'));
      expect(find.text('Front Desk'), findsOneWidget);
      expect(find.text('Username: front-till'), findsOneWidget);
      controller.operator.value = controller.operator.value!.copyWith(
        id: 'cashier', displayName: 'Cashier', role: 'editor',
      );
      await tester.pumpAndSettle();
      expect(find.text('Role: Staff'), findsOneWidget);
      expect(find.text('Username: bakery-cashier'), findsOneWidget);
      await tester.ensureVisible(ownSetting);
      await tester.tap(ownSetting);
      await tester.pumpAndSettle();
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.byType(DropdownButton<String>)), findsNothing);
      final username = find.widgetWithText(TextField, 'Username');
      expect(tester.widget<TextField>(username).controller!.text, 'bakery-cashier');
      await tester.enterText(username, 'my-till');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(controller.saved, ('cashier', 'my-till', null));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Khmer sales view adapts to a desktop rail and phone navigation',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1150, 800);

      final controller = RegisterController(database);
      controller.snapshot.value = {
        'context': {
          'profile': {
            'name': 'Main register',
            'config': {
              'table_mode': 'disabled',
              'tax_mode': 'disabled',
              'tax_rate_bps': 0,
            },
          },
          'business': {'currency': 'KHR'},
        },
        'catalog': {
          'products': [
            {
              'id': 'coffee',
              'name': 'Coffee',
              'name_km': 'កាហ្វេ',
              'price_minor': 8000,
            },
          ],
        },
        'tables': [],
        'customers': [],
      };
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('km'),
          supportedLocales: const [Locale('km'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          translations: PosTranslations(),
          home: RegisterShell(controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('register-navigation-rail')),
        findsOneWidget,
      );
      expect(find.byTooltip('ការលក់'), findsOneWidget);
      expect(find.text('ការលក់'), findsNothing);
      final coffee = find.widgetWithText(ProductCard, 'កាហ្វេ');
      await tester.tap(coffee);
      await tester.pump();
      expect(controller.cart.length, 1);
      expect(controller.cartTotal, 8000);
      await tester.tap(coffee);
      await tester.pump();
      expect(controller.cart.single.quantity, 2);
      expect(controller.cartTotal, 16000);
      tester.view.physicalSize = const Size(430, 800);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(
        find.byTooltip(
          MaterialLocalizations.of(tester.element(find.byType(Scaffold)))
              .openAppDrawerTooltip,
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'sale toolbar debounces typing and submits product codes immediately',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1250, 800);

      final controller = RegisterController(database);
      controller.snapshot.value = _tableSnapshot('disabled')
        ..['catalog'] = {
          'products': [
            {
              'id': 'coffee',
              'name': 'Coffee',
              'code': 'C1',
              'price_minor': 300,
            },
            {
              'id': 'tea', 'name': 'Tea', 'code': 'T1', 'price_minor': 2000,
              'portions': [
                {'id': 'large', 'name': 'Large', 'price_minor': 3000},
                {'id': 'small', 'name': 'Small', 'price_minor': 2000},
                {'id': 'medium', 'name': 'Medium', 'price_minor': 2500},
              ],
            },
          ],
        };
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(controller),
        ),
      );
      await tester.pumpAndSettle();

      final toolbar = find.byKey(const ValueKey('register-toolbar'));
      final search = find.descendant(
        of: toolbar,
        matching: find.byType(TextField),
      );
      final coffee = find.widgetWithText(ProductCard, 'Coffee');
      final tea = find.widgetWithText(ProductCard, 'Tea');
      expect(find.text('1 USD = 4,000 KHR'), findsOneWidget);
      expect(find.descendant(of: tea, matching: find.text(r'$20.00 – $30.00')), findsOneWidget);
      expect(search, findsOneWidget);
      for (final width in [1250.0, 1080.0, 900.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pumpAndSettle();
        final toolbarRect = tester.getRect(toolbar);
        final searchRect = tester.getRect(search);
        if (width >= 1080) expect(searchRect.width, greaterThan(300));
        expect(searchRect.height, greaterThanOrEqualTo(48));
        expect(searchRect.center.dx, closeTo(toolbarRect.center.dx, 1));
        expect(searchRect.center.dy, closeTo(toolbarRect.center.dy, 1));
      }
      expect(coffee, findsOneWidget);
      expect(tea, findsOneWidget);
      expect(
        find.descendant(of: coffee, matching: find.text('C1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: coffee, matching: find.text(r'$3.00')),
        findsOneWidget,
      );

      await tester.enterText(search, 'Coffee');
      await tester.pump(const Duration(milliseconds: 500));
      expect(tea, findsOneWidget);
      await tester.enterText(search, ' tEA ');
      await tester.pump(const Duration(milliseconds: 699));
      expect(coffee, findsOneWidget);
      expect(tea, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1));
      expect(coffee, findsNothing);
      expect(tea, findsOneWidget);

      await tester.enterText(search, 'Coffee');
      await tester.pump();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pump();
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      expect(find.byTooltip('Clear search'), findsNothing);
      expect(coffee, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tea, findsOneWidget);

      await tester.enterText(search, 'c1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(controller.cart.single.product['id'], 'coffee');
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      await tester.pump(const Duration(milliseconds: 700));
      expect(coffee, findsOneWidget);
      expect(tea, findsOneWidget);

      tester.view.physicalSize = const Size(390, 800);
      await tester.pumpAndSettle();
      expect(search, findsOneWidget);
      await tester.enterText(search, 'Tea');
      await tester.tap(find.widgetWithText(NavigationDestination, 'Sales'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('first PIN offer can be skipped and reopened from the rail', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1220, 780);
    final controller = RegisterController(database)..offerPinSetup = true;
    controller.operator.value = const RegisterOperator(
      id: 'cashier',
      email: 'cashier@example.test',
      displayName: 'Cashier',
      role: 'editor',
      failedPins: 0,
      accessRevoked: false,
    );
    controller.snapshot.value = _tableSnapshot('disabled');
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Set up a PIN?'), findsOneWidget);
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    expect(find.text('Table plan'), findsNothing);
    expect(find.byTooltip('Table plan'), findsNothing);
    expect(controller.pinConfigured.value, isFalse);
    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('cashier@example.test'), findsOneWidget);
    expect(find.text('Language'), findsOneWidget);
    tester.view.physicalSize = const Size(430, 800);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextButton, 'ខ្មែរ').hitTestable(), findsOneWidget);
    tester.view.physicalSize = const Size(1220, 780);
    await tester.pumpAndSettle();
    await tester.tap(find.text('PIN is off'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(OutlinedButton, '1'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Confirm PIN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (locale, width) in [
    (const Locale('en'), 320.0),
    (const Locale('km'), 330.0),
  ]) {
    testWidgets('cart actions fit a narrow cart in ${locale.languageCode}', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final font = FontLoader('Noto Sans Khmer')
          ..addFont(rootBundle.load('assets/fonts/NotoSansKhmer.ttf'));
        await font.load();
      });
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      final register = RegisterController(database)
        ..snapshot.value = _tableSnapshot('disabled');
      Get.put(SaleController(register.sales));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: locale,
          translations: PosTranslations(),
          supportedLocales: [locale],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: CartItemActions(
                line: const CartLine({
                  'id': 'coffee',
                  'name': 'Coffee',
                  'price_minor': 250,
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Rect action(String key) =>
          tester.getRect(find.widgetWithText(OutlinedButton, key.tr));
      final price = action('cart_price');
      final quantity = action('cart_qty');
      final reorder = action('cart_reorder');
      final delete = action('cart_delete');
      final more = tester.getRect(find.byTooltip('cart_more'.tr));
      expect(quantity.left - price.right, closeTo(6, .1));
      expect(more.right, closeTo(width, 4));
      expect(price.height, lessThanOrEqualTo(34));
      expect(more.height, lessThanOrEqualTo(34));
      if (locale.languageCode == 'en') {
        for (final control in [quantity, reorder, delete, more]) {
          expect(control.center.dy, closeTo(price.center.dy, .1));
        }
      } else {
        expect(reorder.width, greaterThan(price.width));
        expect(reorder.height, price.height);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final size in [const Size(360, 600), const Size(1250, 900)]) {
    testWidgets('product card options at ${size.width}px', (tester) async {
      final compact = size.width < 600;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      final data = _tableSnapshot('disabled');
      data['context']['business']['currency'] = 'KHR';
      const bigBookId = '5fba8322-66c6-4a88-b0db-1682ed2ae50e';
      data['catalog']['products'] = [
        {
          'id': 'novel',
          'name': 'Novel Book',
          'price_minor': 5500,
          'portions': [
            {
              'id': bigBookId,
              'label_km': 'Big Book',
              'label_en': '',
              'price_minor': 5500,
            },
            {
              'id': 'c57b4403-fdca-4c3b-b164-1d32f990ae67',
              'label_km': 'សៀវភៅធំ',
              'label_en': 'Large Book',
              'price_minor': 7500,
            },
          ],
          'modifier_groups': [
            for (var n = 1; n <= 8; n++)
              {
                'id': 'extras-$n',
                'name': 'Extras $n',
                'options': [
                  {'id': 'extra-$n', 'name': 'Extra $n', 'price_minor': 0},
                ],
              },
            {
              'id': 'cover',
              'name': 'Cover',
              'required': true,
              'options': [
                {'id': 'hardcover', 'name': 'Hardcover', 'price_minor': 0},
              ],
            },
          ],
        },
      ];
      final register = RegisterController(database)..snapshot.value = data;
      Get.put(SaleController(register.sales));
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light.copyWith(
            platform: compact ? TargetPlatform.android : TargetPlatform.windows,
          ),
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: const Scaffold(body: SellView()),
        ),
      );
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('catalog-product-novel'));
      await tester.tap(card);
      await tester.pumpAndSettle();
      final options = find.byType(ProductOptionsDialog);
      expect(options, findsOneWidget);
      expect(
        find.ancestor(of: options, matching: find.byType(BottomSheet)),
        compact ? findsOneWidget : findsNothing,
      );
      expect(
        find.descendant(of: options, matching: find.byType(AlertDialog)),
        compact ? findsNothing : findsOneWidget,
      );
      final add = find.widgetWithText(FilledButton, 'Add');
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      final addPosition = tester.getRect(add);
      final bigBook = find.widgetWithText(ChoiceChip, 'Big Book · 5,500 ៛');
      expect(bigBook, findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Large Book · 7,500 ៛'),
        findsOneWidget,
      );
      expect(find.textContaining(bigBookId), findsNothing);
      await tester.tap(bigBook);
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(add).onPressed, isNull);
      final hardcover = find.widgetWithText(FilterChip, 'Hardcover');
      await tester.ensureVisible(hardcover);
      await tester.pumpAndSettle();
      expect(tester.getRect(add), addPosition);
      await tester.tap(hardcover);
      await tester.pumpAndSettle();
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(options, findsNothing);
      expect(register.cart.single.portion?['id'], bigBookId);
      expect(register.cart.single.catalogBase, 5500);
      expect(register.cart.single.modifiers.single['id'], 'hardcover');
      if (!compact) {
        expect(
          find.descendant(
            of: find.byType(SaleCart),
            matching: find.text('Big Book'),
          ),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('selected cart actions update the quote and keep paid options', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1250, 900);
    final sizes = [
      {'id': 'small', 'label': 'Small', 'price_minor': 250},
      {'id': 'large', 'label': 'Large', 'price_minor': 400},
    ];
    final milk = {'id': 'milk', 'label': 'Milk', 'price_minor': 25};
    final coffee = {
      'id': 'coffee',
      'name': 'Coffee',
      'code': 'C1',
      'price_minor': 250,
      'portions': sizes,
      'modifier_groups': [
        {
          'id': 'extras',
          'label': 'Extras',
          'options': [milk],
        },
      ],
    };
    final data = _tableSnapshot('disabled');
    data['context']['capabilities'] = {'cart_line_edits': true};
    data['catalog'] = {
      'products': [coffee],
    };
    final controller = RegisterController(database)..snapshot.value = data;
    controller.add(CartLine(coffee, portion: sizes.first, modifiers: [milk]));
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(controller),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder finder) async {
      await tester.pump();
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> more(String label) async {
      await tap(
        find.byWidgetPredicate(
          (widget) => widget is PopupMenuButton && widget.tooltip == 'More',
        ),
      );
      await tap(
        find.descendant(
          of: find.byWidgetPredicate((widget) => widget is PopupMenuItem),
          matching: find.text(label),
        ),
      );
    }

    final name = find.text('C1 · Coffee');
    await tap(name);
    await tap(find.widgetWithText(OutlinedButton, 'Price'));
    await tester.enterText(find.widgetWithText(TextField, 'USD'), '3.00');
    await tap(find.widgetWithText(FilledButton, 'Next'));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save')).onPressed, isNull);
    await tester.enterText(find.widgetWithText(TextField, 'Reason'), 'Member price');
    await tap(find.text('Save reason for next time'));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(controller.cart.single.unit, 325);
    expect(controller.cart.single.priceChangeReason, 'Member price');
    expect(await database.priceReasons(), contains('Member price'));
    await tap(find.widgetWithText(OutlinedButton, 'Qty'));
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      '2',
    );
    await tap(find.widgetWithText(FilledButton, 'Save'));
    await more('Note');
    await tester.enterText(find.widgetWithText(TextField, 'Note'), 'No ice');
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(find.text('No ice'), findsOneWidget);
    await more('Discount');
    await tap(find.text('Amount'));
    await tester.enterText(find.widgetWithText(TextField, 'USD'), '0.50');
    await tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.enterText(
      find.widgetWithText(TextField, 'Discount note'),
      'Promotion',
    );
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(controller.cartTotal, 600);
    expect(find.text('24,000 ៛'), findsOneWidget);

    await more('Edit');
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, r'Milk · $0.25'))
          .selected,
      isTrue,
    );
    await tap(find.widgetWithText(ChoiceChip, r'Large · $4.00'));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(controller.cart.single.basePriceOverride, isNull);
    expect(controller.cartTotal, 800);
    await tap(find.widgetWithText(OutlinedButton, 'Re-Order'));
    expect(controller.cart.single.unit, 425);
    expect(controller.cart.single.quantity, 3);
    expect(controller.cart.single.note, 'No ice');
    expect(tester.widget<CartItemRow>(find.byType(CartItemRow)).selected, isTrue);

    await more('Mark as Free');
    await tester.enterText(find.widgetWithText(TextField, 'Free quantity'), '3');
    await tap(find.widgetWithText(FilledButton, 'Next'));
    await tester.enterText(find.widgetWithText(TextField, 'Reason'), 'Courtesy');
    await tap(find.text('Save reason for next time'));
    await tap(find.widgetWithText(FilledButton, 'Save'));
    expect(controller.cartTotal, 0);
    expect(controller.cart.single.isFree, isTrue);
    expect(controller.cart.single.freeReason, 'Courtesy');
    expect(await database.freeItemReasons(), contains('Courtesy'));
    await more('Restore Price');
    expect(controller.cartTotal, 1275);
    await tap(find.widgetWithText(OutlinedButton, 'Re-Order'));
    expect(controller.cart.single.quantity, 4);
    await tap(find.widgetWithText(OutlinedButton, 'Delete'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(controller.cart, isEmpty);
    controller.add(CartLine(coffee, portion: sizes.first, modifiers: [milk]));

    tester.view.physicalSize = const Size(390, 680);
    await tester.pumpAndSettle();
    await tap(find.byType(CartFooter));
    final mobileCart = find.byKey(const ValueKey('sale-cart-modal'));
    expect(mobileCart, findsOneWidget);
    expect(find.byType(CartItemRow), findsOneWidget);
    for (var index = 0; index < 12; index++) {
      controller.add(
        CartLine(
          {
            'id': 'fixture_$index',
            'name': 'កាហ្វេទឹកដោះគោទឹកកក និងស្ករតិច $index',
            'price_minor': 250,
          },
          modifiers: [
            milk,
            {'id': 'syrup', 'label': 'Syrup', 'price_minor': 75},
          ],
        ),
      );
    }
    await tester.pumpAndSettle();
    final pay = find.descendant(
      of: mobileCart,
      matching: find.widgetWithText(FilledButton, 'Pay'),
    );
    final payPosition = tester.getCenter(pay);
    final list = find.descendant(
      of: mobileCart,
      matching: find.byType(CustomScrollView),
    );
    await tester.drag(list, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getCenter(pay), payPosition);
    expect(pay.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('tables still open after the register loading dialog closes', (tester) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    final register = RegisterController(database);
    register.snapshot.value = _tableSnapshot('required', prompt: false);
    register.tab.value = register.landingTab;
    final ready = false.obs;
    await tester.pumpWidget(GetMaterialApp(
      translations: PosTranslations(),
      locale: const Locale('en'),
      home: Obx(() => ready.value ? RegisterShell(register) : const SizedBox()),
    ));
    await tester.pumpAndSettle();
    final dialog = Get.dialog<void>(const AlertDialog(content: Text('Loading register')));
    await tester.pumpAndSettle();
    ready.value = true;
    await tester.pump();
    Get.back<void>();
    await tester.pumpAndSettle();
    await dialog;
    await tester.tap(find.text('Bar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bar table'));
    await tester.pumpAndSettle();
    expect(find.byType(SellView), findsOneWidget);
    expect(register.tableId.value, 'b1');
    final sales = Get.find<SaleController>();
    await tester.pumpWidget(const SizedBox());
    expect(sales.isClosed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'required tables open a separate sale screen from the grouped plan',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1220, 820);
      final controller = RegisterController(database);
      controller.snapshot.value = _tableSnapshot('required', prompt: true);
      controller.tab.value = controller.landingTab;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(controller.tab.value, RegisterController.tablesTab);
      final rail = find.byKey(const ValueKey('register-navigation-rail'));
      expect(
        find.descendant(of: rail, matching: find.byTooltip('Sell')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: rail, matching: find.byType(Text)),
        findsNothing,
      );
      expect(
        find.descendant(of: rail, matching: find.byTooltip('Table plan')),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Sales'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sell'));
      await tester.pumpAndSettle();
      expect(find.byType(TablePlanView), findsOneWidget);
      expect(find.byType(SellView), findsNothing);
      expect(find.text('Dining room'), findsOneWidget);
      expect(find.text('Bar table'), findsNothing);
      await tester.tap(find.text('Bar'));
      await tester.pumpAndSettle();
      expect(find.text('Bar table'), findsOneWidget);
      await tester.tap(find.text('Bar table'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Guest count'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, '4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open table'));
      await tester.pumpAndSettle();
      expect(controller.tab.value, RegisterController.sellTab);
      expect(controller.tableId.value, 'b1');
      expect(controller.guestCover.value, 4);
      expect(find.widgetWithText(Tooltip, '4'), findsOneWidget);
      expect(find.text('Counter'), findsNothing);
      expect(find.byType(SellView), findsOneWidget);
      expect(find.byType(TablePlanView), findsNothing);
      expect(find.text('Sell · Bar table'), findsOneWidget);
      controller.applyProfileSnapshot(_tableSnapshot('required', prompt: true));
      await tester.pumpAndSettle();
      expect(find.byType(SellView), findsOneWidget);
      await tester.tap(find.widgetWithText(ProductCard, 'Coffee'));
      await tester.pumpAndSettle();
      expect(controller.cart.single.quantity, 1);

      tester.view.physicalSize = const Size(430, 800);
      await tester.pumpAndSettle();
      final navigation = tester.widget<NavigationBar>(
        find.byType(NavigationBar),
      );
      final labels = navigation.destinations.cast<NavigationDestination>().map(
        (destination) => destination.label,
      );
      expect(labels, ['Sell', 'Sales']);
      expect(navigation.selectedIndex, 0);
      await tester.tap(find.byTooltip('Back to table plan'));
      await tester.pumpAndSettle();
      expect(find.text('Leave this sale?'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(SellView), findsNothing);
      expect(find.byType(TablePlanView), findsOneWidget);
      expect(find.text('Bar table'), findsOneWidget);
      expect(
        tester
            .widget<TableCard>(find.widgetWithText(TableCard, 'Bar table'))
            .status,
        'vacant',
      );
      expect(controller.guestCover.value, isNull);
      await tester.tap(find.text('Bar table'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, '4'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open table'));
      await tester.pumpAndSettle();
      expect(find.byType(SellView), findsOneWidget);
      expect(find.byType(TablePlanView), findsNothing);
      expect(controller.cart, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final choice in ['Hold Order', 'Submit Order']) {
    testWidgets('$choice saves before navigating to Sales', (tester) async {
      final db = RegisterDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1250, 800);
      final register = _SubmitRegister(db)
        ..snapshot.value = _tableSnapshot('disabled');
      register.add(
        const CartLine({'id': 'coffee', 'name': 'Coffee', 'price_minor': 250}),
      );
      await tester.pumpWidget(
        GetMaterialApp(
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> choose() async {
        await tester.tap(find.byTooltip('Sales'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(choice));
        await tester.pumpAndSettle();
      }

      register.rejectSubmission = true;
      await choose();
      expect(register.tab.value, RegisterController.sellTab);
      expect(register.cart, hasLength(1));
      register.rejectSubmission = false;
      await choose();
      expect(register.tab.value, RegisterController.historyTab);
      expect(register.cart, isEmpty);
      final body = register.submissions.last.$2;
      expect(
        body['table_status'],
        choice == 'Hold Order' ? 'hold' : 'occupied',
      );
      expect(body['submit_order'] == true, choice == 'Submit Order');
    });
  }

  for (final mode in ['required', 'optional', 'disabled']) {
    testWidgets('The sale action confirms before submitting in $mode mode', (
      tester,
    ) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1220, 820);
      final register = _SubmitRegister(database);
      final startsNew = mode == 'required';
      register.snapshot.value = _tableSnapshot(mode, additionalBills: startsNew);
      if (mode != 'disabled') register.selectTable('a1');
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(register),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ProductCard, 'Coffee'));
      await tester.pumpAndSettle();

      final submit = startsNew
          ? find.byTooltip('New Order')
          : find.text('Submit');
      Future<void> openConfirmation() async {
        await tester.tap(submit);
        await tester.pumpAndSettle();
        expect(
          find.text('Are you sure you want to submit this order?'),
          findsOneWidget,
        );
      }

      await openConfirmation();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(register.submissions, isEmpty);
      expect(register.cart, hasLength(1));

      if (mode == 'optional') {
        register.rejectSubmission = true;
        await openConfirmation();
        await tester.tap(find.text('Confirm'));
        await tester.pumpAndSettle();
        expect(register.submissions, hasLength(1));
        expect(register.cart, hasLength(1));
        expect(register.tableId.value, 'a1');
        expect(find.byType(SellView), findsOneWidget);
        register.rejectSubmission = false;
        register.submissions.clear();
      }

      await openConfirmation();
      expect(register.submissions, isEmpty);
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      final (action, body) = register.submissions.single;
      expect(action, RegisterAction.hold);
      expect(body['table_status'], 'occupied');
      expect(body['table_id'], mode == 'disabled' ? null : 'a1');
      expect(body['start_new_at_table'] == true, startsNew);
      expect(register.cart, isEmpty);
      expect(register.tableId.value, startsNew ? 'a1' : null);
      expect(register.message.value, 'ORDER_SAVED');
      expect(register.tab.value, RegisterController.sellTab);
      expect(find.byType(SellView), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('optional table mode opens a read-only grouped table dialog', (
    tester,
  ) async {
    final database = RegisterDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    addTearDown(Get.reset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1220, 820);
    final controller = RegisterController(database);
    controller.snapshot.value = _tableSnapshot('optional');
    controller.tab.value = controller.landingTab;
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.light,
        locale: const Locale('en'),
        translations: PosTranslations(),
        home: RegisterShell(controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.tab.value, RegisterController.sellTab);
    final rail = find.byKey(const ValueKey('register-navigation-rail'));
    final tablePlanDestination = find.descendant(
      of: rail,
      matching: find.byTooltip('Table plan'),
    );
    expect(find.descendant(of: rail, matching: find.byTooltip('Apps')), findsNothing);
    expect(tablePlanDestination, findsOneWidget);
    await tester.tap(tablePlanDestination);
    await tester.pumpAndSettle();
    expect(find.byType(TablePlanView), findsOneWidget);
    expect(find.byType(SellView), findsNothing);

    tester.view.physicalSize = const Size(430, 800);
    await tester.pumpAndSettle();
    final bottomNavigation = find.byType(NavigationBar);
    final navigation = tester.widget<NavigationBar>(bottomNavigation);
    expect(
      navigation.destinations.cast<NavigationDestination>().map(
        (destination) => destination.label,
      ),
      ['Sell', 'Table plan', 'Sales'],
    );
    expect(navigation.selectedIndex, 1);
    await tester.tap(
      find.descendant(of: bottomNavigation, matching: find.text('Sell')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SellView), findsOneWidget);
    await tester.tap(
      find.descendant(of: bottomNavigation, matching: find.text('Table plan')),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TablePlanView), findsOneWidget);
    expect(find.byType(SellView), findsNothing);

    tester.view.physicalSize = const Size(1220, 820);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back to Sell'));
    await tester.pumpAndSettle();
    expect(find.byType(SellView), findsOneWidget);
    expect(find.byType(TablePlanView), findsNothing);
    await tester.tap(find.widgetWithText(ProductCard, 'Coffee'));
    await tester.pumpAndSettle();
    expect(controller.cart.single.quantity, 1);
    controller.selectTable('a1');
    await tester.pumpAndSettle();
    final tables = find.byType(BillTableChip);
    await tester.tap(tables);
    await tester.pumpAndSettle();
    final dialog = find.byType(SelectTableNumberWidget);
    Finder inDialog(Finder matching) =>
        find.descendant(of: dialog, matching: matching);
    final current = inDialog(find.widgetWithText(TableCard, 'Window table'));
    expect(tester.widget<TableCard>(current).selected, isTrue);
    await tester.tap(inDialog(find.text('Bar')));
    await tester.pumpAndSettle();
    final bar = inDialog(find.widgetWithText(TableCard, 'Bar table'));
    expect(tester.widget<TableCard>(bar).onTap, isNull);
    await tester.tap(bar);
    await tester.pumpAndSettle();
    expect(controller.tableId.value, 'a1');
    expect(controller.cart.single.quantity, 1);
    await tester.tap(inDialog(find.byTooltip('Close')));
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(430, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(CartFooter));
    await tester.pumpAndSettle();
    await tester.tap(tables);
    await tester.pumpAndSettle();
    expect(current, findsOneWidget);
    await tester.tap(inDialog(find.byType(BackButton)));
    await tester.pumpAndSettle();
    expect(controller.tableId.value, 'a1');
    expect(controller.guestCover.value, isNull);
    expect(controller.cart.single.quantity, 1);
    await tester.tap(find.byTooltip('Add products'));
    await tester.pumpAndSettle();

    controller.selectTable('b1', cover: 4);
    final required = _tableSnapshot('required');
    required['tables'] = jsonRows(required['tables'])
        .where((row) => row['group_id'] == 'dining')
        .toList();
    controller.applyProfileSnapshot(required);
    await tester.pumpAndSettle();
    expect(find.byType(TablePlanView), findsOneWidget);
    expect(find.byType(SellView), findsNothing);
    expect(controller.tableId.value, isNull);
    expect(controller.guestCover.value, isNull);
    expect(controller.cart.single.quantity, 1);
    await tester.tap(find.text('Window table'));
    await tester.pumpAndSettle();
    expect(find.byType(SellView), findsOneWidget);
    expect(controller.tableId.value, 'a1');
    expect(controller.cart.single.quantity, 1);
    expect(tester.takeException(), isNull);
  });

  test(
    'requiring a table clears an empty selection from optional mode',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final controller = RegisterController(database);
      controller.applyProfileSnapshot(_tableSnapshot('optional'));
      controller.selectTable('a1');

      controller.applyProfileSnapshot(_tableSnapshot('required'));

      expect(controller.tableId.value, isNull);
      expect(controller.tab.value, RegisterController.tablesTab);
      await controller.openTable('b1');
      expect(controller.tableId.value, 'b1');
      expect(controller.tab.value, RegisterController.sellTab);
      controller.applyProfileSnapshot(_tableSnapshot('required'));
      expect(controller.tableId.value, 'b1');
      expect(controller.tab.value, RegisterController.sellTab);
      controller.selectTab(RegisterController.tablesTab);
      await controller.openTable('a1');
      expect(controller.tableId.value, 'a1');
      expect(controller.tab.value, RegisterController.sellTab);
    },
  );

  testWidgets(
    'disabled tables hide table controls and retain enabled guest cover',
    (tester) async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      addTearDown(Get.reset);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1220, 820);
      final controller = RegisterController(database);
      controller.snapshot.value = _tableSnapshot('optional', prompt: true);
      controller.tab.value = controller.landingTab;
      controller.selectTable('a1', cover: 4);
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.light,
          locale: const Locale('en'),
          translations: PosTranslations(),
          home: RegisterShell(controller),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ProductCard, 'Coffee'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(Tooltip, '4'), findsOneWidget);
      controller.selectTab(RegisterController.tablesTab);
      await tester.pumpAndSettle();
      expect(find.byType(TablePlanView), findsOneWidget);

      controller.snapshot.value = _tableSnapshot('disabled', prompt: true);
      await tester.pumpAndSettle();

      void expectCounterSale() {
        expect(find.byType(SellView), findsOneWidget);
        expect(find.byType(TablePlanView), findsNothing);
        expect(find.byType(DropdownButtonFormField<String>), findsNothing);
        expect(find.text('Table plan'), findsNothing);
        expect(find.byTooltip('Table plan'), findsNothing);
        expect(find.widgetWithText(Tooltip, '4'), findsOneWidget);
        expect(find.text('Save order'), findsNothing);
        expect(find.text('Request bill'), findsNothing);
        expect(find.widgetWithText(FilledButton, 'Pay'), findsOneWidget);
        expect(controller.cart.single.quantity, 1);
      }

      expectCounterSale();
      tester.view.physicalSize = const Size(430, 800);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Tab).last);
      await tester.pumpAndSettle();
      expectCounterSale();
      expect(tester.takeException(), isNull);
    },
  );
}

Json _tableSnapshot(
  String mode, {
  bool prompt = false,
  bool additionalBills = false,
}) => {
  'context': {
    if (additionalBills) 'capabilities': {'additional_table_bills': true},
    'profile': {
      'name': 'Main register',
      'config': {'table_mode': mode, 'prompt_guest_cover': prompt},
    },
    'business': {'currency': 'USD', 'secondary_exchange_rate': '4000'},
  },
  'catalog': {
    'products': [
      {'id': 'coffee', 'name': 'Coffee', 'price_minor': 250},
    ],
  },
  'tables': [
    {
      'id': 'a1',
      'code': 'A1',
      'label': 'Window table',
      'group_id': 'dining',
      'group_name': 'Dining room',
    },
    {
      'id': 'b1',
      'code': 'B1',
      'label': 'Bar table',
      'group_id': 'bar',
      'group_name': 'Bar',
    },
  ],
  'customers': [],
};
