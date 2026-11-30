import 'package:collection/collection.dart';

import '../../core/pos_api.dart';

/// Copy a named receipt without replacing other templates at the destination.
Json receiptWithTemplate(Json previous, Json selected) {
  String name(Json row) {
    final value = (row['template_name'] as String? ?? '').trim().toLowerCase();
    return value.isEmpty ? 'classic thermal receipt' : value;
  }
  // The endpoint preserves existing variants when the key is omitted.
  if (previous.isEmpty || name(previous) == name(selected)) return {...selected};
  final templates = [...jsonRows(previous['variants'])];
  final variant = {...selected, if ((selected['template_name'] as String).isEmpty)
      'template_name': 'Classic thermal receipt'};
  final index = templates.indexWhere((row) => name(row) == name(selected));
  if (index >= 0) {
    templates[index] = variant;
  } else {
    templates.add(variant);
  }
  return {...previous, 'variants': templates}..remove('variants_version');
}

/// Merge edits made while a different station was saving. Variants are an
/// ordered replacement list in the API, so concurrent list edits need review.
Json reconcileReceipt(
  Json original,
  Json draft,
  Json latest, {
  bool preferDraft = false,
}) {
  const equal = DeepCollectionEquality();
  dynamic merge(dynamic base, dynamic local, dynamic remote) {
    if (equal.equals(base, local)) return remote;
    if (equal.equals(base, remote) || equal.equals(local, remote)) return local;
    if (base is Map && local is Map && remote is Map) {
      final result = {...remote};
      for (final key in {...local.keys, ...base.keys}) {
        if (equal.equals(local[key], base[key])) continue;
        result[key] = merge(base[key], local[key], remote[key]);
      }
      return result;
    }
    if (base is List &&
        local is List &&
        remote is List &&
        [...base,...local,...remote].every((v) => v is Map && v['template_name'] is String) &&
        local.length >= base.length &&
        remote.length >= base.length) {
      // Existing variants retain their order in the editor. Merge independent
      // edits per template and keep concurrent additions with distinct names.
      final merged = [
        for (var i = 0; i < base.length; i++)
          merge(base[i], local[i], remote[i]),
      ];
      final addedNames = <String, dynamic>{};
      for (final item in [
        ...remote.skip(base.length),
        ...local.skip(base.length),
      ]) {
        final name = (item['template_name'] as String).toLowerCase();
        if (addedNames.containsKey(name) &&
            !equal.equals(addedNames[name], item) &&
            !preferDraft) {
          throw const FormatException('receipt_conflict_review');
        }
        addedNames[name] = item;
      }
      return [...merged, ...addedNames.values];
    }
    if (!preferDraft) throw const FormatException('receipt_conflict_review');
    return local;
  }

  return Map<String, dynamic>.from(merge(original, draft, latest) as Map);
}
