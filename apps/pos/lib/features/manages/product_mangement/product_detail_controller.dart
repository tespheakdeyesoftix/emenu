import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

import '../../../core/pos_api.dart';
import '../../../core/image_resize.dart';
import '../manage_service.dart';

enum ProductDeletion { deleted, inUse, failed }

enum ProductPrinterKind {
  kitchen('KOT Printer'),
  label('Label Printer');

  const ProductPrinterKind(this.apiType);
  final String apiType;
}

bool productFlag(Object? value) => value == true || value == 1;

class ProductDetailController extends GetxController {
  ProductDetailController(this.service, this.id);
  final ManageService service;
  final String id;
  final data = Rxn<Json>();
  final loading = false.obs,
      saving = false.obs,
      picking = false.obs,
      stale = false.obs;
  final loadError = RxnString(), editError = RxnString();
  final priceLists = Rxn<List<Json>>();
  final loadingPriceLists = false.obs;
  final priceListError = RxnString();
  final choosingKitchenPrinter = false.obs;
  bool changed = false;
  bool catalogRefreshNeeded = false;
  String? _lastBody, _command;
  Json get product => jsonObject(data.value?['product']);
  String get currency => data.value?['currency'] as String? ?? 'USD';
  bool get editable =>
      service.allowed &&
      data.value != null &&
      data.value?['read_only'] != true &&
      !stale.value &&
      !loading.value &&
      !saving.value &&
      !picking.value;
  List<Json> rows(String key) => jsonRows(data.value?[key]);

  Future<void> loadPriceLists() async {
    if (loadingPriceLists.value || !service.allowed || isClosed) return;
    loadingPriceLists.value = true;
    priceListError.value = null;
    try {
      final lists = await service.productPriceLists();
      if (!isClosed && service.allowed) priceLists.value = lists;
    } catch (error) {
      if (!isClosed) priceListError.value = manageError(error);
    } finally {
      if (!isClosed) loadingPriceLists.value = false;
    }
  }

  String priceListName(String id) {
    final list = priceLists.value?.where((row) => row['id'] == id).firstOrNull;
    return list?['name'] as String? ?? id;
  }

  Future<bool> unassignMenu(String menuId) async {
    if (!editable || data.value?['menus_enabled'] != true) return false;
    return save('menus', {
      'remove_id': menuId,
    }, data.value!['revision'] as String);
  }

  static const posOptions = {
    'allow_discount': 'pd_discount',
    'allow_change_price': 'pd_change_price',
    'is_open_product': 'manage_open_product',
    'allow_free': 'pd_free',
    'allow_append_quantity': 'pd_append',
    'is_open_quantity': 'pd_open_qty',
    'is_open_price': 'pd_open_price',
    'require_select_employee': 'cart_require_employee',
  };

  Future<void> setPosOption(String option, bool value) async {
    if (!editable || !posOptions.containsKey(option)) return;
    final row = product;
    final flags = {
      for (final key in posOptions.keys) key: productFlag(row[key]),
    };
    if (flags[option] == value) return;
    flags[option] = value;
    await _saveInline('pos', flags, {
      ...data.value!,
      'product': {...row, option: value},
    });
  }

  bool get sendsToKitchen => productFlag(product['allow_send_to_kitchen']);

  List<Json> printersOf(ProductPrinterKind kind) =>
      rows('printers')
          .where((row) => row['printer_type'] == kind.apiType)
          .toList();

  Set<String> _selectedPrinters(ProductPrinterKind kind) => {
    for (final row in printersOf(kind))
      if (productFlag(row['selected'])) row['id'] as String,
  };

  Future<void> setSendToKitchen(bool enabled) async {
    if (!editable) return;
    editError.value = null;
    choosingKitchenPrinter.value = false;
    if (sendsToKitchen == enabled) return;
    final kitchen = <String>{};
    if (enabled) {
      final options = printersOf(ProductPrinterKind.kitchen);
      if (options.length != 1) {
        choosingKitchenPrinter.value = options.isNotEmpty;
        return;
      }
      kitchen.add(options.single['id'] as String);
    }
    await _saveRouting(
      enabled,
      kitchen,
      _selectedPrinters(ProductPrinterKind.label),
    );
  }

  Future<void> setPrinterSelected(
    ProductPrinterKind kind,
    String id,
    bool value,
  ) async {
    if (!editable) return;
    final printer = printersOf(kind)
        .where((row) => row['id'] == id)
        .firstOrNull;
    if (printer == null || productFlag(printer['selected']) == value) return;
    final kitchen = sendsToKitchen
        ? _selectedPrinters(ProductPrinterKind.kitchen)
        : <String>{};
    final labels = _selectedPrinters(ProductPrinterKind.label);
    final isKitchen = kind == ProductPrinterKind.kitchen;
    final group = isKitchen ? kitchen : labels;
    if (value) {
      group.add(id);
    } else {
      group.remove(id);
    }
    if (isKitchen) choosingKitchenPrinter.value = false;
    await _saveRouting(
      isKitchen ? kitchen.isNotEmpty : sendsToKitchen,
      kitchen,
      labels,
    );
  }

  Future<void> _saveRouting(
    bool enabled,
    Set<String> kitchen,
    Set<String> labels,
  ) => _saveInline(
    'printers',
    {
      'allow_send_to_kitchen': enabled,
      'kitchen_ids': kitchen.toList(),
      'label_ids': labels.toList(),
    },
    {
      ...data.value!,
      'product': {...product, 'allow_send_to_kitchen': enabled},
      'printers': [
        for (final row in rows('printers'))
          {
            ...row,
            'selected':
                kitchen.contains(row['id']) || labels.contains(row['id']),
          },
      ],
    },
  );

  Future<void> _saveInline(String section, Json changes, Json pending) async {
    final previous = data.value!;
    data.value = pending;
    final saved = await save(section, changes, previous['revision'] as String);
    if (!saved && !isClosed && identical(data.value, pending)) {
      data.value = previous;
    }
  }

  @override
  void onInit() {
    super.onInit();
    reload();
  }

  Future<void> reload() async {
    if (loading.value || !service.allowed || isClosed) return;
    loading.value = true;
    loadError.value = null;
    try {
      final next = await service.productDetail(id);
      if (!isClosed && service.allowed) {
        data.value = next;
        if (choosingKitchenPrinter.value &&
            (sendsToKitchen ||
                next['read_only'] == true ||
                printersOf(ProductPrinterKind.kitchen).length < 2)) {
          choosingKitchenPrinter.value = false;
        }
        stale.value = false;
        editError.value = null;
        if (priceLists.value == null &&
            priceListError.value == null &&
            jsonRows(product['portions']).any(
              (row) => (row['priceRule'] as String? ?? '').isNotEmpty,
            )) {
          unawaited(loadPriceLists());
        }
      }
    } catch (e) {
      if (!isClosed) {
        loadError.value = manageError(e);
        stale.value = true;
      }
    } finally {
      if (!isClosed) loading.value = false;
    }
  }

  Future<bool> unpublish() =>
      save('unpublish', {}, data.value!['revision'] as String);

  Future<ProductDeletion> deleteProduct() async =>
      await _runEdit(() async {
        if (await service.register.database.hasLocalProductTransactions(id)) {
          return ProductDeletion.inUse;
        }
        final revision = data.value!['revision'] as String;
        try {
          await service.deleteProduct(
            id,
            revision,
            _commandFor({'delete_revision': revision}),
          );
        } on PosApiError catch (e) {
          if (e.code == 'PRODUCT_IN_USE') return ProductDeletion.inUse;
          rethrow;
        }
        changed = true;
        await _refreshSellingCatalog();
        return ProductDeletion.deleted;
      }) ??
      ProductDeletion.failed;

  Future<void> _refreshSellingCatalog() async {
    if (isClosed || !service.allowed) return;
    try {
      catalogRefreshNeeded = !await service.register.reloadMenu();
    } catch (_) {
      // The change is already saved. A catalog refresh failure is separate.
      catalogRefreshNeeded = true;
    }
  }

  String _commandFor(Json body) {
    final signature = jsonEncode(body);
    if (signature != _lastBody) {
      _command = const Uuid().v4();
      _lastBody = signature;
    }
    return _command!;
  }

  Future<bool> save(String section, Json changes, String revision) async =>
      await _runEdit(() async {
        final body = {
          'section': section,
          'changes': changes,
          'revision': revision,
        };
        await service.updateProduct(id, body, _commandFor(body));
        changed = true;
        if (!isClosed && service.allowed) {
          if (section == 'unpublish') {
            data.value = {
              ...data.value!,
              'product': {...product, 'is_available': 0},
            };
          }
          await reload();
        }
        if (section == 'unpublish') await _refreshSellingCatalog();
        return true;
      }) ??
      false;

  Future<T?> _runEdit<T>(Future<T> Function() edit) async {
    if (!editable) return null;
    saving.value = true;
    editError.value = null;
    try {
      return await edit();
    } catch (e) {
      if (!isClosed) {
        editError.value = manageError(e);
        if (e is PosApiError &&
            (e.code == 'PRODUCT_CHANGED' || e.code == 'STATE_CONFLICT')) {
          stale.value = true;
        }
      }
      return null;
    } finally {
      if (!isClosed) saving.value = false;
    }
  }

  Future<void> changePhoto() async {
    if (!editable) return;
    final revision = data.value!['revision'] as String;
    picking.value = true;
    editError.value = null;
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (photo == null || isClosed || !service.allowed) return;
      final bytes = await resizeToPng(photo.path, maxEdge: 900);
      if (isClosed || !service.allowed) return;
      final media = await service.upload(bytes);
      if (isClosed || !service.allowed) return;
      picking.value = false;
      await save('photo', {'media_id': media}, revision);
    } catch (e) {
      if (!isClosed) editError.value = manageError(e);
    } finally {
      if (!isClosed) picking.value = false;
    }
  }
}
