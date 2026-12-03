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
      price = TextEditingController();
  final categories = <Json>[].obs;
  final category = RxnString(),
      error = RxnString(),
      categoryError = RxnString();
  final loading = false.obs, saving = false.obs, picking = false.obs;
  final photo = Rxn<Uint8List>();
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
    loadCategories();
  }

  Future<void> loadCategories() async {
    if (loading.value) return;
    loading.value = true;
    categoryError.value = null;
    try {
      final rows = await service.categories();
      if (!isClosed) categories.assignAll(rows);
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

  Future<bool> save() async {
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
        'category_id': category.value,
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
      return !isClosed && service.allowed;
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
    code.dispose();
    price.dispose();
    super.onClose();
  }
}
