import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/image_resize.dart';
import '../../../core/pos_api.dart';
import '../../../core/pricing.dart';
import '../manage_service.dart';

class AddProductController extends GetxController {
  AddProductController(this.service, this.currency);
  final ManageService service;
  final String currency;
  final form = GlobalKey<FormState>();
  final code = TextEditingController(),
      name = TextEditingController(),
      nameEn = TextEditingController(),
      nameZh = TextEditingController(),
      price = TextEditingController();
  final nameFocus = FocusNode();
  final showOtherNames = false.obs;
  final categories = <Json>[].obs;
  final menus = <Json>[].obs;
  final menusEnabled = false.obs;
  final selectedMenus = <String>[].obs;
  final category = RxnString(),
      error = RxnString(),
      categoryError = RxnString();
  final loading = false.obs, saving = false.obs, picking = false.obs;
  final photo = Rxn<Uint8List>();
  bool savedAny = false;
  String? _mediaId, _lastBody, _command;

  bool get automaticCode {
    final selected = categories
        .where((row) => row['id'] == category.value)
        .firstOrNull;
    final series =
        selected?['effective_product_code_series_id'] ??
        selected?['product_code_series_id'];
    return series is String && series.isNotEmpty;
  }

  @override
  void onInit() {
    super.onInit();
    loadOptions();
  }

  Future<void> loadOptions() async {
    if (loading.value) return;
    loading.value = true;
    categoryError.value = null;
    try {
      final options = await service.productCreateOptions();
      if (isClosed) return;
      categories.assignAll(jsonRows(options['categories']));
      menus.assignAll(jsonRows(options['menus']));
      menusEnabled.value = options['menus_enabled'] == true;
      final menuIds = menus.map((menu) => menu['id']).toSet();
      selectedMenus.removeWhere((id) => !menuIds.contains(id));
    } catch (e) {
      if (!isClosed) categoryError.value = manageError(e);
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  Future<void> pickPhoto() async {
    if (saving.value || picking.value) return;
    picking.value = true;
    error.value = null;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null || isClosed) return;
      final bytes = await resizeToPng(file.path, maxEdge: 900);
      if (isClosed) return;
      photo.value = bytes;
      _mediaId = null;
    } catch (_) {
      if (!isClosed) error.value = 'customer_photo_unreadable'.tr;
    } finally {
      if (!isClosed) picking.value = false;
    }
  }

  void removePhoto() {
    photo.value = null;
    _mediaId = null;
  }

  Future<bool> save({required bool startNew}) async {
    if (saving.value ||
        picking.value ||
        !service.allowed ||
        form.currentState?.validate() != true) {
      return false;
    }
    saving.value = true;
    error.value = null;
    try {
      if (photo.value case final bytes?) {
        _mediaId ??= await service.upload(bytes);
      }
      final body = <String, dynamic>{
        if (code.text.trim().isNotEmpty) 'code': code.text.trim(),
        'name': name.text.trim(),
        if (showOtherNames.value && nameEn.text.trim().isNotEmpty)
          'name_en': nameEn.text.trim(),
        if (showOtherNames.value && nameZh.text.trim().isNotEmpty)
          'name_zh': nameZh.text.trim(),
        'category_id': category.value,
        if (menusEnabled.value && selectedMenus.isNotEmpty)
          'menu_ids': selectedMenus.toList(),
        'price_minor': parseAmount(price.text, currency)!,
        'currency': currency,
        if (_mediaId != null) 'media_id': _mediaId,
      };
      final signature = jsonEncode(body);
      if (_lastBody != signature) {
        _lastBody = signature;
        _command = const Uuid().v4();
      }
      await service.create(body, _command!);
      savedAny = true;
      _lastBody = _command = null;
      if (isClosed || !service.allowed) return false;
      if (startNew) {
        code.clear();
        name.clear();
        nameEn.clear();
        nameZh.clear();
      }
      return true;
    } catch (e) {
      if (!isClosed) error.value = manageError(e);
      return false;
    } finally {
      if (!isClosed) saving.value = false;
    }
  }

  @override
  void onClose() {
    name.dispose();
    nameEn.dispose();
    nameZh.dispose();
    nameFocus.dispose();
    code.dispose();
    price.dispose();
    super.onClose();
  }
}
