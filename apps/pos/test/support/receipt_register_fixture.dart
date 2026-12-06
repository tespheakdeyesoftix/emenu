import 'package:drift/native.dart';
import 'package:get/get.dart';
import 'package:emenu_pos/core/pos_api.dart';
import 'package:emenu_pos/core/register_database.dart';
import 'package:emenu_pos/features/printing/receipt_printing.dart';
import 'package:emenu_pos/features/register/register_controller.dart';
import 'package:emenu_pos/features/sales/sale/sale_service.dart';
import 'package:emenu_pos/features/notifications/recent_activity.dart';

/// Exercises receipt and cart behavior with the local authority and SQLite.
class ReceiptTestRegister extends RegisterController {
  ReceiptTestRegister(super.database, this.printReceipts, this.openDrawer);
  final PrintReceipts printReceipts;
  final Future<bool> Function(Json)? openDrawer;
  final recentActivityTypes = <RecentActivityType>[];
  @override
  bool get directOnlineSales => false;
  late final _receiptSales = SaleService(
    this,
    printReceipts: printReceipts,
    openDrawer: openDrawer,
  );
  @override
  SaleService get sales => _receiptSales;
  final errors = <Object>[];
  @override
  Future<void> run(
    Future<void> Function() action, {
    bool showLoading = true,
  }) async {
    busy.value = true;
    try {
      await action();
    } catch (error) {
      showError(error);
    } finally {
      busy.value = false;
    }
  }

  @override
  void showError(Object error) {
    errors.add(error);
    super.showError(error);
  }

  @override
  void wakeSaleSync() {}

  @override
  Future<void> recordRecentActivity(
    RecentActivityType type, {
    required String operatorId,
    required String saleId,
    String? saleNumber,
    String? tableId,
  }) async {
    recentActivityTypes.add(type);
  }

  static Future<ReceiptTestRegister> create(
    PrintReceipts printReceipts, {
    Future<bool> Function(Json)? openDrawer,
  }) async {
    final db = RegisterDatabase(NativeDatabase.memory());
    await db
        .into(db.registerInstallations)
        .insert(
          RegisterInstallationsCompanion.insert(
            apiOrigin: 'https://pos.example.test',
            businessSlug: 'receipt',
            businessId: 'receipt',
            branchId: 'main',
            profileId: 'front',
          ),
        );
    await db
        .into(db.registerOperators)
        .insert(
          RegisterOperatorsCompanion.insert(
            id: 'owner',
            email: 'owner@example.test',
            displayName: 'Dara',
            role: 'owner',
          ),
        );
    final snapshot = <String, dynamic>{
      'context': {
        'capabilities': {
          'cart_line_edits': true,
          'bill_request_lock': true,
          'sale_tips': true,
        },
        'business': {
          'id': 'receipt',
          'name': 'Angkor Café',
          'timezone': 'Asia/Phnom_Penh',
          'currency': 'USD',
          'secondary_currency': 'KHR',
          'secondary_exchange_rate': '4000',
        },
        'profile': {
          'id': 'front',
          'name': 'Front',
          'branch_id': 'main',
          'config': {
            'table_mode': 'optional',
            'working_day_enabled': false,
            'cashier_shift_enabled': false,
            'tax_mode': 'exclusive',
            'tax_rate_bps': 1000,
            'pos_receipt': {
              'template_id': 'pos_receipt',
              'close_sale_copies': 2,
            },
          },
        },
        'payment_types': [
          {
            'id': 'cash',
            'name': 'Cash USD',
            'kind': 'cash',
            'currencies': ['USD', 'KHR'],
          },
        ],
      },
      'catalog': {
        'products': [
          {
            'id': 'coffee',
            'name': 'កាហ្វេទឹកដោះគោ',
            'code': 'C01',
            'price_minor': 250,
          },
          {
            'id': 'iced',
            'name': 'កាហ្វេទឹកដោះគោ កាហ្វេទឹកដោះគោ / Iced milk coffee',
            'code': 'C02',
            'price_minor': 250,
          },
        ],
      },
      'tables': [
        {
          'id': 'table',
          'code': 'A12',
          'label': 'Patio A12',
          'status': 'available',
        },
      ],
      'customers': [],
    };
    await db.saveSnapshot('front', snapshot);
    final register = ReceiptTestRegister(db, printReceipts, openDrawer);
    register.installation.value = await db.installation();
    register.operator.value = await db.operatorById('owner');
    register.snapshot.value = snapshot;
    return register;
  }

  void addSampleSale() {
    sales.tableId.value = 'table';
    final products = jsonRows(
      jsonObject(snapshot.value!['catalog'])['products'],
    );
    sales.add(CartLine(products[0]).withLineEdits({'discount_minor': 25}));
    sales.add(CartLine(products[1]));
  }

  Future<HeldBill> requestedBill() async {
    final bills = await database.watchHeldBills(profileId: 'front').first;
    heldBills.assignAll(bills);
    return bills.single;
  }
}
