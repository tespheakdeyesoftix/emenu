import 'dart:convert';

import '../../core/pos_api.dart';

const tablePlanBreakpoint = 800.0;
const tablePlanMinWidth = 48.0;
const tablePlanMinHeight = 48.0;

enum TablePlanShape { rectangle, roundedRectangle, circle, oval }

enum TableRemovalMode { disable, delete }

typedef TableAppearance = ({TablePlanShape shape, String? color});

TableAppearance tableAppearanceFromRow(Json table) {
  final appearance = table['layout_appearance'];
  return (
    shape: TablePlanShape.values.firstWhere(
      (shape) => appearance is Map && shape.wireName == appearance['shape'],
      orElse: () => TablePlanShape.roundedRectangle,
    ),
    color: appearance is Map
        ? tablePlanColor(appearance['background_color'])
        : null,
  );
}

enum TablePlanBackgroundGroup { classic, khmer, bold }

enum TablePlanBackground {
  plain(),
  wood(),
  tile(),
  brick(),
  concrete(),
  terrazzo(),
  garden(),
  krama(TablePlanBackgroundGroup.khmer),
  lotus(TablePlanBackgroundGroup.khmer),
  hol(TablePlanBackgroundGroup.khmer),
  terracotta(TablePlanBackgroundGroup.bold),
  cobalt(TablePlanBackgroundGroup.bold),
  emerald(TablePlanBackgroundGroup.bold),
  plum(TablePlanBackgroundGroup.bold),
  amber(TablePlanBackgroundGroup.bold),
  ruby(TablePlanBackgroundGroup.bold);

  const TablePlanBackground([this.group = TablePlanBackgroundGroup.classic]);

  final TablePlanBackgroundGroup group;
}

String? tablePlanColor(Object? value) {
  if (value == null) return null;
  if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    throw const FormatException('table_plan_invalid');
  }
  return value.toUpperCase();
}

extension TablePlanShapeJson on TablePlanShape {
  String get wireName =>
      this == TablePlanShape.roundedRectangle ? 'rounded_rectangle' : name;
}

double _number(Object? value, double minimum) {
  if (value is! num || !value.isFinite || value < minimum || value > 10000) {
    throw const FormatException('table_plan_invalid');
  }
  return value.toDouble();
}

class TablePlacement {
  const TablePlacement({
    required this.tableId,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.shape = TablePlanShape.roundedRectangle,
    this.backgroundColor,
  });
  final String tableId;
  final double x, y, width, height;
  final TablePlanShape shape;
  final String? backgroundColor;

  factory TablePlacement.fromJson(Json json) {
    final id = json['table_id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('table_plan_invalid');
    }
    final shape = TablePlanShape.values
        .where((s) => s.wireName == json['shape'])
        .firstOrNull;
    if (shape == null) throw const FormatException('table_plan_invalid');
    final result = TablePlacement(
      tableId: id,
      x: _number(json['x'], 0),
      y: _number(json['y'], 0),
      width: _number(json['width'], 1),
      height: _number(json['height'], 1),
      shape: shape,
      backgroundColor: tablePlanColor(json['background_color']),
    );
    if (shape == TablePlanShape.circle && result.width != result.height) {
      throw const FormatException('table_plan_invalid');
    }
    return result;
  }
  Json toJson() => {
    'table_id': tableId,
    'x': x,
    'y': y,
    'width': width,
    'height': height,
    'shape': shape.wireName,
    if (backgroundColor != null) 'background_color': backgroundColor,
  };
  TablePlacement copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    TablePlanShape? shape,
    String? backgroundColor,
    bool clearColor = false,
  }) => TablePlacement(
    tableId: tableId,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    shape: shape ?? this.shape,
    backgroundColor: clearColor
        ? null
        : backgroundColor ?? this.backgroundColor,
  );
}

class TablePlanImage {
  const TablePlanImage({
    required this.id,
    required this.width,
    required this.height,
  });
  final String id;
  final int width, height;
  factory TablePlanImage.fromJson(Json json) {
    if (json['id'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(json['id']) ||
        json['width'] is! int ||
        json['height'] is! int ||
        json['width'] < 1 ||
        json['width'] > 2400 ||
        json['height'] < 1 ||
        json['height'] > 2400) {
      throw const FormatException('table_plan_invalid');
    }
    return TablePlanImage(
      id: json['id'],
      width: json['width'],
      height: json['height'],
    );
  }
  Json toJson() => {'id': id, 'width': width, 'height': height};
}

class TableLayout {
  TableLayout({
    required this.width,
    required this.height,
    required Iterable<TablePlacement> tables,
    this.background = TablePlanBackground.plain,
    this.image,
  }) : tables = List.unmodifiable(tables);
  final double width, height;
  final List<TablePlacement> tables;
  final TablePlanBackground background;
  final TablePlanImage? image;
  factory TableLayout.fromJson(Json json) {
    if (json['version'] != 1 ||
        json['canvas'] is! Map ||
        json['tables'] is! List) {
      throw const FormatException('table_plan_invalid');
    }
    final canvas = jsonObject(json['canvas']);
    final background = TablePlanBackground.values
        .where((b) => b.name == (canvas['background'] ?? 'plain'))
        .firstOrNull;
    if (background == null) throw const FormatException('table_plan_invalid');
    final result = TableLayout(
      width: _number(canvas['width'], 1),
      height: _number(canvas['height'], 1),
      tables: jsonRows(json['tables']).map(TablePlacement.fromJson),
      background: background,
      image: canvas['image'] == null
          ? null
          : TablePlanImage.fromJson(jsonObject(canvas['image'])),
    );
    result.validate();
    return result;
  }
  void validate() {
    _number(width, 1);
    _number(height, 1);
    if (image != null) TablePlanImage.fromJson(image!.toJson());
    if (tables.length > 500 ||
        tables.map((t) => t.tableId).toSet().length != tables.length) {
      throw const FormatException('table_plan_invalid');
    }
    for (final table in tables) {
      TablePlacement.fromJson(table.toJson());
      if (table.x + table.width > width || table.y + table.height > height) {
        throw const FormatException('table_plan_invalid');
      }
    }
  }

  Json toJson() => {
    'version': 1,
    'canvas': {
      'width': width,
      'height': height,
      if (background != TablePlanBackground.plain)
        'background': background.name,
      if (image != null) 'image': image!.toJson(),
    },
    'tables': tables.map((t) => t.toJson()).toList(),
  };
  TableLayout copyWith({
    double? width,
    double? height,
    Iterable<TablePlacement>? tables,
    TablePlanBackground? background,
    TablePlanImage? image,
    bool clearImage = false,
  }) => TableLayout(
    width: width ?? this.width,
    height: height ?? this.height,
    tables: tables ?? this.tables,
    background: background ?? this.background,
    image: clearImage ? null : image ?? this.image,
  );
}

class TablePlanGroup {
  const TablePlanGroup({
    required this.id,
    required this.name,
    required this.branchId,
    required this.revision,
    this.layout,
    this.unsupported = false,
  });
  final String id, name, branchId;
  final int revision;
  final TableLayout? layout;
  final bool unsupported;
  factory TablePlanGroup.fromJson(Json json) {
    final revision = json['table_layout_revision'];
    if (json['id'] is! String ||
        json['name'] is! String ||
        json['branch_id'] is! String ||
        revision is! int ||
        revision < 0) {
      throw const FormatException('table_plan_invalid');
    }
    TableLayout? layout;
    var unsupported = false;
    if (json['table_layout_config'] != null) {
      try {
        layout = TableLayout.fromJson(jsonObject(json['table_layout_config']));
      } catch (_) {
        unsupported = true;
      }
    }
    return TablePlanGroup(
      id: json['id'],
      name: json['name'],
      branchId: json['branch_id'],
      revision: revision,
      layout: layout,
      unsupported: unsupported,
    );
  }
}

/// Keep the canonical request text and key together until a response is known.
class TablePlanSave {
  TablePlanSave({
    required this.groupId,
    required this.key,
    required int revision,
    required TableLayout? layout,
  }) : bodyText = jsonEncode({
         'revision': revision,
         'table_layout_config': layout?.toJson(),
       }) {
    layout?.validate();
    if (utf8.encode(bodyText).length > 128000 ||
        !RegExp(r'^[A-Za-z0-9_-]{8,128}$').hasMatch(key)) {
      throw const FormatException('table_plan_invalid');
    }
  }
  final String groupId, key, bodyText;
  Json get body => jsonObject(jsonDecode(bodyText));
}
