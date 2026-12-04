import '../../core/pos_api.dart';

String bookingDateLabel(String day) =>
    [day.substring(8, 10), day.substring(5, 7), day.substring(0, 4)].join('/');

class Booking {
  const Booking(this.data);
  final Json data;

  static Booking? forTable(Json table) {
    final summary = table['booking'];
    if (summary is! Map || summary['status'] != 'confirmed') return null;
    final release = DateTime.tryParse(summary['releaseAt'] as String? ?? '');
    if (release != null && !release.isAfter(DateTime.now())) return null;
    return Booking(jsonObject(summary));
  }

  String text(String key) => (data[key] as String? ?? '').trim();
  String get id => data['id'] as String;
  String get day => data['arrivalDate'] as String;
  String get dateLabel => bookingDateLabel(day);
  String get time => text('arrivalTime');
  String get name => text('guestName');
  String get phone => text('guestPhone');
  String get status => text('status');
  bool get canCheckIn => status == 'confirmed' && data['canCheckIn'] == true;
  String? get primaryTableId => data['tableId'] as String?;
  String? get saleId => data['saleId'] as String?;
  int? get revision => data['revision'] as int?;
  String? get seatingRestriction => data['seatingRestriction'] as String?;
  bool get canAssignTables =>
      data['canAssignTables'] == true &&
      revision != null &&
      seatingRestriction == null;
  List<String> get additionalTableIds =>
      List<String>.from(data['extraTables'] ?? const []);
  String? get primaryTableLabel => tables.firstOrNull;
  List<String> get additionalTableLabels => tables.skip(1).toList();
  List<String> get tables => List<String>.from(data['tableLabels'] ?? const []);
  List<Json> get quote => jsonRows(data['quote']);
}

class BookingCheckInReview {
  BookingCheckInReview(Json data, {bool locallyOccupied = false})
    : tableLabel = jsonObject(data['table'])['label'] as String,
      occupied =
          locallyOccupied || jsonObject(data['table'])['occupied'] == true,
      storeHandoff = data['storeHandoff'] == true,
      currency = data['currency'] as String,
      priceKey = data['priceKey'] as String,
      customers = jsonRows(data['matches']),
      items = jsonRows(data['items']);

  final String tableLabel, currency, priceKey;
  final bool occupied, storeHandoff;
  final List<Json> customers, items;
}

class BookingTableOption {
  const BookingTableOption(this.id, this.label, this.area, this.state);

  factory BookingTableOption.fromJson(Json row) => BookingTableOption(
    row['id'] as String,
    row['label'] as String,
    row['area'] as String,
    row['state'] as String,
  );

  final String id, label, area, state;
  bool get available => state == 'available';
}

typedef BookingPage = ({
  String today,
  int rolloverSeconds,
  List<Booking> bookings,
  bool hasMore,
});
