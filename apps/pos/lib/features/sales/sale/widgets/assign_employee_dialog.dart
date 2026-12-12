import 'dart:math' show min;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../core/currency_format.dart';
import '../../../../core/pos_api.dart';
import '../../../../core/pricing.dart';
import '../../../../helpers/helper.dart' show catalogLabel;
import '../../../../shared/detail_dialog.dart';
import '../../../../shared/network_cached_image_widget.dart';
import '../../../therapist/widgets/therapist_colors.dart';
import '../../../therapist/widgets/therapist_formatters.dart';
import '../cart_line.dart';
import '../employee_commission.dart';
import 'employee_avatar.dart';

class AssignEmployeeDialog extends StatefulWidget {
  const AssignEmployeeDialog({
    super.key,
    required this.directory,
    required this.currency,
    required this.exchangeRate,
    required this.initial,
    required this.line,
    this.productLanguage,
    this.showProductImage = true,
    this.requiredForPayment = false,
    this.refreshDirectory,
    this.loadDailyTotals,
    this.loadPhoto,
    this.unavailableEmployeeIds = const {},
  });

  final Json directory;
  final String currency;
  final String exchangeRate;
  final List<EmployeeCommission> initial;
  final CartLine line;
  final String? productLanguage;
  final bool showProductImage;
  final bool requiredForPayment;
  final Future<Json> Function()? refreshDirectory;
  final Future<Map<String, Json>> Function()? loadDailyTotals;
  final Future<Uint8List?> Function(String)? loadPhoto;
  final Set<String> unavailableEmployeeIds;

  @override
  State<AssignEmployeeDialog> createState() => _AssignEmployeeDialogState();
}

class _AssignEmployeeDialogState extends State<AssignEmployeeDialog> {
  late final List<EmployeeCommission> _assigned = [...widget.initial];
  late Json _directory = widget.directory;
  Map<String, Json> _dailyTotals = {};
  final _photos = <String, Future<Uint8List?>>{};
  final _amount = TextEditingController();
  final _selectedRates = <CommissionRateType, (Object?, Object?, Object?)>{};
  String _query = '';
  Json? _employee;
  CommissionRateType _type = CommissionRateType.standard;
  int _panel = 0;
  bool _loadingDirectory = false;
  bool _hasPendingSelection = false;
  bool _showSaveError = false;

  @override
  void initState() {
    super.initState();
    if (widget.refreshDirectory case final refresh?) {
      _loadingDirectory = true;
      _refreshDirectory(refresh);
    }
    if (widget.loadDailyTotals case final load?) _loadDailyTotals(load);
  }

  Future<void> _loadDailyTotals(
    Future<Map<String, Json>> Function() load,
  ) async {
    try {
      final totals = await load();
      if (mounted) setState(() => _dailyTotals = totals);
    } on PosApiError {
      // Assignment remains available when the totals cannot be loaded.
    } on FormatException {
      // Keep the totals unavailable when the response is incomplete.
    }
  }

  Future<void> _refreshDirectory(Future<Json> Function() refresh) async {
    Json? directory;
    try {
      directory = await refresh();
    } on PosApiError {
      // The store can continue with its cached roster for the current date.
    }
    if (!mounted) return;
    setState(() {
      _loadingDirectory = false;
      if (directory != null) {
        _directory = directory;
        if (_employee case final active?) {
          _employee = _availableEmployees
              .where((row) => row['id'] == active['id'])
              .firstOrNull;
        }
      }
    });
  }

  (Object?, Object?, Object?) _rateKey(Json rate) =>
      (rate['label'], rate['duration_min'], rate['rate_minor']);

  int? _selectedRateIndex(List<Json> rates) {
    final manual = _selectedRates[_type];
    return manual == null
        ? matchingCommissionRateIndex(
            widget.line.portion,
            rates,
            serviceDurationMinutes: widget.line.serviceDurationMinutes,
          )
        : rates.indexed
              .where((entry) => _rateKey(entry.$2) == manual)
              .firstOrNull
              ?.$1;
  }

  int? _rateOf(Json? preset) {
    if (preset == null) return null;
    final value = preset['rate_minor'] as int;
    if (widget.currency == _directory['currency']) return value;
    try {
      return secondaryToPrimary(value, widget.currency, widget.exchangeRate);
    } on FormatException {
      return null;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _add(int rate, int? durationMinutes) {
    final employee = _employee!;
    final index = _assigned.indexWhere(
      (row) => row.employeeId == employee['id'] && row.type == _type,
    );
    setState(() {
      _hasPendingSelection = false;
      _showSaveError = false;
      final assignment = EmployeeCommission(
        employeeId: employee['id'] as String,
        employeeName: employee['name'] as String,
        type: _type,
        rate: rate,
        durationMinutes: durationMinutes,
        note: index < 0
            ? _assigned
                  .where((row) => row.employeeId == employee['id'])
                  .firstOrNull
                  ?.note
            : _assigned[index].note,
      );
      if (index < 0) {
        _assigned.add(assignment);
      } else {
        _assigned[index] = assignment;
      }
    });
  }

  void _save(BuildContext context, VoidCallback? add) {
    if (_hasPendingSelection) add?.call();
    if (_assigned.isEmpty) {
      setState(() {
        _showSaveError = true;
        _panel = _employee == null ? 0 : 1;
      });
      return;
    }
    Navigator.of(context).pop(_assigned);
  }

  @override
  Widget build(BuildContext context) => DetailDialog(
    title: 'cart_assign_employee'.tr,
    child: SizedBox(
      width: min(MediaQuery.sizeOf(context).width * .94, 1000.0),
      height: min(MediaQuery.sizeOf(context).height * .9, 700.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 800;
          final theme = Theme.of(context);
          final showTitle = !usesFullScreenDetail(context);
          final rates = jsonRows(_directory[_type.settingsKey]);
          final selected = _selectedRateIndex(rates);
          final preset = selected == null ? null : rates[selected];
          final rate = rates.isEmpty
              ? parseAmount(_amount.text, widget.currency)
              : _rateOf(preset);
          final existing = _assigned.any(
            (row) => row.employeeId == _employee?['id'] && row.type == _type,
          );
          final add =
              !_loadingDirectory &&
                  _employee != null &&
                  rate != null &&
                  (existing || _assigned.length < EmployeeCommission.limit)
              ? () => _add(rate, preset?['duration_min'] as int?)
              : null;
          final saveError = _showSaveError && _assigned.isEmpty && add == null
              ? (_employee == null
                        ? 'commission_employee_required'
                        : 'commission_rate_required')
                    .tr
              : null;
          final sections = [
            _employees(compact),
            _rates(rates, selected, existing: existing, onAdd: add),
            _selected(),
          ];
          final content = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showTitle || widget.requiredForPayment) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (showTitle)
                        Text(
                          'cart_assign_employee'.tr,
                          style: theme.textTheme.titleLarge,
                        ),
                      if (widget.requiredForPayment)
                        Text('EMPLOYEE_ASSIGNMENT_REQUIRED'.tr),
                    ],
                  ),
                ),
                const Divider(height: 1),
              ],
              if (compact) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: _serviceCard(context),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      for (final (index, label) in _headings.indexed)
                        Expanded(
                          child: TextButton(
                            onPressed: () => setState(() => _panel = index),
                            style: _panel == index
                                ? TextButton.styleFrom(
                                    backgroundColor:
                                        theme.colorScheme.primaryContainer,
                                  )
                                : null,
                            child: Text(label.tr, textAlign: TextAlign.center),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              Expanded(
                child: compact
                    ? sections[_panel]
                    : Row(
                        children: [
                          for (final (index, section) in sections.indexed) ...[
                            if (index > 0) const VerticalDivider(width: 1),
                            Expanded(flex: index == 0 ? 5 : 3, child: section),
                          ],
                        ],
                      ),
              ),
              const Divider(height: 1),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    if (saveError != null)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          saveError,
                          style: TextStyle(color: theme.colorScheme.error),
                        ),
                      ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      spacing: 8,
                      children: [
                        TextButton(
                          onPressed: Navigator.of(context).pop,
                          child: Text('cancel'.tr),
                        ),
                        FilledButton(
                          onPressed: _hasPendingSelection && _loadingDirectory
                              ? null
                              : () => _save(context, add),
                          child: Text('save'.tr),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
          return constraints.maxHeight < 400
              ? SingleChildScrollView(
                  child: SizedBox(height: 430, child: content),
                )
              : content;
        },
      ),
    ),
  );

  static const _headings = [
    'commission_employees',
    'commission_rate',
    'commission_selected_employees',
  ];

  Widget _serviceCard(BuildContext context) {
    final theme = Theme.of(context);
    final line = widget.line;
    final language = widget.productLanguage ?? Get.locale?.languageCode ?? 'km';
    final name = line.name(language);
    final code = line.product['code']?.toString().trim();
    final details = [
      if (code != null && code.isNotEmpty && code != name) code,
      if (line.portion case final portion?)
        catalogLabel(portion, language: language),
      '${normalizedQuantity(line.quantity)} × ${line.unit.toMinorCurrency(widget.currency)}',
    ].join(' · ');
    return Card.outlined(
      key: const ValueKey('employee-assignment-service'),
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        child: Row(
          spacing: 10,
          children: [
            if (widget.showProductImage)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox.square(
                  dimension: 36,
                  child: NetworkCachedImageWidget(
                    imageUrl: line.product['image_url']?.toString(),
                    cacheWidth: 96,
                    label: name,
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _column(int index, List<Widget> children) => Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Text(
          _headings[index].tr,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        ...children,
      ],
    ),
  );

  Iterable<Json> get _availableEmployees {
    final unavailable = {
      ...widget.unavailableEmployeeIds,
      ...(_directory['unavailable_employee_ids'] as List? ?? const [])
          .whereType<String>(),
    };
    return jsonRows(_directory['employees']).where((row) {
      final attendance = row['attendance_status'];
      return row['allow_pos_assignment'] == 1 &&
          (attendance == 'present' || attendance == 'unrecorded') &&
          !unavailable.contains(row['id']);
    });
  }

  Widget _employees(bool compact) {
    final assigned = _assigned.map((row) => row.employeeId).toSet();
    final employees = _availableEmployees.where((row) {
      final key = '${row['name']} ${row['code'] ?? ''}'.toLowerCase();
      return key.contains(_query);
    }).toList();
    return _column(0, [
      if (!compact) _serviceCard(context),
      TextFormField(
        initialValue: _query,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: const Icon(Icons.search),
          labelText: 'commission_search_employees'.tr,
          border: const OutlineInputBorder(),
        ),
        onChanged: (value) =>
            setState(() => _query = value.trim().toLowerCase()),
      ),
      Expanded(
        child: employees.isEmpty
            ? Center(
                child: _loadingDirectory
                    ? const CircularProgressIndicator()
                    : Text(
                        (_query.isEmpty
                                ? 'commission_no_available_employees'
                                : 'commission_no_employees')
                            .tr,
                      ),
              )
            : _employeeGrid(employees.length, (_, index) {
                final row = employees[index];
                final isAssigned = assigned.contains(row['id']);
                final selected = !isAssigned && row['id'] == _employee?['id'];
                return _choiceCard(
                  selected: selected,
                  title: row['name'] as String,
                  subtitle: row['code'] as String?,
                  leading: _employeeAvatar(row, size: 36),
                  footer: widget.loadDailyTotals == null
                      ? null
                      : _employeeTotals(
                          _dailyTotals[row['id']],
                          selected: selected,
                        ),
                  onTap: isAssigned
                      ? null
                      : () => setState(() {
                          _employee = row;
                          _hasPendingSelection = true;
                          _showSaveError = false;
                          if (compact) _panel = 1;
                        }),
                );
              }),
      ),
    ]);
  }

  Widget _employeeGrid(int length, IndexedWidgetBuilder builder) =>
      LayoutBuilder(
        builder: (context, box) {
          final minWidth = MediaQuery.textScalerOf(context).scale(152);
          final columns = _columns(box.maxWidth, minWidth, 3);
          return ListView.separated(
            itemCount: (length + columns - 1) ~/ columns,
            separatorBuilder: (_, _) => const SizedBox(height: _cardGap),
            itemBuilder: (context, row) => IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: _cardGap,
                children: [
                  for (var column = 0; column < columns; column++)
                    Expanded(
                      child: row * columns + column < length
                          ? builder(context, row * columns + column)
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
          );
        },
      );

  Widget _employeeTotals(Json? totals, {required bool selected}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = totals?['served_minutes_today'];
    final earnings = totals?['earned_today'] as Map? ?? const {};
    final amounts = {
      for (final entry in earnings.entries)
        if (entry.key is String && entry.value is int)
          entry.key as String: entry.value as int,
    };
    final labelColor = selected ? colors.onPrimary : colors.onSurfaceVariant;
    final valueColor = selected ? colors.onPrimary : colors.onSurface;
    Widget metric(String label, String value, Color color) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 1,
      children: [
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(color: labelColor),
        ),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelMedium?.copyWith(
            color: color,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 3,
      children: [
        Divider(
          height: 1,
          color: selected
              ? colors.onPrimary.withValues(alpha: .25)
              : colors.outlineVariant,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(
              flex: 2,
              child: metric(
                'therapist_time_label'.tr,
                minutes is int ? therapistServiceDuration(minutes) : '—',
                valueColor,
              ),
            ),
            Expanded(
              flex: 3,
              child: metric(
                'commission_earned'.tr,
                therapistCommissionAmounts(amounts),
                !selected && amounts.values.any((amount) => amount > 0)
                    ? therapistAvailableColor(theme)
                    : valueColor,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _employeeAvatar(Json row, {double size = 40}) {
    final name = row['name'] as String;
    final id = row['id'] as String;
    final load = widget.loadPhoto;
    Future<Uint8List?>? photo;
    if (load != null && row['has_photo'] == true) {
      if (_photos.length >= 60 && !_photos.containsKey(id)) {
        _photos.remove(_photos.keys.first);
      }
      photo = _photos.putIfAbsent(id, () async {
        try {
          return await load(id);
        } on PosApiError {
          return null;
        }
      });
    }
    return EmployeeAvatar(name: name, photo: photo, size: size);
  }

  static const _cardGap = 8.0;

  int _columns(double width, double minimum, int maximum) =>
      ((width + _cardGap) / (minimum + _cardGap)).floor().clamp(1, maximum);

  Widget _choiceGrid({
    required int length,
    required int maxColumns,
    required double minWidth,
    required IndexedWidgetBuilder builder,
  }) => LayoutBuilder(
    builder: (context, box) {
      final textScale = MediaQuery.textScalerOf(context);
      return GridView.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _columns(box.maxWidth, minWidth, maxColumns),
          mainAxisExtent: 44 + textScale.scale(30),
          mainAxisSpacing: _cardGap,
          crossAxisSpacing: _cardGap,
        ),
        itemCount: length,
        itemBuilder: builder,
      );
    },
  );

  Widget _choiceCard({
    required bool selected,
    required String title,
    required String? subtitle,
    Widget? leading,
    Widget? footer,
    required VoidCallback? onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Semantics(
      selected: selected,
      button: true,
      enabled: onTap != null,
      child: Material(
        color: selected ? colors.primary : colors.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Opacity(
          opacity: onTap == null ? 0.45 : 1,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 8,
                vertical: footer == null ? 6 : 5,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      ?leading,
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: text.labelLarge?.copyWith(
                                color: selected
                                    ? colors.onPrimary
                                    : colors.onSurface,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (subtitle != null)
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.bodySmall?.copyWith(
                                  color: selected
                                      ? colors.onPrimary
                                      : colors.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ?footer,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rates(
    List<Json> rates,
    int? selected, {
    required bool existing,
    required VoidCallback? onAdd,
  }) {
    return _column(1, [
      DefaultTabController(
        length: CommissionRateType.values.length,
        initialIndex: _type.index,
        child: TabBar(
          onTap: (index) {
            if (_type.index == index) return;
            setState(() {
              _type = CommissionRateType.values[index];
              _amount.clear();
            });
          },
          tabs: [
            for (final type in CommissionRateType.values)
              Tab(text: type.label.tr),
          ],
        ),
      ),
      if (rates.isEmpty)
        Expanded(
          child: ListView(
            children: [
              TextField(
                controller: _amount,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: widget.currency == 'USD',
                ),
                decoration: InputDecoration(
                  labelText: '${'commission_rate'.tr} (${widget.currency})',
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) =>
                    setState(() => _hasPendingSelection = _employee != null),
              ),
            ],
          ),
        )
      else
        Expanded(
          child: _choiceGrid(
            length: rates.length,
            maxColumns: 2,
            minWidth: 112,
            builder: (_, index) {
              final row = rates[index];
              return _choiceCard(
                title: row['label'] as String,
                subtitle: (row['rate_minor'] as int).toMinorCurrency(
                  _directory['currency'] as String,
                ),
                selected: selected == index,
                onTap: () => setState(() {
                  _selectedRates[_type] = _rateKey(row);
                  _hasPendingSelection = _employee != null;
                }),
              );
            },
          ),
        ),
      FilledButton.tonalIcon(
        onPressed: onAdd,
        icon: Icon(existing ? Icons.check : Icons.person_add_alt_1),
        label: Text(
          (existing ? 'commission_update_rate' : 'commission_add_employee').tr,
        ),
      ),
    ]);
  }

  Widget _selected() {
    final grouped = <String, List<EmployeeCommission>>{};
    for (final row in _assigned) {
      (grouped[row.employeeId] ??= []).add(row);
    }
    final employees = grouped.values.toList();
    return _column(2, [
      Expanded(
        child: employees.isEmpty
            ? Center(child: Text('commission_no_selection'.tr))
            : ListView.separated(
                itemCount: employees.length,
                itemBuilder: (_, index) => _selectedCard(employees[index]),
                separatorBuilder: (_, _) => const SizedBox(height: _cardGap),
              ),
      ),
    ]);
  }

  Widget _selectedCard(List<EmployeeCommission> rows) {
    final first = rows.first;
    final employee = jsonRows(_directory['employees'])
        .where((row) => row['id'] == first.employeeId)
        .firstOrNull;
    final colors = Theme.of(context).colorScheme;
    final active = _employee?['id'] == first.employeeId;
    return Card.outlined(
      margin: EdgeInsets.zero,
      color: active ? colors.primaryContainer : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: active ? colors.primary : colors.outlineVariant,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              spacing: 8,
              children: [
                _employeeAvatar(
                  employee ??
                      {'id': first.employeeId, 'name': first.employeeName},
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 4,
                    children: [
                      Text(
                        first.employeeName,
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      for (final row in rows)
                        Text(
                          '${row.type.label.tr} · ${row.rate.toMinorCurrency(widget.currency)}',
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'remove'.tr,
                  icon: const Icon(Icons.close),
                  color: colors.error,
                  onPressed: () => setState(() {
                    _assigned.removeWhere(
                      (row) => row.employeeId == first.employeeId,
                    );
                    if (active) {
                      _employee = null;
                      _hasPendingSelection = false;
                      _selectedRates.remove(_type);
                      _amount.clear();
                    }
                  }),
                ),
              ],
            ),
            if (first.note case final note?) Text(note),
          ],
        ),
      ),
    );
  }
}
