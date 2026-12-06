import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../../core/register_directory.dart';

enum RecentActivityType {
  submitOrder,
  createOrder,
  updateOrder,
  requestBill,
  closeBill;

  static RecentActivityType? forOrderSubmission({
    required String? existingBillId,
    bool requestBill = false,
  }) => requestBill
      ? null
      : existingBillId == null
      ? createOrder
      : updateOrder;
}

class RecentActivity {
  static final _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
  );

  RecentActivity({
    String? id,
    required this.type,
    required this.businessId,
    required this.profileId,
    required this.saleId,
    required this.saleNumber,
    required this.table,
    required this.operatorId,
    required this.operatorName,
    DateTime? occurredAt,
  }) : id = id ?? const Uuid().v4(),
       occurredAt = (occurredAt ?? DateTime.now()).toUtc();

  final String id;
  final RecentActivityType type;
  final String businessId;
  final String profileId;
  final String saleId;
  final String saleNumber;
  final String? table;
  final String operatorId;
  final String operatorName;
  final DateTime occurredAt;

  String get displaySaleNumber {
    return _uuidPattern.hasMatch(saleNumber)
        ? saleNumber.split('-').last
        : saleNumber;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type.name,
    'business_id': businessId,
    'profile_id': profileId,
    'sale_id': saleId,
    'sale_number': saleNumber,
    'table': table,
    'operator_id': operatorId,
    'operator_name': operatorName,
    'occurred_at': occurredAt.toIso8601String(),
  };

  factory RecentActivity.fromJson(Object? value) {
    if (value is! Map ||
        value['type'] is! String ||
        value['business_id'] is! String ||
        value['profile_id'] is! String ||
        value['sale_id'] is! String ||
        value['sale_number'] is! String ||
        value['operator_id'] is! String ||
        value['operator_name'] is! String ||
        value['occurred_at'] is! String) {
      throw const FormatException('Invalid recent activity record');
    }
    final type = RecentActivityType.values
        .where((item) => item.name == value['type'])
        .firstOrNull;
    final occurredAt = DateTime.tryParse(value['occurred_at'] as String);
    if (type == null || occurredAt == null) {
      throw const FormatException('Invalid recent activity record');
    }
    return RecentActivity(
      id: value['id'] as String?,
      type: type,
      businessId: value['business_id'] as String,
      profileId: value['profile_id'] as String,
      saleId: value['sale_id'] as String,
      saleNumber: value['sale_number'] as String,
      table: value['table'] as String?,
      operatorId: value['operator_id'] as String,
      operatorName: value['operator_name'] as String,
      occurredAt: occurredAt,
    );
  }
}

class RecentActivityStore {
  RecentActivityStore({Future<Directory> Function()? directory})
    : _directory = directory ?? registerSupportDirectory;

  static const maxRecords = 50;
  final Future<Directory> Function() _directory;
  Future<void> _writes = Future.value();

  Future<File> _file() async {
    final directory = await _directory();
    await directory.create(recursive: true);
    return File(
      '${directory.path}${Platform.pathSeparator}recent-activities.json',
    );
  }

  Future<List<RecentActivity>> read({
    required String businessId,
    required String profileId,
  }) async {
    await _writes;
    final file = await _file();
    if (!await file.exists()) return [];
    final data = jsonDecode(await file.readAsString());
    if (data is! List) {
      throw const FormatException('Invalid recent activity history');
    }
    return data
        .map(RecentActivity.fromJson)
        .where(
          (activity) =>
              activity.businessId == businessId &&
              activity.profileId == profileId,
        )
        .toList();
  }

  Future<void> add(RecentActivity activity) {
    final previous = _writes;
    final job = previous.then((_) async {
      final file = await _file();
      final records = await _readAll(file);
      records.insert(0, activity);
      await _writeAll(file, records.take(maxRecords).toList());
    });
    _writes = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> clear({
    required String businessId,
    required String profileId,
  }) {
    final previous = _writes;
    final job = previous.then((_) async {
      final file = await _file();
      final records = await _readAll(file);
      final remaining = records
          .where(
            (activity) =>
                activity.businessId != businessId ||
                activity.profileId != profileId,
          )
          .toList();
      if (remaining.length == records.length) return;
      await _writeAll(file, remaining);
    });
    _writes = job.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return job;
  }

  Future<void> _writeAll(File file, List<RecentActivity> records) async {
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      jsonEncode(records.map((record) => record.toJson()).toList()),
      flush: true,
    );
    await temporary.rename(file.path);
  }

  Future<List<RecentActivity>> _readAll(File file) async {
    if (!await file.exists()) return [];
    final data = jsonDecode(await file.readAsString());
    if (data is! List) {
      throw const FormatException('Invalid recent activity history');
    }
    return data.map(RecentActivity.fromJson).toList();
  }
}
