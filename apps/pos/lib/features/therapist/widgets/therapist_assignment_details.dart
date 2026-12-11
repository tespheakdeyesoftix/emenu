import 'package:get/get.dart';

import '../therapist_model.dart';

String therapistAssignmentDetails(
  TherapistAssignment assignment, {
  bool showBill = false,
}) {
  final room = assignment.room;
  final duration = assignment.durationMinutes;
  final bill = assignment.billNumber;
  return [
    if (room != null && room.isNotEmpty) room,
    if (duration != null && duration > 0)
      'therapist_minutes'.trParams({'count': '$duration'}),
    if (showBill && bill != null && bill.isNotEmpty) bill,
  ].join(' · ');
}
