import 'dart:io';

import 'package:emenu_pos/features/notifications/recent_activity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late RecentActivityStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('recent-activity-test');
    store = RecentActivityStore(directory: () async => directory);
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  RecentActivity activity(int index, {String profileId = 'profile'}) =>
      RecentActivity(
        type: RecentActivityType.submitOrder,
        businessId: 'business',
        profileId: profileId,
        saleId: 'sale-$index',
        saleNumber: '$index',
        table: null,
        operatorId: 'operator',
        operatorName: 'Cashier',
      );

  test('keeps only the newest 50 records in a local file', () async {
    for (var index = 0; index < 52; index++) {
      await store.add(activity(index));
    }

    final records = await store.read(
      businessId: 'business',
      profileId: 'profile',
    );
    expect(records, hasLength(50));
    expect(records.first.saleId, 'sale-51');
    expect(records.last.saleId, 'sale-2');
    expect(
      File('${directory.path}${Platform.pathSeparator}recent-activities.json')
          .existsSync(),
      isTrue,
    );
  });

  test('returns only records for the selected business and profile', () async {
    await store.add(activity(1));
    await store.add(activity(2, profileId: 'another-profile'));

    final records = await store.read(
      businessId: 'business',
      profileId: 'profile',
    );
    expect(records.map((record) => record.saleId), ['sale-1']);
  });

  test('clears only records for the selected business and profile', () async {
    await store.add(activity(1));
    await store.add(activity(2, profileId: 'another-profile'));
    await store.add(
      RecentActivity(
        type: RecentActivityType.submitOrder,
        businessId: 'another-business',
        profileId: 'profile',
        saleId: 'sale-3',
        saleNumber: '3',
        table: null,
        operatorId: 'operator',
        operatorName: 'Cashier',
      ),
    );

    await store.clear(businessId: 'business', profileId: 'profile');

    expect(
      (await store.read(businessId: 'business', profileId: 'profile')),
      isEmpty,
    );
    expect(
      (await store.read(
        businessId: 'business',
        profileId: 'another-profile',
      )).map((record) => record.saleId),
      ['sale-2'],
    );
    expect(
      (await store.read(
        businessId: 'another-business',
        profileId: 'profile',
      )).map((record) => record.saleId),
      ['sale-3'],
    );
  });

  test('shows only the last UUID group for a sale number', () {
    final record = activity(1);
    final uuidRecord = RecentActivity(
      type: record.type,
      businessId: record.businessId,
      profileId: record.profileId,
      saleId: record.saleId,
      saleNumber: '123e4567-e89b-12d3-a456-426614174000',
      table: record.table,
      operatorId: record.operatorId,
      operatorName: record.operatorName,
    );

    expect(uuidRecord.displaySaleNumber, '426614174000');
    expect(record.displaySaleNumber, '1');
  });

  test(
    'classifies first submissions as creates and existing bills as updates',
    () {
      expect(
        RecentActivityType.forOrderSubmission(existingBillId: null),
        RecentActivityType.createOrder,
      );
      expect(
        RecentActivityType.forOrderSubmission(existingBillId: 'bill-id'),
        RecentActivityType.updateOrder,
      );
      expect(
        RecentActivityType.forOrderSubmission(
          existingBillId: 'bill-id',
          requestBill: true,
        ),
        isNull,
      );
    },
  );
}
