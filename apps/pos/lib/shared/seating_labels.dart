import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

import '../ui/room_label_translations.dart';

String seatingLabelKey(String key, {required bool useRooms}) =>
    useRooms && roomLabelTranslations.containsKey(key)
    ? 'room_label_$key'
    : key;

class SeatingLabels extends InheritedWidget {
  const SeatingLabels({
    super.key,
    required this.useRooms,
    required super.child,
  });

  final bool useRooms;

  @override
  bool updateShouldNotify(SeatingLabels oldWidget) =>
      useRooms != oldWidget.useRooms;
}

extension SeatingLabelContext on BuildContext {
  String seatingKey(String key) => seatingLabelKey(
    key,
    useRooms:
        dependOnInheritedWidgetOfExactType<SeatingLabels>()?.useRooms ?? false,
  );

  String seatingText(String key, [Map<String, String>? params]) {
    final translatedKey = seatingKey(key);
    return params == null ? translatedKey.tr : translatedKey.trParams(params);
  }
}
