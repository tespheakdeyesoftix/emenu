import 'dart:typed_data';

import 'package:get/get.dart';
import 'package:uuid/uuid.dart';

import '../../core/api_endpoint.dart';
import '../../core/pos_api.dart';
import '../../core/register_database.dart';
import '../../core/register_operating.dart';
import '../register/register_controller.dart';
import '../sales/sale_controller.dart';
import 'therapist_commission_history.dart';
import 'therapist_model.dart';

typedef TherapistScope = ({
  String operatorId,
  String profileId,
  String branchId,
  bool storeOperations,
  String? workingDayId,
  String? workingDayDate,
});

class TherapistService {
  TherapistService(this.register);

  final RegisterController register;

  TherapistScope? get scope {
    final operatorId = register.operator.value?.id;
    final profileId = register.installation.value?.profileId;
    if (!register.canShowTherapists ||
        operatorId == null ||
        profileId == null) {
      return null;
    }
    final context = register.context;
    final branch = context['branch'];
    final branchId = branch is Map ? branch['id'] : null;
    if (branchId is! String) return null;
    final day = context['working_day'];
    final activeDay =
        register.config['working_day_enabled'] == true &&
            day is Map &&
            day['closed_at'] == null
        ? day
        : null;
    return (
      operatorId: operatorId,
      profileId: profileId,
      branchId: branchId,
      storeOperations: register.storeOperations,
      workingDayId: activeDay?['id'] as String?,
      workingDayDate: activeDay?['business_date'] as String?,
    );
  }

  String? get branchName {
    final branch = register.snapshot.value?['context']?['branch'];
    return branch is Map ? branch['name'] as String? : null;
  }

  DateTime? get expectedDate {
    final active = scope;
    if (active == null) return null;
    return DateTime.tryParse(
      active.workingDayDate ??
          registerLocalDate(register.context, register.currentTime),
    );
  }

  Future<TherapistBoard> read(TherapistScope requestedScope) async {
    final Json data;
    if (requestedScope.storeOperations || !register.online.value) {
      data = await register.readLocalTherapists();
    } else {
      data = await _readCloud(requestedScope);
    }
    final board = TherapistBoard.fromJson(data);
    if (board.branchId != requestedScope.branchId) {
      throw const FormatException('Unexpected therapist board branch.');
    }
    return board;
  }

  Future<Json> _readCloud(TherapistScope requestedScope) async {
    final api = register.api;
    try {
      return await register.access.withSession(
        api,
        requestedScope.operatorId,
        (token) => api.request(
          ApiEndpoint.therapists,
          token: token,
          query: _workingDayQuery(requestedScope),
        ),
        profileId: requestedScope.profileId,
      );
    } on PosApiError catch (error) {
      if (error.status != 0 && error.status < 500) rethrow;
      return register.readLocalTherapists();
    }
  }

  Future<TherapistCommissionHistory> readCommissionHistory(
    String therapistId,
    TherapistBoard board,
  ) async {
    final requestedScope = scope;
    if (requestedScope == null || requestedScope.branchId != board.branchId) {
      throw const FormatException('Therapist board scope changed.');
    }
    final api = register.api;
    final data = await register.access.withSession(
      api,
      requestedScope.operatorId,
      (token) => api.request(
        ApiEndpoint.therapistCommissions(therapistId),
        token: token,
        query: _workingDayQuery(requestedScope),
      ),
      profileId: requestedScope.profileId,
    );
    final history = TherapistCommissionHistory.fromJson(data);
    if (scope != requestedScope ||
        history.branchId != board.branchId ||
        history.workDate != board.date ||
        history.workingDayId != board.workingDayId ||
        history.therapistId != therapistId) {
      throw const FormatException('Therapist commission period changed.');
    }
    return history;
  }

  Map<String, String>? _workingDayQuery(TherapistScope scope) =>
      scope.storeOperations
      ? {
          'working_day_date': scope.workingDayDate ?? '',
          'working_day_id': ?scope.workingDayId,
        }
      : null;

  Future<void> changeServiceTiming(
    Therapist therapist,
    TherapistAssignment assignment, {
    required bool start,
  }) async {
    final active = scope;
    if (assignment.lineKey case final String key
        when active?.storeOperations == true) {
      await register.sendCommand(RegisterAction.serviceTiming, {
        'bill_id': assignment.saleId,
        'line_key': key,
        'employee_id': therapist.id,
        'start': start,
      });
      register.wakeSaleSync();
      return;
    }
    final lineId = assignment.lineId;
    if (active == null || lineId == null) {
      throw const FormatException('Missing service assignment');
    }
    final api = register.api;
    final commandId = const Uuid().v4();
    await register.access.withSession(
      api,
      active.operatorId,
      (token) => api.request(
        ApiEndpoint.therapistServiceTiming(therapist.id, start),
        method: 'POST',
        token: token,
        commandId: commandId,
        body: {'sale_id': assignment.saleId, 'line_id': lineId},
      ),
      profileId: active.profileId,
    );
  }

  Future<Uint8List?>? photo(Therapist therapist) =>
      therapist.hasPhoto && scope != null
      ? Get.find<SaleController>().employeeAssignmentPhoto(therapist.id)
      : null;

  bool canOpenBill(TherapistAssignment assignment) =>
      _heldBill(assignment) != null;

  HeldBill? _heldBill(TherapistAssignment assignment) {
    final current = scope;
    if (current == null) return null;
    return register.heldBills
        .where(
          (bill) =>
              bill.id == assignment.saleId &&
              bill.profileId == current.profileId,
        )
        .firstOrNull;
  }

  Future<bool> openBill(TherapistAssignment assignment) async {
    final bill = _heldBill(assignment);
    return bill != null && await register.openHeldBillFromHistory(bill);
  }
}
