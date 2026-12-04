import 'pos_api.dart';

/// Choices returned by the POS context, also available in its offline snapshot.
class ProfileSaleTypes {
  ProfileSaleTypes(this.context);
  final Json context;
  Map get _business => context['business'] as Map? ?? const {};
  Map get _config => context['profile']?['config'] as Map? ?? const {};
  bool get supported =>
      context['allowed_sale_types'] is List || _business['sale_types'] is List;

  List<Json> get types {
    final allowed = _config['allowed_sale_types'] as List?;
    return jsonRows(context['allowed_sale_types'] ?? _business['sale_types'])
        .where(
          (row) =>
              row['enabled'] != false &&
              (allowed == null || allowed.contains(row['code'])),
        )
        .toList();
  }

  bool allows(String code) => types.any((type) => type['code'] == code);

  bool? _tableSetting(Object? code) {
    if (code is! String) return null;
    final choice = types.where((row) => row['code'] == code).firstOrNull;
    final value =
        choice?['require_table'] ?? businessType(code)?['require_table'];
    return value is bool ? value : null;
  }

  // Offline snapshots from before the setting still use their old table rules.
  bool requiresTable(Object? code) => _tableSetting(code) ?? code == 'dine_in';

  bool allowsCounterSale(Object? code) =>
      code is String && code.isNotEmpty && !requiresTable(code);

  Iterable<Json> get counterTypes =>
      types.where((type) => allowsCounterSale(type['code']));

  bool requiresTableForBill(Object? code, Object? tableMode) =>
      _tableSetting(code) ??
      (tableMode == 'required' && !allowsCounterSale(code));

  Json? businessType(String code) =>
      jsonRows(_business['sale_types'])
          .where((row) => row['code'] == code)
          .firstOrNull;

  List<Json> get companies =>
      jsonRows(context['delivery_companies'] ?? _business['delivery_companies'])
          .where((row) => row['enabled'] != false)
          .toList();
  String? get defaultType {
    final choices = types;
    return (choices
                .where((r) => r['code'] == _config['default_sale_type'])
                .firstOrNull ??
            choices.firstOrNull)?['code']
        as String?;
  }

  String? get defaultCompany =>
      companies
              .where((r) => r['id'] == _config['default_delivery_company'])
              .firstOrNull?['id']
          as String?;
  String typeName(String code) =>
      (types.where((r) => r['code'] == code).firstOrNull ??
              businessType(code))?['name']
          as String? ??
      code;
  String? findCompanyName(String id) =>
      (companies.where((r) => r['id'] == id).firstOrNull ??
              jsonRows(_business['delivery_companies'])
                  .where((r) => r['id'] == id)
                  .firstOrNull)?['name']
          as String?;
  String companyName(String id) => findCompanyName(id) ?? id;

  Json forBill(Json input, Json? saved) {
    if ((!supported || saved != null) &&
        saved?['sale_type'] == null &&
        input['sale_type'] == null) {
      return {};
    }
    final type = input['sale_type'] ?? saved?['sale_type'] ?? defaultType;
    if (type == null ||
        (type != saved?['sale_type'] && !types.any((r) => r['code'] == type))) {
      throw const FormatException('sale_type_unavailable');
    }
    final previous = saved != null && saved['sale_type'] == 'delivery'
        ? saved['delivery_company']
        : null;
    final company = type == 'delivery'
        ? input['delivery_company'] ?? previous ?? defaultCompany
        : null;
    if (type == 'delivery' &&
        (company == null ||
            (company != previous &&
                !companies.any((r) => r['id'] == company)))) {
      throw const FormatException('choose_delivery_company');
    }
    if (saved?['status'] == 'bill_requested' &&
        saved?['sale_type'] != null &&
        (type != saved?['sale_type'] ||
            company != saved?['delivery_company'])) {
      throw const FormatException('BILL_REQUESTED');
    }
    return {'sale_type': type, 'delivery_company': company};
  }
}
