import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/extensions/json1.dart';
import 'package:drift/native.dart';

import 'pos_api.dart';
import '../features/printing/receipt_assets.dart';
import 'pricing.dart';
import 'register_history_scope.dart';

part 'register_database.g.dart';
part 'shift_sync_queue.dart';
part 'order_sync_recovery.dart';
part 'local_transaction_reset.dart';

typedef PendingBusiness = ({String id, String slug, String apiOrigin});

class RegisterUiPreferences extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get sellScreenLayout =>
      text().withDefault(const Constant('menu_top'))();
  TextColumn get cartPosition => text().withDefault(const Constant('right'))();
  IntColumn get orderProductListWidth =>
      integer().withDefault(const Constant(350))();
  IntColumn get catalogWidth => integer().withDefault(const Constant(200))();
  TextColumn get productLanguage => text().withDefault(const Constant('auto'))();
  TextColumn get productSort => text().withDefault(const Constant('sort_order'))();
  TextColumn get catalogSorting => text().nullable()();
  TextColumn get productPriceColor => text().nullable()();
  IntColumn get productNameSize => integer().withDefault(const Constant(14))();
  IntColumn get productPriceSize => integer().withDefault(const Constant(16))();
  TextColumn get pinnedDockActions => text().withDefault(const Constant('[]'))();
  BoolColumn get showProductImages => boolean().withDefault(const Constant(true))();
  BoolColumn get showSubmittedDeletions => boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {id};
}

class RegisterInstallations extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get apiOrigin => text()();
  TextColumn get businessSlug => text()();
  TextColumn get businessId => text()();
  TextColumn get branchId => text()();
  TextColumn get profileId => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class RegisterOperators extends Table {
  TextColumn get id => text()();
  TextColumn get email => text().unique()();
  TextColumn get displayName => text()();
  TextColumn get role => text()();
  IntColumn get failedPins => integer().withDefault(const Constant(0))();
  DateTimeColumn get blockedUntil => dateTime().nullable()();
  BoolColumn get accessRevoked =>
      boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {id};
}

class ProfileSnapshots extends Table {
  TextColumn get profileId => text()();
  TextColumn get payload => text()();
  DateTimeColumn get refreshedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {profileId};
}

@TableIndex(
  name: 'local_sales_one_reversal',
  columns: {#reversesSaleId},
  unique: true,
)
class LocalSales extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text()();
  TextColumn get operatorId => text()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get total => integer()();
  TextColumn get currency => text()();
  TextColumn get request => text()();
  TextColumn get settlement => text().nullable()();
  TextColumn get reversesSaleId =>
      text().nullable().references(LocalSales, #id)();

  @override
  Set<Column> get primaryKey => {id};
}

class HeldBills extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text()();
  TextColumn get tableId => text().nullable()();
  TextColumn get workingDayId => text().nullable()();
  TextColumn get payload => text()();
  IntColumn get revision => integer().withDefault(const Constant(1))();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class DiscardedBills extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text()();
  TextColumn get billId => text()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get workingDayId => text().nullable()();
  TextColumn get businessDate => text()();
  TextColumn get operatorName => text()();
  TextColumn get payload => text()();
  DateTimeColumn get discardedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class RegisterCartDrafts extends Table {
  TextColumn get operatorId => text().references(RegisterOperators, #id)();
  TextColumn get profileId => text()();
  TextColumn get billId => text().nullable()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {operatorId, profileId};
}

class ParkedTableDrafts extends Table {
  TextColumn get operatorId => text().references(RegisterOperators, #id)();
  TextColumn get profileId => text()();
  TextColumn get tableId => text()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {operatorId, profileId, tableId};
}

@TableIndex(name: 'sale_outbox_pending', columns: {#status, #retryAt})
class SaleOutbox extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get saleId => text().unique().references(LocalSales, #id)();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get retryAt => dateTime()();
  TextColumn get serverDraft => text().nullable()();
  TextColumn get lastError => text().nullable()();
}

class KitchenTemplates extends Table {
  TextColumn get scope => text()();
  TextColumn get settings => text()();
  @override
  Set<Column> get primaryKey => {scope};
}

class KitchenPrintJobs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get scope => text()();
  TextColumn get printerId => text()();
  TextColumn get payload => text()();
  TextColumn get device => text().nullable()();
  IntColumn get printed => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  TextColumn get error => text().nullable()();
}

class RegisterCommands extends Table {
  TextColumn get id => text()();
  TextColumn get operatorId => text()();
  TextColumn get profileId => text().nullable()();
  TextColumn get fingerprint => text()();
  TextColumn get result => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

class StoreNetworkSettings extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get mode => text()();
  TextColumn get endpoint => text().nullable()();
  TextColumn get fingerprint => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class StoreDevices extends Table {
  TextColumn get id => text()();
  TextColumn get profileId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get credentialHash => text().unique()();
  DateTimeColumn get pairedAt => dateTime()();
  DateTimeColumn get revokedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class StoreStaffGrants extends Table {
  TextColumn get deviceId => text().references(StoreDevices, #id)();
  TextColumn get operatorId => text()();
  TextColumn get displayName => text()();
  TextColumn get role => text()();
  TextColumn get credentialHash => text().unique()();

  @override
  Set<Column> get primaryKey => {deviceId, operatorId};
}

class TillCommands extends Table {
  TextColumn get operatorId => text()();
  TextColumn get commandId => text().unique()();
  TextColumn get action => text()();
  TextColumn get payload => text()();

  @override
  Set<Column> get primaryKey => {operatorId};
}

class ReceiptPrints extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get saleId => text()();
  TextColumn get operatorId => text()();
  IntColumn get copies => integer()();
  DateTimeColumn get sentAt => dateTime()();
}

class SubmittedOrderJobs extends Table {
  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get commandId => text().unique()();
  TextColumn get saleId => text()();
  TextColumn get profileId => text()();
  TextColumn get operatorId => text()();
  BoolColumn get cancel => boolean()();
  TextColumn get payload => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get retryAt => dateTime()();
  TextColumn get lastError => text().nullable()();
}

class StoreOperatingStates extends Table {
  IntColumn get id => integer().withDefault(const Constant(1))();
  TextColumn get epoch => text()();
  TextColumn get timezone => text()();
  IntColumn get sequence => integer().withDefault(const Constant(0))();
  TextColumn get phase => text().withDefault(const Constant('active'))();
  TextColumn get activity => text().withDefault(const Constant('{}'))();

  @override
  Set<Column> get primaryKey => {id};
}

class StoreOperatingEvents extends Table {
  TextColumn get epoch => text()();
  IntColumn get sequence => integer()();
  TextColumn get commandId => text().unique()();
  TextColumn get resourceId => text()();
  TextColumn get operatorId => text()();
  TextColumn get operatorName => text().nullable()();
  TextColumn get profileId => text().nullable()();
  TextColumn get kind => text()();
  TextColumn get envelope => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  DateTimeColumn get retryAt => dateTime()();
  TextColumn get lastError => text().nullable()();
  TextColumn get acknowledgment => text().nullable()();
  TextColumn get recoveryOwnerId => text().nullable()();
  TextColumn get recoveryReason => text().nullable()();

  @override
  Set<Column> get primaryKey => {epoch, sequence};
}

@DriftDatabase(
  tables: [
    RegisterUiPreferences,
    RegisterInstallations,
    RegisterOperators,
    ProfileSnapshots,
    LocalSales,
    SaleOutbox,
    HeldBills,
    DiscardedBills,
    RegisterCartDrafts,
    ParkedTableDrafts,
    RegisterCommands,
    KitchenTemplates,
    KitchenPrintJobs,
    StoreNetworkSettings,
    StoreDevices,
    StoreStaffGrants,
    TillCommands,
    ReceiptPrints,
    SubmittedOrderJobs,
    StoreOperatingStates,
    StoreOperatingEvents,
  ],
)
class RegisterDatabase extends _$RegisterDatabase {
  RegisterDatabase(super.executor, {ReceiptAssets? receiptAssets}) : _receiptAssets = receiptAssets ?? ReceiptAssets.instance;
  final ReceiptAssets _receiptAssets;
  final _liveBookingTableHints = <String, Map<String, Json>>{};

  factory RegisterDatabase.open(File file) =>
      RegisterDatabase(NativeDatabase.createInBackground(file));

  @override
  int get schemaVersion => 40;

  Future<void> _createOnlineOrderReviews() async {
    await customStatement('''
    CREATE TABLE IF NOT EXISTS online_order_reviews (
      business_id TEXT NOT NULL, order_id TEXT NOT NULL, bill_id TEXT NOT NULL,
      state TEXT NOT NULL, review TEXT NOT NULL,
      PRIMARY KEY (business_id, order_id)
    )
  ''');
    await customStatement('CREATE INDEX IF NOT EXISTS online_order_review_bill ON online_order_reviews (business_id, bill_id)');
    await customStatement('CREATE INDEX IF NOT EXISTS online_order_review_state ON online_order_reviews (business_id, state)');
  }

  Future<void> _createPendingBusiness() => customStatement('''
    CREATE TABLE IF NOT EXISTS pending_register_business (
      id INTEGER PRIMARY KEY CHECK(id = 1), business_id TEXT NOT NULL,
      slug TEXT NOT NULL, api_origin TEXT NOT NULL
    )
  ''');

  Future<PendingBusiness?> readPendingBusiness() async {
    final row = await customSelect(
      'SELECT business_id, slug, api_origin FROM pending_register_business WHERE id = 1',
    ).getSingleOrNull();
    if (row == null) return null;
    return (
      id: row.read<String>('business_id'),
      slug: row.read<String>('slug'),
      apiOrigin: row.read<String>('api_origin'),
    );
  }

  Future<void> savePendingBusiness(PendingBusiness business) => customStatement(
    'INSERT OR REPLACE INTO pending_register_business(id, business_id, slug, api_origin) VALUES(1, ?, ?, ?)',
    [business.id, business.slug, business.apiOrigin],
  );

  Future<void> clearPendingBusiness() =>
      customStatement('DELETE FROM pending_register_business WHERE id = 1');

  Future<void> _createStationSettings() => customStatement(
    'CREATE TABLE IF NOT EXISTS pos_station (id INTEGER PRIMARY KEY CHECK(id = 1), name TEXT NOT NULL)',
  );

  Future<String> stationName() async {
    final row = await customSelect('SELECT name FROM pos_station WHERE id = 1').getSingleOrNull();
    return row?.read<String>('name') ?? Platform.localHostname;
  }

  Future<void> saveStationName(String value) async {
    final name = value.trim();
    if (!validStationName(name)) throw const FormatException('invalid_station_name');
    await customStatement('INSERT OR REPLACE INTO pos_station(id, name) VALUES(1, ?)', [name]);
  }

  static bool validStationName(Object? name) => name is String &&
      name.trim().isNotEmpty && name.runes.length <= 80 &&
      !RegExp(r'[\x00-\x1f\x7f]').hasMatch(name);

  Future<void> _createOpenProductPresets() => customStatement('''
    CREATE TABLE IF NOT EXISTS open_product_presets (
      business_id TEXT NOT NULL, product_id TEXT NOT NULL,
      currency TEXT NOT NULL, name_key TEXT NOT NULL,
      name TEXT NOT NULL, price_minor INTEGER NOT NULL,
      PRIMARY KEY (business_id, product_id, currency, name_key)
    )
  ''');

  static String openProductNameKey(String name) =>
      name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  Future<List<Json>> openProductPresets(String businessId, String productId, String currency) async => [
    for (final row in await customSelect(
      'SELECT name_key,name,price_minor FROM open_product_presets WHERE business_id=? AND product_id=? AND currency=? ORDER BY name_key',
      variables: [Variable(businessId), Variable(productId), Variable(currency)],
    ).get()) row.data,
  ];

  Future<void> saveOpenProductPreset(String businessId, String productId, String currency, String name, int price) async {
    final cleaned = name.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleaned.isEmpty || cleaned.length > 250 || price < 0 || price > maxPosAmount) {
      throw const FormatException('INVALID_OPEN_PRODUCT');
    }
    await customStatement('''
      INSERT INTO open_product_presets(business_id,product_id,currency,name_key,name,price_minor)
      VALUES(?,?,?,?,?,?) ON CONFLICT(business_id,product_id,currency,name_key)
      DO UPDATE SET name=excluded.name,price_minor=excluded.price_minor
    ''', [businessId, productId, currency, openProductNameKey(cleaned), cleaned, price]);
  }

  Future<void> deleteOpenProductPreset(String businessId, String productId, String currency, String nameKey) => customStatement(
    'DELETE FROM open_product_presets WHERE business_id=? AND product_id=? AND currency=? AND name_key=?',
    [businessId, productId, currency, nameKey],
  );

  Future<void> _createOrderSyncReconciliations() => customStatement('''
    CREATE TABLE IF NOT EXISTS order_sync_reconciliations (
      command_id TEXT PRIMARY KEY, bill_id TEXT NOT NULL,
      target_bill_id TEXT NOT NULL, profile_id TEXT NOT NULL,
      reconciled_at TEXT NOT NULL, evidence TEXT NOT NULL
    )
  ''');

  Future<void> _createDocumentRanges() => customStatement('''
    CREATE TABLE IF NOT EXISTS document_ranges (
      id TEXT PRIMARY KEY, branch_id TEXT NOT NULL, profile_id TEXT NOT NULL, kind TEXT NOT NULL,
      revision INTEGER NOT NULL, period TEXT NOT NULL, series_scope TEXT NOT NULL DEFAULT '', prefix TEXT, digits INTEGER,
      next_value INTEGER, last_value INTEGER
    )
  ''');

  Future<void> _createProductFavorites() => customStatement('''
    CREATE TABLE IF NOT EXISTS product_favorites (
      business_id TEXT NOT NULL,
      product_id TEXT NOT NULL,
      PRIMARY KEY (business_id, product_id)
    )
  ''');

  Future<Set<String>> readProductFavorites(String businessId) async {
    final rows = await customSelect(
      'SELECT product_id FROM product_favorites WHERE business_id = ?',
      variables: [Variable.withString(businessId)],
    ).get();
    return {for (final row in rows) row.read<String>('product_id')};
  }

  Future<bool> toggleProductFavorite(String businessId, String productId) =>
      transaction(() async {
        final removed = await customUpdate(
          'DELETE FROM product_favorites WHERE business_id = ? AND product_id = ?',
          variables: [
            Variable.withString(businessId),
            Variable.withString(productId),
          ],
        );
        if (removed != 0) return false;
        await customStatement(
          'INSERT INTO product_favorites(business_id, product_id) VALUES (?, ?)',
          [businessId, productId],
        );
        return true;
      });

  Future<void> _createSavedNotes() => customStatement('''
    CREATE TABLE IF NOT EXISTS saved_notes (
      note_key TEXT NOT NULL,
      note TEXT NOT NULL COLLATE NOCASE,
      PRIMARY KEY (note_key, note)
    )
  ''');

  Future<List<String>> savedNotes(String noteKey) async => (await customSelect(
    'SELECT note FROM saved_notes WHERE note_key=? ORDER BY note COLLATE NOCASE',
    variables: [Variable<String>(noteKey)],
  ).get()).map((row) => row.read<String>('note')).toList();

  Future<void> rememberNote(String noteKey, String note) => customStatement(
    'INSERT OR IGNORE INTO saved_notes(note_key,note) VALUES(?,?)',
    [noteKey, note],
  );

  Future<void> forgetNote(String noteKey, String note) => customStatement(
    'DELETE FROM saved_notes WHERE note_key=? AND note=?',
    [noteKey, note],
  );

  Future<void> _createDiscountReasons() => customStatement(
    'CREATE TABLE IF NOT EXISTS cart_discount_reasons (reason TEXT PRIMARY KEY COLLATE NOCASE)',
  );

  Future<List<String>> discountReasons() async => (await customSelect(
    'SELECT reason FROM cart_discount_reasons ORDER BY reason COLLATE NOCASE',
  ).get()).map((row) => row.read<String>('reason')).toList();

  Future<void> rememberDiscountReason(String reason) => customStatement(
    'INSERT OR IGNORE INTO cart_discount_reasons(reason) VALUES(?)',
    [reason],
  );

  Future<void> forgetDiscountReason(String reason) => customStatement(
    'DELETE FROM cart_discount_reasons WHERE reason=?',
    [reason],
  );

  Future<void> _createFreeItemReasons() => customStatement(
    'CREATE TABLE IF NOT EXISTS cart_free_reasons (reason TEXT PRIMARY KEY COLLATE NOCASE)',
  );

  Future<List<String>> freeItemReasons() async => (await customSelect(
    'SELECT reason FROM cart_free_reasons ORDER BY reason COLLATE NOCASE',
  ).get()).map((row) => row.read<String>('reason')).toList();

  Future<void> rememberFreeItemReason(String reason) => customStatement(
    'INSERT OR IGNORE INTO cart_free_reasons(reason) VALUES(?)',
    [reason],
  );

  Future<void> forgetFreeItemReason(String reason) => customStatement(
    'DELETE FROM cart_free_reasons WHERE reason=?',
    [reason],
  );

  Future<void> _createPriceReasons() => customStatement(
    'CREATE TABLE IF NOT EXISTS cart_price_reasons (reason TEXT PRIMARY KEY COLLATE NOCASE)',
  );

  Future<List<String>> priceReasons() async => (await customSelect(
    'SELECT reason FROM cart_price_reasons ORDER BY reason COLLATE NOCASE',
  ).get()).map((row) => row.read<String>('reason')).toList();

  Future<void> rememberPriceReason(String reason) => customStatement(
    'INSERT OR IGNORE INTO cart_price_reasons(reason) VALUES(?)',
    [reason],
  );

  Future<void> forgetPriceReason(String reason) => customStatement(
    'DELETE FROM cart_price_reasons WHERE reason=?',
    [reason],
  );

  Future<void> _createDeletionTables() async {
    await customStatement(
      'CREATE TABLE IF NOT EXISTS cart_delete_reasons (reason TEXT PRIMARY KEY COLLATE NOCASE)',
    );
    await customStatement('''CREATE TABLE IF NOT EXISTS cart_item_deletions (
      id INTEGER PRIMARY KEY, deleted_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
      operator_id TEXT, bill_id TEXT, product_id TEXT NOT NULL,
      quantity INTEGER NOT NULL CHECK(quantity > 0), reason TEXT NOT NULL)''');
  }

  Future<List<String>> deletionReasons() async => (await customSelect(
    'SELECT reason FROM cart_delete_reasons ORDER BY reason COLLATE NOCASE',
  ).get()).map((row) => row.read<String>('reason')).toList();

  Future<void> forgetDeletionReason(String reason) => customStatement(
    'DELETE FROM cart_delete_reasons WHERE reason=?',
    [reason],
  );

  Future<void> recordItemDeletion({
    required String product,
    required num quantity,
    required String reason,
    required bool remember,
    String? operatorId,
    String? billId,
  }) async {
    await customStatement(
      'INSERT INTO cart_item_deletions(operator_id,bill_id,product_id,quantity,reason) VALUES(?,?,?,?,?)',
      [operatorId, billId, product, quantity, reason],
    );
    if (remember)
      await customStatement(
        'INSERT OR IGNORE INTO cart_delete_reasons(reason) VALUES(?)',
        [reason],
      );
  }

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) async {
      await migrator.createAll();
      await _createOnlineOrderReviews();
      await _createPaidCorrectionArchive();
      await _createPendingBusiness();
      await _createStationSettings();
      await _createDeletionTables();
      await _createPriceReasons();
      await _createFreeItemReasons();
      await _createDiscountReasons();
      await _createSavedNotes();
      await _createProductFavorites();
      await _createDocumentRanges();
      await _createOrderSyncReconciliations();
      await _createOpenProductPresets();
    },
    onUpgrade: (migrator, from, to) async {
      if (from >= 13 && from < 40) {
        await migrator.addColumn(
          registerUiPreferences,
          registerUiPreferences.catalogSorting,
        );
      }
      if (from >= 13 && from < 38) {
        await migrator.addColumn(
          registerUiPreferences,
          registerUiPreferences.cartPosition,
        );
      }
      if (from >= 13 && from < 39) {
        await migrator.addColumn(
          registerUiPreferences,
          registerUiPreferences.showProductImages,
        );
      }
      if (from >= 13 && from < 37) {
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.productSort);
      }
      if (from < 36) await _createOnlineOrderReviews();
      if (from < 35) await _createPaidCorrectionArchive();
      if (from < 34) await _createPendingBusiness();
      if (from >= 13 && from < 33) {
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.pinnedDockActions);
      }
      if (from >= 13 && from < 32) {
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.showSubmittedDeletions);
      }
      if (from < 31) await _createStationSettings();
      if (from < 30) {
        await migrator.createTable(kitchenTemplates);
        await migrator.createTable(kitchenPrintJobs);
      }
      if (from >= 13 && from < 29) {
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.productPriceColor);
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.productNameSize);
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.productPriceSize);
      }
      if (from >= 24 && from < 28) {
        final columns = await customSelect('PRAGMA table_info(document_ranges)').get();
        if (!columns.any((column) => column.read<String>('name') == 'series_scope')) {
          await customStatement("ALTER TABLE document_ranges ADD COLUMN series_scope TEXT NOT NULL DEFAULT ''");
        }
      }
      if (from >= 13 && from < 27) {
        await migrator.addColumn(registerUiPreferences, registerUiPreferences.productLanguage);
      }
      if (from < 26) await _createOpenProductPresets();
      if (from < 25) await _createOrderSyncReconciliations();
      if (from < 24) await _createDocumentRanges();
      if (from < 23) await _createProductFavorites();
      if (from < 21) await _createSavedNotes();
      if (from < 20) await _createDiscountReasons();
      if (from < 19) await _createFreeItemReasons();
      if (from < 18) await _createPriceReasons();
      if (from < 17) await _createDeletionTables();
      if (from < 16) await migrator.createTable(submittedOrderJobs);
      if (from < 13) await migrator.createTable(registerUiPreferences);
      if (from < 14) await migrator.createTable(discardedBills);
      if (from >= 13 && from < 15) {
        await migrator.addColumn(
          registerUiPreferences,
          registerUiPreferences.catalogWidth,
        );
      }
      if (from < 2) await migrator.createTable(heldBills);
      if (from < 3) await migrator.createTable(registerCommands);
      if (from < 4) {
        await migrator.createTable(storeNetworkSettings);
        await migrator.createTable(storeDevices);
        await migrator.createTable(storeStaffGrants);
        await migrator.createTable(tillCommands);
      }
      if (from < 5) {
        await migrator.addColumn(
          registerOperators,
          registerOperators.accessRevoked,
        );
      }
      if (from < 6) await migrator.createTable(receiptPrints);
      if (from < 7) {
        await migrator.createTable(storeOperatingStates);
        await migrator.createTable(storeOperatingEvents);
      }
      if (from < 8) {
        await migrator.addColumn(localSales, localSales.reversesSaleId);
        await customStatement(
          'CREATE UNIQUE INDEX local_sales_one_reversal ON local_sales (reverses_sale_id)',
        );
      }
      if (from < 9) await migrator.createTable(registerCartDrafts);
      if (from < 12) await migrator.createTable(parkedTableDrafts);
      if (from >= 3 && from < 10) {
        await migrator.addColumn(registerCommands, registerCommands.profileId);
      }
      if (from >= 4 && from < 10) {
        await migrator.addColumn(storeDevices, storeDevices.profileId);
      }
      if (from >= 7 && from < 10) {
        await migrator.addColumn(
          storeOperatingEvents,
          storeOperatingEvents.profileId,
        );
      }
      if (from >= 7 && from < 11) {
        await migrator.addColumn(
          storeOperatingEvents,
          storeOperatingEvents.operatorName,
        );
        await migrator.addColumn(
          storeOperatingEvents,
          storeOperatingEvents.recoveryOwnerId,
        );
        await migrator.addColumn(
          storeOperatingEvents,
          storeOperatingEvents.recoveryReason,
        );
      }
      if (from >= 2 && from < 22) {
        await migrator.alterTable(TableMigration(heldBills));
      }
    },
    beforeOpen: (_) async {
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA journal_mode = WAL');
      await customStatement('PRAGMA synchronous = FULL');
      await customStatement('PRAGMA busy_timeout = 5000');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS telegram_message_templates (
          profile_id TEXT PRIMARY KEY, templates TEXT NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS telegram_notification_outbox (
          command_id TEXT PRIMARY KEY, profile_id TEXT NOT NULL,
          event TEXT NOT NULL, chat_id TEXT NOT NULL, message TEXT NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS telegram_receipt_jobs (
          command_id TEXT PRIMARY KEY REFERENCES telegram_notification_outbox(command_id) ON DELETE CASCADE,
          format TEXT NOT NULL, snapshot TEXT NOT NULL
        )
      ''');
      await customStatement('''
        CREATE TABLE IF NOT EXISTS telegram_receipt_parts (
          command_id TEXT NOT NULL REFERENCES telegram_receipt_jobs(command_id) ON DELETE CASCADE,
          part INTEGER NOT NULL, extension TEXT NOT NULL, bytes BLOB NOT NULL,
          PRIMARY KEY (command_id, part)
        )
      ''');
    },
  );

  Future<Json?> readUiPreferences() async {
    final row = await (select(
      registerUiPreferences,
    )..where((row) => row.id.equals(1))).getSingleOrNull();
    return row == null
        ? null
        : {
            'pinned_dock_actions': jsonDecode(row.pinnedDockActions),
            'sell_screen_layout': row.sellScreenLayout,
            'cart_position': row.cartPosition,
            'order_product_list_width': row.orderProductListWidth,
            'catalog_width': row.catalogWidth,
            'product_language': row.productLanguage,
            'product_sort': row.productSort,
            if (row.catalogSorting != null)
              'catalog_sorting': row.catalogSorting,
            'product_price_color': row.productPriceColor,
            'product_name_size': row.productNameSize,
            'product_price_size': row.productPriceSize,
            'show_submitted_deletions': row.showSubmittedDeletions,
            'show_product_images': row.showProductImages,
          };
  }

  Future<void> savePinnedDockActions(List<String> actions) =>
      into(registerUiPreferences).insertOnConflictUpdate(
        RegisterUiPreferencesCompanion.insert(
          id: const Value(1),
          pinnedDockActions: Value(jsonEncode(actions)),
        ),
      );

  Future<void> saveUiPreferences(
    String layout,
    int width, {
    String? cartPosition,
    int catalogWidth = 200,
    String productLanguage = 'auto',
    String? catalogSorting,
    String? productPriceColor,
    int productNameSize = 14,
    int productPriceSize = 16,
    bool showProductImages = true,
    bool showSubmittedDeletions = true,
  }) => into(registerUiPreferences).insertOnConflictUpdate(
    RegisterUiPreferencesCompanion.insert(
      id: const Value(1),
      sellScreenLayout: Value(layout),
      cartPosition: cartPosition == null ? const Value.absent() : Value(cartPosition),
      orderProductListWidth: Value(width),
      catalogWidth: Value(catalogWidth),
      productLanguage: Value(productLanguage),
      catalogSorting: catalogSorting == null
          ? const Value.absent()
          : Value(catalogSorting),
      productPriceColor: Value(productPriceColor),
      productNameSize: Value(productNameSize),
      productPriceSize: Value(productPriceSize),
      showProductImages: Value(showProductImages),
      showSubmittedDeletions: Value(showSubmittedDeletions),
    ),
  );

  Future<RegisterInstallation?> installation() => (select(
    registerInstallations,
  )..where((row) => row.id.equals(1))).getSingleOrNull();

  Future<ProfileSnapshot?> profileSnapshot(String profileId) => (select(
    profileSnapshots,
  )..where((row) => row.profileId.equals(profileId))).getSingleOrNull();

  Future<Json?> readSnapshot(String profileId) async {
    final row = await profileSnapshot(profileId);
    return row == null ? null : effectiveSnapshot(row);
  }

  Future<bool> hasLocalTableTransactions(String tableId) async {
    final row = await customSelect(
      '''SELECT EXISTS(SELECT 1 FROM held_bills WHERE table_id=?1)
        OR EXISTS(SELECT 1 FROM local_sales WHERE json_extract(request, '\$.draft.table_id')=?1)
        OR EXISTS(SELECT 1 FROM discarded_bills WHERE json_extract(payload, '\$.table_id')=?1)
        AS linked''',
      variables: [Variable.withString(tableId)],
    ).getSingle();
    return row.read<int>('linked') == 1;
  }

  Future<void> removeCachedTable(String tableId) async {
    await customUpdate(
      '''UPDATE profile_snapshots SET payload=json_set(payload, '\$.tables', json(
        (SELECT json_group_array(json(entry.value)) FROM json_each(payload, '\$.tables') entry
         WHERE json_extract(entry.value, '\$.id') IS NOT ?1)))
        WHERE EXISTS (SELECT 1 FROM json_each(payload, '\$.tables') entry
         WHERE json_extract(entry.value, '\$.id')=?1)''',
      variables: [Variable.withString(tableId)],
      updates: {profileSnapshots},
    );
  }

  Stream<Json?> watchSnapshot(String profileId) => customSelect(
    'SELECT 1',
    readsFrom: {
      profileSnapshots,
      storeOperatingStates,
      heldBills,
      localSales,
      discardedBills,
    },
  ).watch().asyncMap((_) => readSnapshot(profileId));

  Future<Json> effectiveSnapshot(ProfileSnapshot row) async {
    final snapshot = jsonObject(jsonDecode(row.payload));
    final normalized = await normalizeReceiptSnapshot(
      _withoutBookingTableHints(snapshot),
    );
    if (!identical(snapshot,normalized)) {
      await customUpdate('UPDATE profile_snapshots SET payload=? WHERE profile_id=? AND payload=?',
        variables:[Variable.withString(jsonEncode(normalized)),Variable.withString(row.profileId),Variable.withString(row.payload)]);
    }
    return _effectiveProfile(row.profileId, normalized);
  }

  Future<void> saveOperatorPermissions(String profileId, Json actor) async {
    await _ensureOperatorPermissions();
    if (actor['id'] is! String) return;
    await customStatement(
      'INSERT INTO operator_permissions(profile_id,user_id,permissions_json) VALUES(?,?,?) '
      'ON CONFLICT(profile_id,user_id) DO UPDATE SET permissions_json=excluded.permissions_json',
      [profileId, actor['id'], jsonEncode(actor['permissions'] ?? {})],
    );
  }

  Future<Json> operatorPermissions(String profileId, String id) async {
    await _ensureOperatorPermissions();
    final row = await customSelect(
      'SELECT permissions_json FROM operator_permissions WHERE profile_id=? AND user_id=?',
      variables: [Variable.withString(profileId), Variable.withString(id)],
    ).getSingleOrNull();
    return row == null ? {} : jsonObject(jsonDecode(row.read<String>('permissions_json')));
  }

  Future<void> _ensureOperatorPermissions() => customStatement(
    'CREATE TABLE IF NOT EXISTS operator_permissions (profile_id TEXT NOT NULL, user_id TEXT NOT NULL, '
    'permissions_json TEXT NOT NULL, PRIMARY KEY(profile_id,user_id))',
  );

  Future<void> cacheBusinessExchangeRate(String businessId, String base, String rate) async {
    await customUpdate(
      r"""UPDATE profile_snapshots SET payload=json_set(payload, '$.context.business.secondary_exchange_rate', ?)
          WHERE json_extract(payload, '$.context.business.id')=?
            AND json_extract(payload, '$.context.business.currency')=?
            AND json_extract(payload, '$.context.business.secondary_exchange_rate') IS NOT ?""",
      variables: [Variable.withString(rate), Variable.withString(businessId), Variable.withString(base), Variable.withString(rate)],
      updates: {profileSnapshots},
    );
  }

  Future<void> cacheReceiptSettings(String profileId, Json settings) async {
    await customUpdate(
      "UPDATE profile_snapshots SET payload=json_set(payload, '\$.context.profile.config.pos_receipt', json(?)) WHERE profile_id=?",
      variables: [Variable.withString(jsonEncode(settings)), Variable.withString(profileId)],
      updates: {profileSnapshots},
    );
  }

  Future<Json> normalizeReceiptSnapshot(Json snapshot, {Json? assetScope}) async {
    final context = snapshot['context'] as Map?;
    final profile = context?['profile'] as Map?;
    final config = profile?['config'] as Map?;
    final value = config?['pos_receipt'];
    if (value is! Map) return snapshot;
    if (!ReceiptAssets.needsExtraction(value)) return snapshot;
    if (assetScope == null) {
      final setup = await installation();
      if (setup == null) throw const FormatException('SIGN_IN_REQUIRED');
      assetScope = {'_api_origin': setup.apiOrigin, '_business_id': setup.businessId};
    }
    final settings = await _receiptAssets.extractLegacy(assetScope,jsonObject(value));
    return {...snapshot,'context':{...context!,'profile':{...profile!,'config':{...config!,'pos_receipt':settings}}}};
  }

  Future<bool> hasLocalProductTransactions(String productId) async {
    final match = await customSelect(
      r'''
      WITH documents(payload) AS (
        SELECT request FROM local_sales
        UNION ALL SELECT payload FROM held_bills
        UNION ALL SELECT payload FROM discarded_bills
      ), line_paths(path) AS (VALUES ('$.lines'), ('$.voided_lines'))
      SELECT 1 FROM documents, line_paths, json_each(documents.payload, line_paths.path) AS line
      WHERE json_extract(line.value, '$.product_id') = ?1
        OR json_extract(line.value, '$.product.id') = ?1
      LIMIT 1
      ''',
      variables: [Variable.withString(productId)],
    ).getSingleOrNull();
    return match != null;
  }

  Future<Json> saveSnapshot(String profileId, Json snapshot) =>
      _saveSnapshot(profileId, snapshot, updateSettings: true);

  Future<Json> saveProfileReload(
    String profileId,
    ProfileReload scope,
    Json update,
  ) => transaction(() async {
    final cached = await profileSnapshot(profileId);
    if (cached == null) throw const FormatException('SYNC_REQUIRED');
    final previous = jsonObjectFromString(cached.payload);
    final settings = scope == ProfileReload.settings;
    return _saveSnapshot(profileId, {
      ...previous,
      if (settings) 'context': update['context'],
      if (settings) 'tables': update['tables'],
      'catalog': catalogWithProfileScope(
        jsonObject((settings ? previous : update)['catalog'] ?? {}),
        jsonObject(previous['context']),
      ),
    }, updateSettings: settings);
  });

  Future<Json> _saveSnapshot(
    String profileId,
    Json snapshot, {
    required bool updateSettings,
  }) async {
    snapshot = await normalizeReceiptSnapshot(snapshot);
    var cached = snapshot;
    if (updateSettings) {
      final bookingHints = <String, Json>{};
      cached = _withoutBookingTableHints(snapshot, liveHints: bookingHints);
      // Table Plan can display cloud booking hints during this session.
      // Keep them out of the persisted offline snapshot.
      if (bookingHints.isEmpty) {
        _liveBookingTableHints.remove(profileId);
      } else {
        _liveBookingTableHints[profileId] = bookingHints;
      }
      await saveOperatorPermissions(profileId, jsonObject(jsonObject(snapshot["context"])["operator"] ?? const {}));
    }
    await into(profileSnapshots).insertOnConflictUpdate(
      ProfileSnapshotsCompanion.insert(
        profileId: profileId,
        payload: jsonEncode(cached),
        refreshedAt: DateTime.now().toUtc(),
      ),
    );
    return _effectiveProfile(profileId, cached);
  }

  Json _withoutBookingTableHints(
    Json snapshot, {
    Map<String, Json>? liveHints,
  }) {
    final tables = jsonRows(snapshot['tables']);
    var changed = false;
    for (final table in tables) {
      final hadHints =
          table.containsKey('booking') ||
          table.containsKey('booking_arrival_at') ||
          table.containsKey('booking_pax');
      final booking = table.remove('booking');
      final arrival = table.remove('booking_arrival_at');
      final pax = table.remove('booking_pax');
      final hasBooking = booking != null || arrival != null || pax != null;
      final status = table['status'];
      final bookingStatus =
          status == 'booked' ||
          (hasBooking && status == 'occupied' && table['open_sale_id'] == null);
      if (!hadHints && !bookingStatus) continue;
      changed = true;
      if (bookingStatus) table['status'] = 'available';
      if (table['id'] case final String id when hasBooking || bookingStatus) {
        liveHints?[id] = {
          'booking': ?booking,
          'booking_arrival_at': arrival,
          'booking_pax': pax,
          if (bookingStatus) 'status': status,
        };
      }
    }
    return changed ? {...snapshot, 'tables': tables} : snapshot;
  }

  Future<Json> _effectiveProfile(String profileId, Json snapshot) async {
    final hints = _liveBookingTableHints[profileId];
    if (hints != null) {
      snapshot = {
        ...snapshot,
        'tables': [
          for (final table in jsonRows(snapshot['tables']))
            {...table, ...?hints[table['id']]},
        ],
      };
    }
    final store = await storeOperatingState();
    if (store != null) {
      snapshot = await _withStoreActivity(profileId, snapshot, store);
    }
    final tables = jsonRows(snapshot['tables']);
    final ids = [
      for (final table in tables) ...[
        if (table['open_sale_id'] case final String id) id,
        for (final sale in jsonRows(table['pending_sales'])) sale['id'],
        for (final sale in jsonRows(table['submitted_sales'])) sale['id'],
      ],
    ];
    if (ids.isEmpty) return snapshot;
    // A local checkout or void can finish before the cloud table snapshot refreshes.
    final closed = await customSelect(
      '''
      WITH candidates AS (SELECT value FROM json_each(?))
      SELECT id FROM local_sales WHERE profile_id=? AND id IN (SELECT value FROM candidates)
      UNION SELECT bill_id AS id FROM discarded_bills WHERE profile_id=? AND bill_id IN (SELECT value FROM candidates)
    ''',
      variables: [
        Variable.withString(jsonEncode(ids)),
        Variable.withString(profileId),
        Variable.withString(profileId),
      ],
    ).get();
    if (closed.isEmpty) return snapshot;
    final excluded = closed.map((r) => r.read<String>('id')).toSet();
    Json withoutClosedBills(Json table) {
      final pending = jsonRows(table['pending_sales'])
          .where((sale) => !excluded.contains(sale['id']))
          .toList();
      final submitted = jsonRows(table['submitted_sales'])
          .where((sale) => !excluded.contains(sale['id']))
          .toList();
      final nextBill = pending.firstOrNull ?? submitted.firstOrNull;
      final openId = excluded.contains(table['open_sale_id'])
          ? (nextBill?['id'])
          : table['open_sale_id'];
      return {
        ...table,
        if (table.containsKey('pending_sales')) 'pending_sales': pending,
        'submitted_sales': submitted,
        'open_sale_id': openId,
        if (openId == null && table['status'] == 'occupied')
          'status': 'available',
      };
    }
    return {
      ...snapshot,
      'tables': tables.map(withoutClosedBills).toList(),
    };
  }

  /// Keep the checkout directory current across this store's cached profiles.
  Future<void> cacheCustomerChange(String businessId, String id, Json? row) =>
      transaction(() async {
        for (final cached in await select(profileSnapshots).get()) {
          final snapshot = jsonObjectFromString(cached.payload);
          final context = jsonObject(snapshot['context']);
          if ((context['business'] as Map?)?['id'] != businessId) continue;
          final rows = jsonRows(snapshot['customers']).toList();
          final index = rows.indexWhere((item) => item['id'] == id);
          if (index == -1 && row == null) continue;
          if (row == null) {
            rows.removeAt(index);
          } else if (index == -1) {
            rows.add(row);
          } else {
            rows[index] = row;
          }
          final payload = jsonEncode({...snapshot, 'customers': rows});
          await (update(profileSnapshots)
                ..where((item) => item.profileId.equals(cached.profileId)))
              .write(ProfileSnapshotsCompanion(payload: Value(payload)));
        }
      });

  Future<Json> _withStoreActivity(
    String profileId,
    Json snapshot,
    StoreOperatingState store,
  ) async {
    final context = jsonObject(snapshot['context']);
    final activity = await readStoreActivity(store);
    final operating = jsonObject(
      (activity['profiles'] as Map)[profileId] ?? {},
    );
    // Keep open accounting sessions from the journal. The API supplies the
    // effective register configuration, including any staged profile changes.
    final held = operating['profile'] == null
        ? await (select(heldBills)
                ..where((row) => row.profileId.equals(profileId))
                ..orderBy([(row) => OrderingTerm.asc(row.updatedAt)])
                ..limit(1))
              .getSingleOrNull()
        : null;
    final heldQuote = held == null
        ? null
        : jsonObject(jsonDecode(held.payload))['quote_context'] as Map?;
    final profile = jsonObject(
      operating['profile'] ?? heldQuote?['profile'] ?? context['profile'],
    );
    final config = jsonObject(profile['config']);
    final latestConfig = jsonObject(jsonObject(context['profile'])['config']);
    final day = config['working_day_enabled'] == true || latestConfig['working_day_enabled'] == true
        ? activity['working_day']
        : null;
    final shift = operating['cashier_shift'];
    return {
      ...snapshot,
      if (store.epoch.isNotEmpty)
        'tables': [
          for (final table in jsonRows(snapshot['tables']))
            if (table['status'] == 'occupied')
              {
                ...table,
                'status': 'available',
                'open_sale_id': null,
                'pending_sales': <Json>[],
                'submitted_sales': <Json>[],
              }
            else
              table,
        ],
      'context': {
        ...context,
        'business': {
          ...jsonObject(context['business']),
          'timezone': store.timezone,
        },
        'profile': {
          ...jsonObject(context['profile']),
          'config': {
            ...latestConfig,
            'sale_tax_rule': null,
            if (day != null) 'working_day_enabled': true,
            if (shift != null) 'cashier_shift_enabled': true,
          },
        },
        'payment_types':
            context['payment_types'] ??
            operating['payment_types'] ??
            heldQuote?['payment_types'],
        'working_day': day,
        'cashier_shift': shift,
        'store_operations': store.epoch.isNotEmpty,
        'store_authority_pending': store.phase != 'active',
      },
    };
  }

  Future<Json> readStoreActivity(StoreOperatingState store) async {
    final activity = jsonObject(jsonDecode(store.activity));
    if (activity['profiles'] is Map) return activity;
    final setup = (await installation())!;
    return {
      'working_day': activity['working_day'],
      'profiles': {
        if (activity['cashier_shift'] != null)
          setup.profileId: {
            'cashier_shift': activity['cashier_shift'],
            'profile': activity['profile'],
            'payment_types': activity['payment_types'],
          },
      },
    };
  }

  Future<bool> storeHasOpenActivity(StoreOperatingState store) async {
    final activity = await readStoreActivity(store);
    return activity['working_day'] != null ||
        (activity['profiles'] as Map).values.any(
          (profile) => profile['cashier_shift'] != null,
        );
  }

  Future<StoreOperatingState?> storeOperatingState() => (select(
    storeOperatingStates,
  )..where((row) => row.id.equals(1))).getSingleOrNull();

  Future<StoreOperatingEvent?> latestStoreShift(
    String epoch,
    String profileId,
  ) =>
      (select(storeOperatingEvents)
            ..where(
              (row) =>
                  row.epoch.equals(epoch) &
                  row.profileId.equals(profileId) &
                  row.kind.isIn(['open_shift', 'close_shift', 'reopen_shift']),
            )
            ..orderBy([(row) => OrderingTerm.desc(row.sequence)])
            ..limit(1))
          .getSingleOrNull();

  Future<StoreOperatingEvent?> storeShiftOpening(
    String epoch,
    String shiftId,
  ) =>
      (select(storeOperatingEvents)..where(
            (row) =>
                row.epoch.equals(epoch) &
                row.resourceId.equals(shiftId) &
                row.kind.equals('open_shift'),
          ))
          .getSingleOrNull();

  Future<int?> lastPendingWorkingDayOrShiftSequence() async {
    final event = await (select(storeOperatingEvents)
          ..where(
            (row) =>
                row.status.equals('synced').not() &
                row.kind.isIn(_workingDayAndShiftEvents),
          )
          ..orderBy([(row) => OrderingTerm.desc(row.sequence)])
          ..limit(1))
        .getSingleOrNull();
    return event?.sequence;
  }

  Future<StoreOperatingEvent?> nextStoreEvent() =>
      (select(storeOperatingEvents)
            ..where((event) => event.status.equals('synced').not())
            ..orderBy([(event) => OrderingTerm.asc(event.sequence)])
            ..limit(1))
          .getSingleOrNull();

  Stream<StoreOperatingEvent?> watchStoreEventHead() =>
      (select(storeOperatingEvents)
            ..where((event) => event.status.equals('synced').not())
            ..orderBy([(event) => OrderingTerm.asc(event.sequence)])
            ..limit(1))
          .watchSingleOrNull();

  Future<void> prepareStoreClaim(String timezone) =>
      _writeStoreAuthority('', timezone, 'claiming');

  Future<void> startStoreAuthority(String epoch, String timezone) =>
      _writeStoreAuthority(epoch, timezone, 'active');

  Future<void> _writeStoreAuthority(
    String epoch,
    String timezone,
    String phase,
  ) => transaction(() async {
    await into(storeOperatingStates).insertOnConflictUpdate(
      StoreOperatingStatesCompanion.insert(
        // SQLite allocates a new rowid when the integer primary key is omitted.
        id: const Value(1),
        epoch: epoch,
        timezone: timezone,
        phase: Value(phase),
      ),
    );
  });

  Future<void> setStorePhase(String phase) =>
      (update(storeOperatingStates)..where((row) => row.id.equals(1))).write(
        StoreOperatingStatesCompanion(phase: Value(phase)),
      );

  Future<void> releaseStoreAuthority() => transaction(() async {
    final hadAuthority =
        (await storeOperatingState())?.epoch.isNotEmpty == true;
    await delete(storeOperatingStates).go();
    for (final row in await select(profileSnapshots).get()) {
      final cached = jsonObject(jsonDecode(row.payload));
      final context = jsonObject(cached['context'])
        ..remove('store_operations')
        ..remove('store_authority_pending')
        ..remove('store_authority_required');
      if (hadAuthority) {
        context['working_day'] = null;
        context['cashier_shift'] = null;
      }
      await saveSnapshot(row.profileId, {...cached, 'context': context});
    }
  });

  Future<void> appendStoreEvent({
    required StoreOperatingState store,
    required String commandId,
    required String resourceId,
    required String operatorId,
    required String operatorName,
    required String kind,
    required DateTime occurredAt,
    required Json settings,
    required Json payload,
    required Json activity,
    required String profileId,
  }) async {
    final sequence = store.sequence + 1;
    final envelope = jsonEncode({
      'epoch': store.epoch,
      'sequence': sequence,
      'profile_id': profileId,
      'kind': kind,
      'resource_id': resourceId,
      'occurred_at': occurredAt.toUtc().toIso8601String(),
      'settings': settings,
      'payload': payload,
    });
    if (utf8.encode(envelope).length > 1000000) {
      throw const FormatException('CART_LIMIT');
    }
    await into(storeOperatingEvents).insert(
      StoreOperatingEventsCompanion.insert(
        epoch: store.epoch,
        sequence: sequence,
        commandId: commandId,
        resourceId: resourceId,
        operatorId: operatorId,
        operatorName: Value(operatorName),
        profileId: Value(profileId),
        kind: kind,
        envelope: envelope,
        retryAt: DateTime.now().toUtc(),
      ),
    );
    await (update(
      storeOperatingStates,
    )..where((row) => row.id.equals(1))).write(
      StoreOperatingStatesCompanion(
        sequence: Value(sequence),
        activity: Value(jsonEncode(activity)),
      ),
    );
  }

  Future<void> acknowledgeStoreEvent(
    StoreOperatingEvent event,
    Json response,
  ) => transaction(() async {
    if (await _isCurrentPaymentEvent(event)) {
      await saveSettlement(event.resourceId, response);
    }
    await (update(
      storeOperatingEvents,
    )..where((row) => row.commandId.equals(event.commandId))).write(
      StoreOperatingEventsCompanion(
        status: const Value('synced'),
        acknowledgment: Value(jsonEncode(response)),
        lastError: const Value(null),
      ),
    );
  });

  Future<bool> _isCurrentPaymentEvent(StoreOperatingEvent event) async {
    if (!event.createsSale) return false;
    final row = await (select(localSales)..where((r) => r.id.equals(event.resourceId))).getSingleOrNull();
    if (row == null) return false;
    final key = jsonObjectFromString(row.request)['register_command_id'];
    return key == null || key == event.commandId;
  }

  Future<void> failStoreEvent(
    StoreOperatingEvent event,
    PosApiError error,
    DateTime? retryAt,
  ) => transaction(() async {
    await (update(
      storeOperatingEvents,
    )..where((row) => row.commandId.equals(event.commandId))).write(
      StoreOperatingEventsCompanion(
        status: Value(retryAt == null ? 'attention' : 'pending'),
        lastError: Value(error.code),
        attempts: Value(event.attempts + 1),
        retryAt: retryAt == null ? const Value.absent() : Value(retryAt),
      ),
    );
    if (retryAt == null && await _isCurrentPaymentEvent(event)) {
      await (update(
        saleOutbox,
      )..where((row) => row.saleId.equals(event.resourceId))).write(
        SaleOutboxCompanion(
          status: const Value('attention'),
          lastError: Value(error.code),
        ),
      );
    }
  });

  Future<void> retryStoreEvent() => transaction(() async {
    final event = await nextStoreEvent();
    if (event != null) await _requeueStoreEvent(event);
  });

  Future<void> approveStoreRecovery(
    String commandId,
    String ownerId,
    String input,
  ) => transaction(() async {
    final reason = input.trim();
    if (reason.isEmpty || reason.length > 500) {
      throw const FormatException('REASON_REQUIRED');
    }
    final owner = await operatorById(ownerId);
    if (owner == null || owner.role != 'owner' || owner.accessRevoked) {
      throw const FormatException('OWNER_REQUIRED');
    }
    final event = await nextStoreEvent();
    if (event == null ||
        event.commandId != commandId ||
        !event.canApproveRecovery) {
      throw const FormatException('STORE_RECOVERY_CHANGED');
    }
    await _requeueStoreEvent(
      event,
      ownerId: Value(ownerId),
      reason: Value(reason),
    );
  });

  Future<void> retryAsOriginalOperator(String commandId) =>
      transaction(() async {
        final event = await nextStoreEvent();
        if (event == null ||
            event.commandId != commandId ||
            event.recoveryOwnerId == null) {
          return;
        }
        await _requeueStoreEvent(
          event,
          ownerId: const Value(null),
          reason: const Value(null),
        );
      });

  Future<void> _requeueStoreEvent(
    StoreOperatingEvent event, {
    Value<String?> ownerId = const Value.absent(),
    Value<String?> reason = const Value.absent(),
  }) async {
    await (update(
      storeOperatingEvents,
    )..where((row) => row.commandId.equals(event.commandId))).write(
      StoreOperatingEventsCompanion(
        status: const Value('pending'),
        retryAt: Value(DateTime.now().toUtc()),
        lastError: const Value(null),
        recoveryOwnerId: ownerId,
        recoveryReason: reason,
      ),
    );
    if (await _isCurrentPaymentEvent(event)) {
      await (update(
        saleOutbox,
      )..where((row) => row.saleId.equals(event.resourceId))).write(
        const SaleOutboxCompanion(
          status: Value('pending'),
          lastError: Value(null),
        ),
      );
    }
  }

  Future<RegisterOperator?> operatorById(String id) => (select(
    registerOperators,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  Future<void> revokeOperatorAccess(String id, {String? profileId}) =>
      transaction(() async {
        final primary = (await installation())?.profileId;
        final profile = profileId ?? primary;
        final isPrimary = profile == primary;
        if (isPrimary) {
          await (update(
            registerOperators,
          )..where((row) => row.id.equals(id))).write(
            const RegisterOperatorsCompanion(accessRevoked: Value(true)),
          );
        }
        final devices = selectOnly(storeDevices)
          ..addColumns([storeDevices.id])
          ..where(_matchesProfile(storeDevices.profileId, profile, isPrimary));
        await (delete(storeStaffGrants)..where(
              (row) =>
                  row.operatorId.equals(id) & row.deviceId.isInQuery(devices),
            ))
            .go();
      });

  Expression<bool> _matchesProfile(
    GeneratedColumn<String> column,
    String? profileId,
    bool includeLegacy,
  ) =>
      (profileId == null ? const Constant(false) : column.equals(profileId)) |
      (includeLegacy ? column.isNull() : const Constant(false));

  Future<List<RegisterOperator>> operators() => (select(
    registerOperators,
  )..orderBy([(row) => OrderingTerm.asc(row.displayName)])).get();

  Future<void> updateOperatorDisplayName(String id, String name) async {
    await (update(registerOperators)..where((row) => row.id.equals(id)))
        .write(RegisterOperatorsCompanion(displayName: Value(name)));
  }

  Future<void> updateOperatorRole(String id, String role) async {
    await (update(registerOperators)..where((row) => row.id.equals(id)))
        .write(RegisterOperatorsCompanion(role: Value(role)));
  }

  Future<void> queueSale({
    required String id,
    required String profileId,
    required String operatorId,
    required int total,
    required String currency,
    required Json request,
    bool allowOccupiedTable = false,
    int? heldRevision,
    DateTime? createdAt,
  }) => transaction(() async {
    final tableId = jsonObject(request['draft'])['table_id'] as String?;
    if (!allowOccupiedTable) {
      await assertTableAvailable(profileId, tableId, exceptBill: id);
    }
    if (heldRevision != null) {
      await _removeHeldBill(id, profileId, heldRevision);
    }
    await _insertQueuedSale(
      LocalSalesCompanion.insert(
        id: id,
        profileId: profileId,
        operatorId: operatorId,
        total: total,
        currency: currency,
        createdAt: (createdAt ?? DateTime.now()).toUtc(),
        request: jsonEncode(request),
      ),
    );
  });

  Future<void> queueReversal({
    required String id,
    required LocalSale original,
    required String operatorId,
    required DateTime createdAt,
    required Json request,
  }) => transaction(() async {
    await _insertQueuedSale(
      LocalSalesCompanion.insert(
        id: id,
        profileId: original.profileId,
        operatorId: operatorId,
        total: -original.total,
        currency: original.currency,
        createdAt: createdAt.toUtc(),
        request: jsonEncode(request),
        reversesSaleId: Value(original.id),
      ),
    );
  });

  Future<void> _insertQueuedSale(LocalSalesCompanion sale) async {
    await into(localSales).insert(sale);
    await into(saleOutbox).insert(
      SaleOutboxCompanion.insert(
        saleId: sale.id.value,
        retryAt: DateTime.now().toUtc(),
      ),
    );
  }

  Future<LocalSale?> originalSale(String profile, String id) =>
      (select(localSales)
            ..where((row) => row.profileId.equals(profile) & row.id.equals(id)))
          .getSingleOrNull();

  Future<bool> hasReversal(String originalId) async =>
      await (select(localSales)
            ..where((row) => row.reversesSaleId.equals(originalId)))
          .getSingleOrNull() !=
      null;

  Future<void> _createPaidCorrectionArchive() => customStatement('''
    CREATE TABLE IF NOT EXISTS paid_correction_archive (
      sale_id TEXT NOT NULL, paid_revision INTEGER NOT NULL,
      operator_id TEXT NOT NULL, reason TEXT NOT NULL, reopened_at TEXT NOT NULL,
      original_checkout TEXT NOT NULL, PRIMARY KEY (sale_id, paid_revision))
  ''');

  Future<void> saveReopenedOrder({
    required String profileId, required Json payload, required LocalSale? original,
    required String actorId, required String reason, required int paidRevision,
    bool storeCheckout = false,
  }) => transaction(() async {
    final id = payload['id'] as String;
    if (original != null) {
      final current = await originalSale(profileId, original.id);
      if (current == null || current.settlement != original.settlement ||
          await hasReversal(original.id)) {
        throw const FormatException('BILL_CHANGED');
      }
      await customStatement('INSERT INTO paid_correction_archive VALUES (?,?,?,?,?,?)',
          [id, paidRevision, actorId, reason, DateTime.now().toUtc().toIso8601String(),
           jsonEncode(original.toJson())]);
      final released = await (delete(saleOutbox)..where((row) =>
          row.saleId.equals(original.id) & (storeCheckout ? row.status.isIn(['synced','pending']) : row.status.equals('synced')))).go();
      if (released != 1) throw const FormatException('SYNC_REQUIRED');
      await (delete(localSales)..where((row) => row.id.equals(original.id))).go();
    }
    await holdBill(id: id, profileId: profileId, payload: payload,
        tableId: payload['table_id'] as String?, workingDayId: payload['working_day_id'] as String?,
        allowOccupiedTable: true);
  });

  Future<StoreOperatingEvent?> checkoutEvent(String id) =>
      (select(storeOperatingEvents)..where(
            (row) => row.resourceId.equals(id) & row.kind.equals('checkout'),
          )..orderBy([(r) => OrderingTerm.desc(r.sequence)])..limit(1))
          .getSingleOrNull();

  Future<List<String>> pendingShiftBillIds(String profileId) async {
    final rows = await customSelect('SELECT id FROM held_bills WHERE profile_id=?',
        variables: [Variable(profileId)]).get();
    return rows.map((row) => row.read<String>('id')).toList();
  }

  Stream<List<HeldBill>> watchHeldBills({String? profileId}) {
    final query = select(heldBills)
      ..orderBy([(row) => OrderingTerm.desc(row.updatedAt)]);
    if (profileId != null) {
      query.where((row) => row.profileId.equals(profileId));
    }
    return query.watch();
  }

  Future<HeldBill?> heldBill(String profileId, String id) =>
      (select(heldBills)..where(
            (row) => row.profileId.equals(profileId) & row.id.equals(id),
          ))
          .getSingleOrNull();

  Future<List<HeldBill>> pendingBillsById(String profileId, Set<String> ids) =>
      (select(heldBills)..where((row) => row.profileId.equals(profileId) & row.id.isIn(ids))).get();

  Future<bool> hasFinishedBill(String profileId, String id) async {
    if (await originalSale(profileId, id) != null) return true;
    final discarded = select(discardedBills)
      ..where((row) => row.profileId.equals(profileId) & row.billId.equals(id))
      ..limit(1);
    return await discarded.getSingleOrNull() != null;
  }

  Future<int> nextHeldSplitIndex(String profileId, String rootId) async {
    final row = await customSelect(
      r"SELECT COALESCE(MAX(json_extract(payload,'$.split_index')), 0) + 1 AS next_index "
      r"FROM held_bills WHERE profile_id=? AND json_extract(payload,'$.split_root_id')=?",
      variables: [Variable.withString(profileId), Variable.withString(rootId)],
      readsFrom: {heldBills},
    ).getSingle();
    return row.read<int>('next_index');
  }

  Future<void> updateHeldSplitManifest(HeldBill root, List<Json> manifest) async {
    // The original bill's contents and revision are unchanged by splitting a sibling.
    final changed = await (update(heldBills)..where(
      (row) => row.profileId.equals(root.profileId) &
          row.id.equals(root.id) & row.revision.equals(root.revision),
    )).write(HeldBillsCompanion(payload: Value(jsonEncode({
      ...jsonObject(jsonDecode(root.payload)),
      'split_manifest': manifest,
    }))));
    if (changed != 1) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Reload the held bill.');
    }
  }

  Future<RegisterCartDraft?> cartDraft(String operatorId, String profileId) =>
      (select(registerCartDrafts)..where(
            (row) =>
                row.operatorId.equals(operatorId) &
                row.profileId.equals(profileId),
          ))
          .getSingleOrNull();

  Future<bool> hasLocalDrafts() async =>
      (await (select(registerCartDrafts)..limit(1)).get()).isNotEmpty ||
      (await (select(parkedTableDrafts)..limit(1)).get()).isNotEmpty;

  Future<void> clearLocalCartDrafts() => transaction(() async {
    await delete(registerCartDrafts).go();
    await delete(parkedTableDrafts).go();
  });

  Future<void> saveCartDraft({
    required String operatorId,
    required String profileId,
    required String? billId,
    required String payload,
  }) => into(registerCartDrafts).insertOnConflictUpdate(
    RegisterCartDraftsCompanion.insert(
      operatorId: operatorId,
      profileId: profileId,
      billId: Value(billId),
      payload: payload,
    ),
  );

  Future<RegisterCartDraft> cartDraftForHandoff(
    String fromOperatorId,
    String toOperatorId,
    String profileId,
  ) async {
    final current = await cartDraft(fromOperatorId, profileId);
    if (current == null) throw const FormatException('CART_SAVE_FAILED');
    if (await tillCommand(toOperatorId) != null) {
      throw const FormatException('STORE_COMMAND_PENDING');
    }
    final other = await cartDraft(toOperatorId, profileId);
    if (other != null &&
        (other.billId != current.billId || other.payload != current.payload)) {
      throw const FormatException('SWITCH_USER_DRAFT_CONFLICT');
    }
    return current;
  }

  Future<void> handOffCartDraft(
    String fromOperatorId,
    String toOperatorId,
    String profileId,
  ) => transaction(() async {
    final current = await cartDraftForHandoff(
      fromOperatorId,
      toOperatorId,
      profileId,
    );
    await saveCartDraft(
      operatorId: toOperatorId,
      profileId: profileId,
      billId: current.billId,
      payload: current.payload,
    );
    await removeCartDraft(fromOperatorId, profileId);
  });

  Future<void> removeCartDraft(
    String operatorId,
    String profileId, {
    String? billId,
  }) =>
      (delete(registerCartDrafts)..where((row) {
            final owner =
                row.operatorId.equals(operatorId) &
                row.profileId.equals(profileId);
            return billId == null ? owner : owner & row.billId.equals(billId);
          }))
          .go();

  Future<List<String>> parkedTableIds(
    String operatorId,
    String profileId,
  ) async {
    final rows =
        await (select(parkedTableDrafts)..where(
              (row) =>
                  row.operatorId.equals(operatorId) &
                  row.profileId.equals(profileId),
            ))
            .get();
    return [for (final row in rows) row.tableId];
  }

  Future<void> parkTableDraft(
    String operatorId,
    String profileId,
    String tableId,
  ) => transaction(() async {
    final draft = await cartDraft(operatorId, profileId);
    if (draft == null ||
        draft.billId != null ||
        jsonObject(jsonDecode(draft.payload))['table_id'] != tableId) {
      throw const FormatException('CART_SAVE_FAILED');
    }
    await into(parkedTableDrafts).insert(
      ParkedTableDraftsCompanion.insert(
        operatorId: operatorId,
        profileId: profileId,
        tableId: tableId,
        payload: draft.payload,
      ),
    );
    await removeCartDraft(operatorId, profileId);
  });

  Future<void> restoreTableDraft(
    String operatorId,
    String profileId,
    String tableId,
  ) => transaction(() async {
    final current = await cartDraft(operatorId, profileId);
    if (current != null &&
        (current.billId != null ||
            jsonRows(jsonObject(jsonDecode(current.payload))['lines'])
                .isNotEmpty)) {
      throw const FormatException('CART_SAVE_FAILED');
    }
    final query = select(parkedTableDrafts)
      ..where(
        (row) =>
            row.operatorId.equals(operatorId) &
            row.profileId.equals(profileId) &
            row.tableId.equals(tableId),
      );
    final draft = await query.getSingleOrNull();
    if (draft == null) throw const FormatException('CART_SAVE_FAILED');
    await saveCartDraft(
      operatorId: operatorId,
      profileId: profileId,
      billId: null,
      payload: draft.payload,
    );
    await (delete(parkedTableDrafts)..where(
          (row) =>
              row.operatorId.equals(operatorId) &
              row.profileId.equals(profileId) &
              row.tableId.equals(tableId),
        ))
        .go();
  });

  Future<RegisterCommand?> savedCommand(String id) => (select(
    registerCommands,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  Future<StoreNetworkSetting?> networkSettings() => (select(
    storeNetworkSettings,
  )..where((row) => row.id.equals(1))).getSingleOrNull();

  Future<TillCommand?> tillCommand(String operatorId) => (select(
    tillCommands,
  )..where((row) => row.operatorId.equals(operatorId))).getSingleOrNull();

  Future<bool> hasPendingCloudShift() async =>
      await (select(tillCommands)
            ..where((row) => row.action.equals('cloud_shift'))
            ..limit(1))
          .getSingleOrNull() !=
      null;

  Future<bool> hasPendingOnlineSale() async =>
      await (select(tillCommands)
            ..where((row) => row.action.equals('cloud_sale'))
            ..limit(1))
          .getSingleOrNull() != null;

  Future<void> removeTillCommand(String commandId) => (delete(
    tillCommands,
  )..where((row) => row.commandId.equals(commandId))).go();

  Future<void> acknowledgeTillCommand(
    TillCommand command, {
    required bool consumeCart,
    String? billId,
    String? nextTableId,
    ({String id, int revision})? reopenedBill,
    HeldBill? mergedBill,
    List<HeldBill> requestedBills = const [],
  }) => transaction(() async {
    final removed = await (delete(
      tillCommands,
    )..where((row) => row.commandId.equals(command.commandId))).go();
    if (removed == 0) return;
    final setup = await installation();
    if (setup != null) {
      if (requestedBills.isNotEmpty) {
        await refreshRequestedCartDraft(command.operatorId, setup.profileId, requestedBills);
      }
      if (!consumeCart) return;
      await finishCartCommand(
        command.operatorId,
        setup.profileId,
        billId: billId,
        nextTableId: nextTableId,
        reopenedBill: reopenedBill,
        mergedBill: mergedBill,
      );
    }
  });

  Future<void> finishCartCommand(
    String operatorId,
    String profileId, {
    String? billId,
    String? nextTableId,
    ({String id, int revision})? reopenedBill,
    HeldBill? mergedBill,
  }) async {
    if (reopenedBill != null) {
      await customUpdate(
        r'''
        UPDATE register_cart_drafts
        SET payload=json_set(payload, '$.bill_revision', ?)
        WHERE operator_id=? AND profile_id=? AND bill_id=?
          AND json_extract(payload, '$.bill_revision')=?
        ''',
        variables: [
          Variable.withInt(reopenedBill.revision),
          Variable.withString(operatorId),
          Variable.withString(profileId),
          Variable.withString(reopenedBill.id),
          Variable.withInt(reopenedBill.revision - 1),
        ],
        updates: {registerCartDrafts},
      );
    } else if (mergedBill != null) {
      await saveCartDraft(
        operatorId: operatorId,
        profileId: profileId,
        billId: mergedBill.id,
        payload: jsonEncode({
          ...jsonObjectFromString(mergedBill.payload),
          'bill_revision': mergedBill.revision,
          'table_id': mergedBill.tableId,
        }),
      );
    } else if (nextTableId == null) {
      await removeCartDraft(operatorId, profileId, billId: billId);
    } else {
      await saveCartDraft(
        operatorId: operatorId,
        profileId: profileId,
        billId: null,
        payload: jsonEncode({
          'table_id': nextTableId,
          'additional_table_bill': true,
        }),
      );
    }
  }

  Future<void> refreshRequestedCartDraft(
    String operatorId, String profileId, List<HeldBill> bills,
  ) async {
    final draft = await cartDraft(operatorId, profileId);
    if (draft == null || draft.billId == null) return;
    final bill = bills.where((bill) => bill.id == draft.billId).firstOrNull;
    if (bill == null) return;
    final payload = jsonObjectFromString(draft.payload);
    if (payload['bill_revision'] != bill.revision - 1) return;
    await saveCartDraft(
      operatorId: operatorId, profileId: profileId, billId: bill.id,
      payload: jsonEncode({
        ...payload,
        'bill_revision': bill.revision,
        'quote_context': jsonObjectFromString(bill.payload)['quote_context'],
      }),
    );
  }

  Future<void> recordReceiptPrint(
    String saleId,
    String operatorId,
    int copies,
  ) => into(receiptPrints).insert(
    ReceiptPrintsCompanion.insert(
      saleId: saleId,
      operatorId: operatorId,
      copies: copies,
      sentAt: DateTime.now().toUtc(),
    ),
  );

  Future<({StoreStaffGrant grant, String? profileId, String deviceName})?> storeStaff(
    String credentialHash,
  ) async {
    final row =
        await (select(storeStaffGrants).join([
              innerJoin(
                storeDevices,
                storeDevices.id.equalsExp(storeStaffGrants.deviceId),
              ),
            ])..where(
              storeStaffGrants.credentialHash.equals(credentialHash) &
                  storeDevices.revokedAt.isNull(),
            ))
            .getSingleOrNull();

    return row == null
        ? null
        : (
            grant: row.readTable(storeStaffGrants),
            deviceName: row.readTable(storeDevices).name,
            profileId: row.readTable(storeDevices).profileId,
          );
  }

  Future<void> holdBill({
    required String id,
    required String profileId,
    required Json payload,
    String? tableId,
    String? workingDayId,
    int? revision,
    bool allowOccupiedTable = false,
  }) => transaction(() async {
    if (!allowOccupiedTable) {
      await assertTableAvailable(profileId, tableId, exceptBill: id);
    }
    final now = DateTime.now().toUtc();
    if (revision == null) {
      await into(heldBills).insert(
        HeldBillsCompanion.insert(
          id: id,
          profileId: profileId,
          tableId: Value(tableId),
          workingDayId: Value(workingDayId),
          payload: jsonEncode(payload),
          updatedAt: now,
        ),
      );
      return;
    }
    final changed =
        await (update(heldBills)..where(
              (row) =>
                  row.id.equals(id) &
                  row.profileId.equals(profileId) &
                  row.revision.equals(revision),
            ))
            .write(
              HeldBillsCompanion(
                tableId: Value(tableId),
                workingDayId: Value(workingDayId),
                payload: Value(jsonEncode(payload)),
                updatedAt: Value(now),
                revision: Value(revision + 1),
              ),
            );
    if (changed != 1) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Reload the held bill.');
    }
  });

  Future<void> assertTableAvailable(
    String profileId,
    String? tableId, {
    String? exceptBill,
  }) async {
    if (tableId == null) return;
    final query = select(heldBills)
      ..where((row) => row.profileId.equals(profileId) & row.tableId.equals(tableId))
      ..limit(1);
    if (exceptBill != null) query.where((row) => row.id.equals(exceptBill).not());
    final other = await query.getSingleOrNull();
    if (other != null) {
      throw const PosApiError(
        409,
        'TABLE_OCCUPIED',
        'The table has a held bill.',
      );
    }
  }

  Future<void> discardHeldBill(String id, String profileId, int revision) =>
      _removeHeldBill(id, profileId, revision);

  Future<void> recordDiscardedBill({
    required String commandId,
    required HeldBill bill,
    required String operatorName,
    required DateTime time,
    required Json operating,
    Json? payload,
  }) => transaction(() async {
    await _removeHeldBill(bill.id, bill.profileId, bill.revision);
    await into(discardedBills).insert(
      DiscardedBillsCompanion.insert(
        id: commandId,
        billId: bill.id,
        profileId: bill.profileId,
        shiftId: Value(operating['shift_id'] as String?),
        workingDayId: Value(operating['working_day_id'] as String?),
        businessDate: operating['business_date'] as String,
        operatorName: operatorName,
        payload: payload == null ? bill.payload : jsonEncode(payload),
        discardedAt: time.toUtc(),
      ),
    );
  });

  Future<void> _removeHeldBill(
    String id,
    String profileId,
    int revision,
  ) async {
    final changed =
        await (delete(heldBills)..where(
              (row) =>
                  row.id.equals(id) &
                  row.profileId.equals(profileId) &
                  row.revision.equals(revision),
            ))
            .go();
    if (changed != 1) {
      throw const PosApiError(409, 'BILL_CHANGED', 'Reload the held bill.');
    }
  }

  Future<void> queueSubmittedOrder({
    required String commandId,
    required String saleId,
    required String profileId,
    required String operatorId,
    required Json payload,
    bool cancel = false,
  }) => into(submittedOrderJobs).insert(
    SubmittedOrderJobsCompanion.insert(
      commandId: commandId,
      saleId: saleId,
      profileId: profileId,
      operatorId: operatorId,
      cancel: cancel,
      payload: jsonEncode(payload),
      retryAt: DateTime.now().toUtc(),
    ),
  );

  Future<SubmittedOrderJob?> nextSubmittedOrder() {
    final prior = alias(submittedOrderJobs, 'prior_order');
    return (select(submittedOrderJobs)
            ..where((row) => row.status.equals('pending') &
                notExistsQuery(select(prior)..where((p) =>
                    p.saleId.equalsExp(row.saleId) &
                    p.sequence.isSmallerThan(row.sequence) &
                    p.status.equals('attention') &
                    p.lastError.isIn(billSyncConflictCodes))))
            ..orderBy([(row) => OrderingTerm.asc(row.sequence)])
            ..limit(1))
          .getSingleOrNull();
  }

  Future<bool> hasFailedOrderUpdate(String saleId, {int? before}) async {
    final query = select(submittedOrderJobs)
      ..where((row) => row.saleId.equals(saleId) & row.status.equals('attention'))
      ..limit(1);
    if (before != null) query.where((row) => row.sequence.isSmallerThanValue(before));
    return await query.getSingleOrNull() != null;
  }

  Future<bool> submittedOrderPrecedesSale(
    SubmittedOrderJob submitted,
    SaleOutboxData paid,
  ) async {
    // Both enqueues and their command log entry commit in the same transaction.
    // Payments saved by older versions already precede the new order queue.
    final row = await customSelect(
      r'''SELECT COALESCE((
        SELECT ordered.rowid < settled.rowid
        FROM register_commands ordered, register_commands settled, local_sales sale
        WHERE ordered.id=? AND sale.id=?
          AND settled.id=json_extract(sale.request, '$.register_command_id')
      ), 0) AS first''',
      variables: [
        // Split-and-request jobs belong to the split's atomic register command.
        Variable(jsonObjectFromString(submitted.payload)['register_command_id'] as String?
            ?? submitted.commandId),
        Variable(paid.saleId),
      ],
      readsFrom: {registerCommands, localSales},
    ).getSingle();
    return row.read<int>('first') == 1;
  }

  Future<void> acknowledgeSubmittedOrder(SubmittedOrderJob job) =>
      (delete(submittedOrderJobs)..where(
            (row) =>
                row.saleId.equals(job.saleId) &
                row.profileId.equals(job.profileId) &
                row.sequence.isSmallerOrEqualValue(job.sequence),
          ))
          .go();

  Future<void> failSubmittedOrder(
    SubmittedOrderJob job,
    PosApiError error,
    DateTime? retryAt,
  ) =>
      (update(
        submittedOrderJobs,
      )..where((row) => row.sequence.equals(job.sequence))).write(
        SubmittedOrderJobsCompanion(
          status: Value(retryAt == null ? 'attention' : 'pending'),
          attempts: Value(job.attempts + 1),
          retryAt: retryAt == null ? const Value.absent() : Value(retryAt),
          lastError: Value(error.code),
        ),
      );

  Future<SaleOutboxData?> nextJob() =>
      (select(saleOutbox)
            ..where((row) => row.status.equals('pending') &
                notExistsQuery(select(submittedOrderJobs)..where((p) =>
                    p.saleId.equalsExp(row.saleId) &
                    p.status.equals('attention') &
                    p.lastError.isIn(billSyncConflictCodes))))
            ..orderBy([(row) => OrderingTerm.asc(row.sequence)])
            ..limit(1))
          .getSingleOrNull();

  Future<LocalSale> sale(String id) =>
      (select(localSales)..where((row) => row.id.equals(id))).getSingle();

  Future<bool> hasUnsyncedSales(
    String profile,
    String contextKey,
    String id,
  ) async {
    final jobs = await pendingBillJobs(profile).get();
    return jobs.any((job) => job[contextKey] == id);
  }

  Future<bool> hasHeldBillsOnDay(String dayId, {String? profileId}) async {
    final found =
        await (select(heldBills)
              ..where(
                (bill) =>
                    bill.workingDayId.equals(dayId) &
                    (profileId == null
                        ? const Constant(true)
                        : bill.profileId.equals(profileId)),
              )
              ..limit(1))
            .getSingleOrNull();
    return found != null;
  }

  Future<bool> hasUnsentSales() async =>
      await (select(saleOutbox)
                ..where((row) => row.status.equals('synced').not())
                ..limit(1))
              .getSingleOrNull() !=
          null ||
      await (select(submittedOrderJobs)..limit(1)).getSingleOrNull() != null;

  Stream<List<(LocalSale, SaleOutboxData)>> watchSales({String? profileId}) {
    final query =
        select(localSales).join([
          innerJoin(saleOutbox, saleOutbox.saleId.equalsExp(localSales.id)),
        ])..orderBy([
          OrderingTerm.desc(localSales.createdAt),
          OrderingTerm.desc(saleOutbox.sequence),
        ]);
    if (profileId != null) query.where(localSales.profileId.equals(profileId));
    return query.watch().map(
      (rows) => rows
          .map((row) => (row.readTable(localSales), row.readTable(saleOutbox)))
          .toList(),
    );
  }

  Stream<RegisterHistory> watchSalesHistory(
    RegisterHistoryScope scope, {
    HistorySelection? selection,
  }) => customSelect(
    'SELECT 1',
    readsFrom: {
      localSales,
      saleOutbox,
      heldBills,
      discardedBills,
      submittedOrderJobs,
      storeOperatingEvents,
    },
  ).watch().asyncMap((_) => salesHistory(scope, selection: selection));

  Future<RegisterHistory> salesHistory(
    RegisterHistoryScope scope, {
    HistorySelection? selection,
  }) => transaction(() async {
    final inProfile = localSales.profileId.equals(scope.profileId);
    final field = scope.period.operatingField;
    final quotedPeriod = localSales.request.jsonExtract<String>(
      '\$.draft.expected_context.$field',
    );
    final businessDate = coalesce([
      localSales.request.jsonExtract<String>(r'$.receipt.business_date'),
      localSales.request.jsonExtract<String>(
        r'$.draft.expected_context.business_date',
      ),
      localSales.settlement.jsonExtract<String>(r'$.business_date'),
    ]);
    final dates = selection?.dates;
    Expression<bool> inPeriod = selection != null
        ? (dates == null
              ? const Constant(true)
              : businessDate.isBetweenValues(dates.from, dates.to))
        : quotedPeriod.equals(scope.id) |
              (quotedPeriod.isNull() &
                  localSales.settlement
                      .jsonExtract<String>('\$.$field')
                      .equals(scope.id));
    final cached = selection?.shift != null || selection?.day != null
        ? await readSnapshot(scope.profileId)
        : null;
    final context = cached?['context'] as Map?;
    Expression<bool> periodMatches(
      Expression<String> id,
      Expression<String> number,
      String term,
      String section,
    ) {
      final period = context?[section] as Map?;
      final currentNumber = period?['document_number']
          ?.toString()
          .toLowerCase();
      return id.lower().contains(term.toLowerCase()) |
          number.lower().contains(term.toLowerCase()) |
          (currentNumber?.contains(term.toLowerCase()) == true &&
                  period?['id'] is String
              ? id.equals(period!['id'] as String)
              : const Constant(false));
    }

    for (final (field, section, term) in [
      ('shift', 'cashier_shift', selection?.shift),
      ('working_day', 'working_day', selection?.day),
    ]) {
      if (term == null) continue;
      final id = coalesce([
        localSales.request.jsonExtract<String>('\$.receipt.${field}_id'),
        localSales.request.jsonExtract<String>(
          '\$.draft.expected_context.${field}_id',
        ),
        localSales.settlement.jsonExtract<String>('\$.${field}_id'),
      ]);
      inPeriod =
          inPeriod &
          periodMatches(
            id,
            localSales.request.jsonExtract<String>(
              '\$.receipt.${field}_number',
            ),
            term,
            section,
          );
    }
    final current = select(localSales).join([
      innerJoin(saleOutbox, saleOutbox.saleId.equalsExp(localSales.id)),
    ])..where(inProfile & inPeriod);
    final rows = await current.get();
    final originals = selectOnly(localSales)
      ..addColumns([localSales.id])
      ..where(inProfile & inPeriod);
    final reversals =
        selectOnly(localSales).join([
            innerJoin(
              saleOutbox,
              saleOutbox.saleId.equalsExp(localSales.id),
              useColumns: false,
            ),
          ])
          ..addColumns([localSales.reversesSaleId, saleOutbox.status])
          ..where(inProfile & localSales.reversesSaleId.isInQuery(originals));
    final links = await reversals.get();
    // An unfinished server draft is part of a local checkout, even if the
    // checkout belongs to a previous period. It isn't a submitted order.
    final draftId = saleOutbox.serverDraft.jsonExtract<String>(r'$.id');
    final drafts =
        selectOnly(saleOutbox).join([
            innerJoin(
              localSales,
              localSales.id.equalsExp(saleOutbox.saleId),
              useColumns: false,
            ),
          ])
          ..addColumns([draftId])
          ..where(
            inProfile &
                saleOutbox.status.equals('synced').not() &
                draftId.isNotNull(),
          );
    final draftRows = await drafts.get();
    final held = scope.period == RegisterHistoryPeriod.archive
        ? const <HeldBill>[]
        : await (select(
            heldBills,
          )..where((row) => row.profileId.equals(scope.profileId))).get();
    final discarded =
        await (select(discardedBills)..where((row) {
              final field = switch (scope.period) {
                RegisterHistoryPeriod.shift => row.shiftId,
                RegisterHistoryPeriod.workingDay => row.workingDayId,
                RegisterHistoryPeriod.businessDate ||
                RegisterHistoryPeriod.archive => row.businessDate,
              };
              Expression<bool> matches = selection == null
                  ? field.equals(scope.id)
                  : dates == null
                  ? const Constant(true)
                  : row.businessDate.isBetweenValues(dates.from, dates.to);
              if (selection?.shift case final term?) {
                matches =
                    matches &
                    periodMatches(
                      row.shiftId,
                      row.payload.jsonExtract<String>(r'$.shift_number'),
                      term,
                      'cashier_shift',
                    );
              }
              if (selection?.day case final term?) {
                matches =
                    matches &
                    periodMatches(
                      row.workingDayId,
                      row.payload.jsonExtract<String>(r'$.working_day_number'),
                      term,
                      'working_day',
                    );
              }
              return row.profileId.equals(scope.profileId) & matches;
            }))
            .get();
    final orderJobs =
        await (select(submittedOrderJobs)
              ..where((row) => row.profileId.equals(scope.profileId))
              ..orderBy([(row) => OrderingTerm.asc(row.sequence)]))
            .get();
    final orderEvents =
        await (select(storeOperatingEvents)
              ..where(
                (row) =>
                    row.profileId.equals(scope.profileId) &
                    row.kind.isIn([
                      'submit_sale',
                      'cancel_sale',
                      'split_bill',
                      'reopen_sale',
                    ]) &
                    row.status.equals('synced').not(),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.sequence)]))
            .get();
    return RegisterHistory(
      sales: [
        for (final row in rows)
          (row.readTable(localSales), row.readTable(saleOutbox)),
      ],
      held: held,
      discarded: discarded,
      reversalStatuses: {
        for (final row in links)
          row.read(localSales.reversesSaleId)!: row.read(saleOutbox.status)!,
      },
      knownServerDraftIds: {for (final row in draftRows) row.read(draftId)!},
      orderSyncStatuses: {
        for (final row in orderEvents) row.resourceId: row.status,
        for (final row in orderJobs) row.saleId: row.status,
      },
    );
  });

  Future<void> saveServerDraft(String saleId, Json draft) =>
      (update(saleOutbox)..where((row) => row.saleId.equals(saleId))).write(
        SaleOutboxCompanion(serverDraft: Value(jsonEncode(draft))),
      );

  Future<void> saveSettlement(String saleId, Json settlement) =>
      transaction(() async {
        await (update(localSales)..where((row) => row.id.equals(saleId))).write(
          LocalSalesCompanion(settlement: Value(jsonEncode(settlement))),
        );
        await (update(
          saleOutbox,
        )..where((row) => row.saleId.equals(saleId))).write(
          const SaleOutboxCompanion(
            status: Value('synced'),
            lastError: Value(null),
          ),
        );
      });

  Future<void> recordSyncFailure(
    SaleOutboxData job,
    PosApiError error,
    DateTime? retryAt,
  ) => (update(saleOutbox)..where((row) => row.sequence.equals(job.sequence)))
      .write(
        SaleOutboxCompanion(
          status: Value(retryAt == null ? 'attention' : 'pending'),
          attempts: Value(job.attempts + 1),
          retryAt: retryAt == null ? const Value.absent() : Value(retryAt),
          lastError: Value(error.code),
        ),
      );

  Future<void> retryAfterSignIn(
    String operatorId, {
    String? profileId,
  }) => transaction(() async {
    final primary = (await installation())?.profileId;
    final profile = profileId ?? primary;
    final head = await nextStoreEvent();
    if (head != null &&
        head.status == 'attention' &&
        head.recoveryOwnerId != null) {
      if (head.operatorId == operatorId &&
          (head.profileId ?? primary) == profile &&
          (head.needsSignIn || head.lastError == 'STORE_OPERATOR_UNKNOWN')) {
        await _requeueStoreEvent(
          head,
          ownerId: const Value(null),
          reason: const Value(null),
        );
      } else if (head.recoveryOwnerId == operatorId &&
          profile == primary &&
          head.needsSignIn) {
        await _requeueStoreEvent(head);
      }
    }
    final now = DateTime.now().toUtc();
    await customUpdate(
      '''UPDATE sale_outbox SET status='pending', retry_at=?, last_error=NULL
        WHERE status='attention' AND last_error IN ('SIGN_IN_REQUIRED','PROFILE_ACCESS_REVOKED')
          AND sale_id IN (SELECT id FROM local_sales WHERE operator_id=? AND profile_id=?)''',
      variables: [
        Variable(now.millisecondsSinceEpoch ~/ 1000),
        Variable(operatorId),
        Variable<String>(profile),
      ],
      updates: {saleOutbox},
    );
    if (profile != null) {
      await (update(submittedOrderJobs)..where(
            (row) =>
                row.operatorId.equals(operatorId) &
                row.profileId.equals(profile) &
                row.status.equals('attention') &
                row.lastError.isIn([
                  'SIGN_IN_REQUIRED',
                  'PROFILE_ACCESS_REVOKED',
                ]),
          ))
          .write(
            SubmittedOrderJobsCompanion(
              status: const Value('pending'),
              retryAt: Value(now),
              lastError: const Value(null),
            ),
          );
    }
    await (update(storeOperatingEvents)..where(
          (row) =>
              row.operatorId.equals(operatorId) &
              _matchesProfile(row.profileId, profile, profile == primary) &
              row.status.equals('attention') &
              row.lastError.isIn([
                'SIGN_IN_REQUIRED',
                'PROFILE_ACCESS_REVOKED',
              ]),
        ))
        .write(
          StoreOperatingEventsCompanion(
            status: const Value('pending'),
            retryAt: Value(now),
            lastError: const Value(null),
          ),
        );
  });
}

DateTime heldBillOpenedAt(Json sale, DateTime savedAt) {
  final createdAt = DateTime.tryParse(sale['created_at']?.toString() ?? '');
  if (createdAt != null) return createdAt;

  var openedAt = savedAt;
  for (final field in ['lines', 'voided_lines']) {
    for (final line in jsonRows(sale[field])) {
      final orderedAt = DateTime.tryParse(line['ordered_at']?.toString() ?? '');
      if (orderedAt != null && orderedAt.isBefore(openedAt)) {
        openedAt = orderedAt;
      }
    }
  }
  return openedAt;
}

class RegisterHistory {
  const RegisterHistory({
    this.sales = const [],
    this.held = const [],
    this.discarded = const [],
    this.reversalStatuses = const {},
    this.knownServerDraftIds = const {},
    this.orderSyncStatuses = const {},
  });

  final List<(LocalSale, SaleOutboxData)> sales;
  final List<HeldBill> held;
  final List<DiscardedBill> discarded;
  final Map<String, String> reversalStatuses;
  final Set<String> knownServerDraftIds;
  final Map<String, String> orderSyncStatuses;

  factory RegisterHistory.fromJson(Json data) => RegisterHistory(
    sales: jsonRows(data['sales'])
        .map(
          (row) => (
            LocalSale.fromJson(jsonObject(row['sale'])),
            SaleOutboxData.fromJson(jsonObject(row['sync'])),
          ),
        )
        .toList(),
    held: jsonRows(data['held']).map(HeldBill.fromJson).toList(),
    discarded: jsonRows(data['discarded']).map(DiscardedBill.fromJson).toList(),
    reversalStatuses: Map<String, String>.from(
      data['reversal_statuses'] as Map,
    ),
    knownServerDraftIds: Set<String>.from(data['server_draft_ids'] as List),
    orderSyncStatuses: Map<String, String>.from(
      data['order_sync_statuses'] as Map? ?? const {},
    ),
  );

  Json toJson() => {
    'sales': [
      for (final (sale, job) in sales)
        {'sale': sale.toJson(), 'sync': job.toJson()},
    ],
    'held': held.map((row) => row.toJson()).toList(),
    'discarded': discarded.map((row) => row.toJson()).toList(),
    'reversal_statuses': reversalStatuses,
    'server_draft_ids': knownServerDraftIds.toList(),
    'order_sync_statuses': orderSyncStatuses,
  };
}

const _workingDayAndShiftEvents = {
  'open_day',
  'close_day',
  'open_shift',
  'close_shift',
  'reopen_shift',
};

extension StoreEventStatus on StoreOperatingEvent {
  bool get isWorkingDayOrShift => _workingDayAndShiftEvents.contains(kind);
  bool get createsSale => kind == 'checkout' || kind == 'reversal';
  bool get needsSignIn =>
      lastError == 'SIGN_IN_REQUIRED' || lastError == 'PROFILE_ACCESS_REVOKED';
  bool get canApproveRecovery =>
      status == 'attention' && needsSignIn && recoveryOwnerId == null;
}
