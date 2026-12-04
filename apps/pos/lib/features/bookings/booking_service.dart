import 'package:uuid/uuid.dart';

import '../../core/api_endpoint.dart';
import '../../core/pos_api.dart';
import 'booking_model.dart';

class BookingService {
  const BookingService(
    this.read, {
    this.write,
    this.onBookingChanged,
    this.isTableHeld,
  });
  final Future<Json> Function(String path, Map<String, String> query) read;
  final Future<Json> Function(String path, String commandId, Json body)? write;
  final void Function()? onBookingChanged;
  final bool Function(String tableId)? isTableHeld;

  Future<int> arrivalCount() async {
    final data = await read(ApiEndpoint.bookingArrivals, {'count_only': '1'});
    return data['arrivalCount'] as int? ?? 0;
  }

  Future<BookingPage> arrivals({
    required int page,
    required String search,
    bool todayOnly = false,
  }) async {
    final data = await read(ApiEndpoint.bookingArrivals, {
      'page': '$page',
      if (search.isNotEmpty) 'q': search,
      if (todayOnly) 'today_only': '1',
    });
    return (
      today: data['today'] as String,
      rolloverSeconds: data['rolloverSeconds'] as int,
      bookings: jsonRows(data['bookings']).map(Booking.new).toList(),
      hasMore: data['hasMore'] == true,
    );
  }

  Future<Booking> detail(String id) async {
    final data = await read(
      '${ApiEndpoint.bookings}/${Uri.encodeComponent(id)}',
      const {},
    );
    return Booking(jsonObject(data['booking']));
  }

  String _checkInPath(Booking booking) =>
      '${ApiEndpoint.bookings}/${Uri.encodeComponent(booking.id)}/check-in';

  Future<BookingCheckInReview> reviewCheckIn(Booking booking) async {
    final data = await read(_checkInPath(booking), const {});
    if (data['revision'] != booking.revision) {
      throw const PosApiError(409, 'BOOKING_CHANGED', 'Reload this booking');
    }
    final tableId = booking.primaryTableId;
    return BookingCheckInReview(
      data,
      locallyOccupied: tableId != null && isTableHeld?.call(tableId) == true,
    );
  }

  Future<Booking> checkIn(
    Booking booking,
    String commandId,
    Json choices,
  ) async {
    final send = write;
    if (send == null || !booking.canCheckIn) {
      throw const PosApiError(403, 'BOOKING_READ_ONLY', 'Check-in unavailable');
    }
    final sale = await send(_checkInPath(booking), commandId, {
      'revision': booking.revision,
      ...choices,
    });
    onBookingChanged?.call();
    return Booking({
      ...booking.data,
      'status': 'checked_in',
      'checkedInAt': sale['created_at'],
      'saleId': sale['id'],
      'revision': (booking.revision ?? 0) + 1,
      'canCheckIn': false,
      'canAssignTables': false,
      'seatingRestriction': 'BOOKING_SEATING_CLOSED',
    });
  }

  Future<List<BookingTableOption>> seating(Booking booking) async {
    final data = await read(
      '${ApiEndpoint.bookings}/${Uri.encodeComponent(booking.id)}/table-availability',
      const {},
    );
    if (data['revision'] != booking.revision) {
      throw const PosApiError(409, 'BOOKING_CHANGED', 'Reload this booking');
    }
    return jsonRows(data['tables']).map(BookingTableOption.fromJson).toList();
  }

  Future<Booking> saveSeating(
    Booking booking,
    String? main,
    List<String> extras,
  ) async {
    final send = write;
    if (send == null || !booking.canAssignTables) {
      throw const PosApiError(403, 'BOOKING_READ_ONLY', 'Seating unavailable');
    }
    final data = await send(
      '${ApiEndpoint.bookings}/${Uri.encodeComponent(booking.id)}/seating',
      const Uuid().v4(),
      {'revision': booking.revision, 'tableId': main, 'extraTables': extras},
    );
    onBookingChanged?.call();
    return Booking({...booking.data, ...jsonObject(data['booking'])});
  }
}
