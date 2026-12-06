import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../../core/app_language.dart';
import '../../core/register_database.dart';
import '../../helpers/helper.dart' show catalogLabel;
import '../register/register_controller.dart';
import 'customer_display.dart';
import 'customer_display_models.dart';
import 'customer_display_service.dart';

class CustomerDisplayController extends GetxController {
  CustomerDisplayController(this.service);
  final CustomerDisplayService service;
  RegisterController get register => service.register;
  final screens = <CustomerScreen>[].obs;
  final active = false.obs, opening = false.obs;
  final error = RxnString();
  final snapshot = <String, dynamic>{'mode': 'idle'}.obs;
  final List<Worker> _workers = [];
  Timer? _successTimer;
  Json? _success;
  String? _scope, _displayId;
  int _successGeneration = -1, _surfaceGeneration = 0;
  bool _manualClosed = false;
  bool _stopped = false;
  Future<void> _closing = Future<void>.value();

  @override
  void onInit() {
    super.onInit();
    AppLanguage.current.addListener(_sync);
    _workers.add(
      everAll([
        register.installation,
        register.operator,
        register.stage,
        register.snapshot,
        ...register.sales.customerDisplayInputs,
        service.files,
      ], (_) => _sync()),
    );
    _workers.add(
      ever(register.sales.customerDisplayCompleted, (event) {
        if (event != null) _completed(event);
      }),
    );
    _workers.add(
      ever(register.online, (online) {
        if (online) service.retryMedia();
      }),
    );
    _workers.add(
      ever(register.sales.customerDisplayPayment, (preview) {
        if (preview?.kind == 'qr' &&
            register.posFeatureEnabled('customer_display') &&
            service.settings.enabled &&
            !service.settings.bankQr.containsKey(preview!.id)) {
          register.showError(const FormatException('cd_no_qr'));
        }
      }),
    );
    service.platform.onDisplaysChanged = () => unawaited(refreshScreens());
    service.platform.onClosed = (manual) {
      unawaited(close(manual: manual).then((_) => refreshScreens()));
    };
    register.stopCustomerDisplay = shutdown;
    _sync();
    unawaited(refreshScreens());
  }

  void _sync() {
    try {
      _synchronize();
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'Customer display projection',
        ),
      );
    }
  }

  void _synchronize() {
    if (isClosed || _stopped) return;
    final nextScope = service.scope;
    if (_scope != nextScope) {
      _scope = nextScope;
      _manualClosed = false;
      _success = null;
      _successTimer?.cancel();
      unawaited(close(manual: false));
    }
    final ready =
        register.stage.value == RegisterStage.ready &&
        register.operator.value != null;
    if (!ready ||
        !register.posFeatureEnabled('customer_display') ||
        !service.settings.enabled) {
      _success = null;
      _successTimer?.cancel();
      service.publish({'mode': 'idle'});
      if (active.value || opening.value) unawaited(close(manual: false));
      snapshot.assignAll({'mode': 'idle'});
      return;
    }
    final sales = register.sales;
    if (_success != null &&
        sales.cart.isNotEmpty &&
        sales.billGeneration != _successGeneration) {
      _success = null;
      _successTimer?.cancel();
    }
    final language = service.settings.language == 'follow_pos'
        ? (AppLanguage.current.value?.languageCode ??
              Get.locale?.languageCode ??
              'km')
        : service.settings.language;
    final preview = sales.customerDisplayPayment.value;
    final totals = sales.cartPreview;
    final qr = preview == null ? null : service.settings.bankQr[preview.id];
    final data = <String, dynamic>{
      'mode': _success != null
          ? 'success'
          : preview?.kind == 'qr'
          ? 'payment'
          : sales.cart.isEmpty
          ? 'idle'
          : 'order',
      'business': register.context['business']?['name'] ?? 'Welcome',
      'logo':
          service.pathFor(service.settings.appearance.text('logo_url')) ??
          service.pathFor(register.config['receipt_logo_url']),
      'background': service.pathFor(
        service.settings.appearance.text('background_image_url'),
      ),
      'language': language,
      'settings': service.settings.toJson(),
      'currency': sales.currency,
      'lines': [
        for (final line in sales.cart.where((line) => !line.voided))
          {
            'name': line.name(language),
            'quantity': line.quantity,
            'details': [
              if (line.portion != null)
                catalogLabel(line.portion!, language: language),
              ...line.modifiers.map((m) => catalogLabel(m, language: language)),
            ].whereType<String>().join(' · '),
            'total': sales.previewTotalOf(line).total,
          },
      ],
      'subtotal': totals.totals.subtotal,
      'discount': totals.totals.discount,
      'tax': totals.totals.tax,
      'total': totals.totals.total,
      'media': [
        for (final item in service.settings.media)
          {...item, 'path': service.pathFor(item['url'])},
      ],
      if (preview != null)
        'payment': {
          'name': preview.name,
          'currency': preview.currency,
          'amount': preview.amount,
          'qr': service.pathFor(qr, bankQr: true),
        },
      if (_success != null) 'success': _success,
    };
    snapshot.assignAll(data);
    service.publish(data);
    unawaited(service.prepareMedia());
    if (service.settings.autoLaunch &&
        !_manualClosed &&
        !active.value &&
        !opening.value &&
        screens.isNotEmpty) {
      unawaited(open(screens.first.id));
    }
  }

  void _completed(CustomerCheckoutCompleted event) {
    try {
      _showCompleted(event);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'Customer display settlement',
        ),
      );
    }
  }

  void _showCompleted(CustomerCheckoutCompleted event) {
    final hosted = event.sale['status'] == 'paid';
    final sale = hosted ? null : LocalSale.fromJson(event.sale);
    if ((hosted ? event.sale['profile_id'] : sale?.profileId) != register.installation.value?.profileId) return;
    final request = hosted ? event.sale : jsonObjectFromString(sale!.request);
    final settlement = sale?.settlement == null
        ? null
        : jsonObjectFromString(sale!.settlement!);
    final currency = sale?.currency ?? request['currency'] as String;
    final total = sale?.total ?? request['total_minor'] as int;
    final tip = (request['tip_minor'] as num? ?? 0).toInt();
    final rounding =
        (settlement?['currency_rounding_minor'] as num? ??
                request['currency_rounding_minor'] as num? ??
                0)
            .toInt();
    final tender = <String, int>{}, change = <String, int>{};
    for (final row in jsonRows(request['payments'])) {
      final target = row['entry_type'] == 'change' ? change : tender;
      final paymentCurrency = row['currency'] as String? ?? currency;
      target[paymentCurrency] =
          (target[paymentCurrency] ?? 0) + (row['amount_minor'] as num).toInt().abs();
    }
    _success = {
      'total': total + tip + rounding,
      'currency': currency,
      'received': tender,
      'change': change,
    };
    _successGeneration = register.sales.billGeneration;
    _successTimer?.cancel();
    _successTimer = Timer(
      Duration(seconds: service.settings.successSeconds),
      () {
        _success = null;
        _sync();
      },
    );
    _sync();
  }

  Future<void> refreshScreens() async {
    try {
      final found = await service.platform.screens();
      if (isClosed) return;
      screens.assignAll(found);
      if (_displayId != null && !found.any((s) => s.id == _displayId)) {
        await close(manual: false);
      }
      _sync();
    } catch (_) {
      /* Local preview remains available. */
    }
  }

  Future<void> open(String id) async {
    if (opening.value || !register.posFeatureEnabled('customer_display')) return;
    final generation = ++_surfaceGeneration;
    final expectedScope = service.scope;
    opening.value = true;
    error.value = null;
    _manualClosed = false;
    try {
      await _closing;
      if (isClosed ||
          _stopped ||
          generation != _surfaceGeneration ||
          expectedScope != service.scope) {
        return;
      }
      await service.platform.open(id);
      if (isClosed ||
          generation != _surfaceGeneration ||
          expectedScope != service.scope) {
        await service.platform.close();
        return;
      }
      _displayId = id;
      active.value = true;
      service.publish(Map<String, dynamic>.from(snapshot));
    } catch (_) {
      error.value = 'cd_open_failed';
      _manualClosed = true;
    } finally {
      opening.value = false;
    }
  }

  Future<void> close({bool manual = true}) {
    ++_surfaceGeneration;
    if (manual) _manualClosed = true;
    _displayId = null;
    active.value = false;
    final previous = _closing;
    return _closing = () async {
      await previous;
      try {
        await service.platform.stopMedia().timeout(const Duration(seconds: 2));
      } catch (_) {
        /* A disconnected engine may already be gone. */
      }
      try {
        await service.platform.close();
      } catch (_) {
        /* Already closed. */
      }
    }();
  }

  Future<void> launch(BuildContext context) async {
    if (!register.posFeatureEnabled('customer_display')) return;
    await refreshScreens();
    if (!context.mounted || !register.posFeatureEnabled('customer_display')) {
      return;
    }
    if (!service.settings.enabled) {
      Get.snackbar('cd_title'.tr, 'cd_enable_hint'.tr);
      return;
    }
    if (screens.isEmpty) {
      await preview(context);
      return;
    }
    final id = screens.length == 1
        ? screens.single.id
        : await showDialog<String>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: Text('cd_screen'.tr),
              children: [
                for (final screen in screens)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, screen.id),
                    child: Text(
                      '${screen.name} · ${screen.width} × ${screen.height}',
                    ),
                  ),
              ],
            ),
          );
    if (id != null) await open(id);
    if (error.value != null && context.mounted) {
      Get.snackbar('cd_title'.tr, error.value!.tr);
    }
  }

  Future<void> preview(BuildContext context) async {
    if (!register.posFeatureEnabled('customer_display')) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(title: Text('cd_preview'.tr)),
          body: Obx(
            () => CustomerDisplayView(
              data: Map<String, dynamic>.from(snapshot),
              preview: true,
            ),
          ),
        ),
      ),
    );
  }
  Future<void> shutdown() async {
    _stopped = true;
    _successTimer?.cancel();
    await close(manual: false);
    await service.shutdown();
  }

  @override
  void onClose() {
    AppLanguage.current.removeListener(_sync);
    for (final worker in _workers) {
      worker.dispose();
    }
    register.stopCustomerDisplay = null;
    unawaited(shutdown());
    super.onClose();
  }
}
