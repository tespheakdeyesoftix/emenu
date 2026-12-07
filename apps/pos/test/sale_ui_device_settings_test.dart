import 'package:drift/native.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/sales/sale/sale_screen_settings.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test(
    'table legend and create-order visibility persist on the device',
    () async {
      final database = RegisterDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final register = RegisterController(database);
      final service = register.sales;

      await service.loadScreenSettings();
      expect(service.showTableStatusLegend.value, isTrue);
      expect(service.showCreateOrderFab.value, isTrue);

      await service.setShowTableStatusLegend(false);
      await service.setShowCreateOrderFab(false);
      expect(
        await const FlutterSecureStorage().read(
          key: SaleScreenDeviceSettings.showTableStatusLegendKey,
        ),
        'false',
      );
      expect(
        await const FlutterSecureStorage().read(
          key: SaleScreenDeviceSettings.showCreateOrderFabKey,
        ),
        'false',
      );

      final restored = SaleService(register);
      await restored.loadScreenSettings();
      expect(restored.showTableStatusLegend.value, isFalse);
      expect(restored.showCreateOrderFab.value, isFalse);
    },
  );
}
