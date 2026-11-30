import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';

import '../../core/pos_api.dart';
import '../register/register_controller.dart';
import 'mini_app_policy.dart';

class MiniAppsScreen extends StatefulWidget {
  const MiniAppsScreen(this.register, {super.key});
  final RegisterController register;
  @override
  State<MiniAppsScreen> createState() => _MiniAppsScreenState();
}

class _MiniAppsScreenState extends State<MiniAppsScreen>
    with WidgetsBindingObserver {
  List<MiniAppEntry> _apps = [];
  MiniAppEntry? _active;
  String? _error, _lastToken;
  PosApi? _lastApi;
  bool _loading = false;
  int _generation = 0;
  Future<void> _revoking = Future.value();
  Timer? _timer;
  final List<Worker> _watchers = [];
  RegisterController get register => widget.register;
  String get _identity =>
      '${register.stage.value}:${register.operator.value?.id}:${register.installation.value?.profileId}';
  late String _observedIdentity;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _observedIdentity = _identity;
    for (final signal in <RxInterface<dynamic>>[
      register.stage,
      register.operator,
      register.installation,
    ]) {
      _watchers.add(
        ever(signal, (_) {
          if (_identity == _observedIdentity) return;
          _observedIdentity = _identity;
          _close();
          if (register.stage.value == RegisterStage.ready) unawaited(_load());
        }),
      );
    }
    _watchers.add(
      ever(register.online, (online) {
        if (!online) _close();
        if (online) unawaited(_load());
      }),
    );
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _load());
    unawaited(_load());
  }

  Future<Json> _request(String path, {String method = 'GET'}) async {
    if (path.endsWith('/launch')) await _revoking;
    final identity = _identity;
    final actor = register.operator.value;
    if (!register.online.value ||
        actor == null ||
        register.stage.value != RegisterStage.ready) {
      throw StateError('mini_apps_online'.tr);
    }
    final api = register.api;
    final result = await register.access.withSession(api, actor.id, (
      token,
    ) async {
      _lastToken = token;
      _lastApi = api;
      return api.request(path, method: method);
    }, profileId: register.installation.value?.profileId);
    if (!mounted || _identity != identity) {
      throw StateError('POS operator changed');
    }
    return result;
  }

  Future<void> _load() async {
    if (!mounted || _loading) return;
    if (!register.online.value) {
      setState(() => _error = 'mini_apps_online'.tr);
      return;
    }
    _loading = true;
    try {
      final result = await _request('/mini-apps');
      if (!mounted) return;
      final apps = jsonRows(result['apps']).map(MiniAppEntry.new).toList();
      if (_active != null &&
          !apps.any(
            (app) =>
                app.id == _active!.id &&
                app.revision == _active!.revision &&
                app.entry == _active!.entry,
          )) {
        _close();
      }
      setState(() {
        _apps = apps;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      _close();
      setState(() => _error = error.toString());
    } finally {
      _loading = false;
    }
  }

  void _close() {
    final app = _active;
    _generation++;
    if (_lastToken != null && _lastApi != null) {
      _revoking = _lastApi!
          .request('/mini-apps/sessions', method: 'DELETE', token: _lastToken)
          .then<void>((_) {}, onError: (Object _) {});
      unawaited(_revoking);
      _lastToken = null;
    }
    if (app != null) {
      final prefix = app.entry.scheme == 'https' ? '__Host-' : '';
      unawaited(
        CookieManager.instance().deleteCookie(
          url: WebUri(app.entry.toString()),
          name: '${prefix}emenu_mini_${app.id}',
        ),
      );
    }
    if (mounted) setState(() => _active = null);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Backgrounding must also discard an open app, even if the native POS
    // lock policy takes longer to lock the register.
    if (state == AppLifecycleState.resumed) {
      unawaited(_load());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _close();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    for (final watcher in _watchers) {
      watcher.dispose();
    }
    // Avoid setState while the parent shell is being disposed.
    final app = _active;
    _active = null;
    if (_lastToken != null && _lastApi != null) {
      unawaited(
        _lastApi!
            .request('/mini-apps/sessions', method: 'DELETE', token: _lastToken)
            .catchError((_) => <String, dynamic>{}),
      );
    }
    if (app != null) {
      unawaited(
        CookieManager.instance().deleteCookie(
          url: WebUri(app.entry.toString()),
          name:
              '${app.entry.scheme == 'https' ? '__Host-' : ''}emenu_mini_${app.id}',
        ),
      );
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    if (active != null) {
      final generation = _generation;
      return Column(
        children: [
          ListTile(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              tooltip: 'mini_apps_back'.tr,
              onPressed: _close,
            ),
            title: Text(active.name),
            trailing: IconButton(
              onPressed: _close,
              icon: const Icon(Icons.close),
              tooltip: 'mini_apps_close'.tr,
            ),
          ),
          Expanded(
            child: InAppWebView(
              key: ValueKey('${active.id}:$generation'),
              initialUrlRequest: URLRequest(
                url: WebUri(active.entry.toString()),
              ),
              initialSettings: InAppWebViewSettings(
                incognito: true,
                javaScriptEnabled: true,
                useShouldOverrideUrlLoading: true,
                javaScriptBridgeForMainFrameOnly: true,
                javaScriptHandlersForMainFrameOnly: true,
                javaScriptBridgeOriginAllowList: {active.entry.origin},
                javaScriptHandlersOriginAllowList: {active.entry.origin},
                allowFileAccess: false,
                allowContentAccess: false,
                supportMultipleWindows: false,
                mediaPlaybackRequiresUserGesture: true,
                isInspectable: false,
              ),
              onWebViewCreated: (web) {
                bool trusted(JavaScriptHandlerFunctionData data) =>
                    mounted &&
                    generation == _generation &&
                    _active?.id == active.id &&
                    register.stage.value == RegisterStage.ready &&
                    register.online.value &&
                    data.isMainFrame &&
                    miniAppOriginAllowed(
                      active.entry,
                      Uri.tryParse(data.origin.toString()),
                    );
                web.addJavaScriptHandler(
                  handlerName: 'miniAppReady',
                  callback: (JavaScriptHandlerFunctionData data) async {
                    if (!trusted(data)) {
                      throw StateError('Untrusted app origin');
                    }
                    final result = await _request(
                      '/mini-apps/${active.id}/launch',
                      method: 'POST',
                    );
                    if (!trusted(data)) throw StateError('App closed');
                    return result;
                  },
                );
                web.addJavaScriptHandler(
                  handlerName: 'miniAppClose',
                  callback: (JavaScriptHandlerFunctionData data) {
                    if (trusted(data)) _close();
                    return null;
                  },
                );
              },
              shouldOverrideUrlLoading: (_, navigation) async =>
                  miniAppOriginAllowed(
                    active.entry,
                    Uri.tryParse(navigation.request.url.toString()),
                  )
                  ? NavigationActionPolicy.ALLOW
                  : NavigationActionPolicy.CANCEL,
              onCreateWindow: (_, _) async => false,
              onPermissionRequest: (_, request) async => PermissionResponse(
                resources: request.resources,
                action: PermissionResponseAction.DENY,
              ),
              onReceivedError: (_, request, error) {
                if (request.isForMainFrame == true && mounted) {
                  _close();
                  setState(() => _error = 'mini_apps_load_failed'.tr);
                }
              },
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('mini_apps'.tr, style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        Text('mini_apps_hint'.tr),
        const SizedBox(height: 20),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (!Platform.isAndroid && !Platform.isWindows)
          Text('mini_apps_platform'.tr)
        else ...[
          for (final app in _apps)
            Card(
              child: ListTile(
                leading: const Icon(Icons.apps_rounded),
                title: Text(app.name),
                subtitle: Text(app.description),
                trailing: const Icon(Icons.chevron_right),
                onTap: !register.online.value
                    ? null
                    : () {
                        if (!miniAppOriginAllowed(app.entry, app.entry)) {
                          setState(() => _error = 'Untrusted app URL');
                          return;
                        }
                        setState(() {
                          _generation++;
                          _active = app;
                          _error = null;
                        });
                      },
              ),
            ),
          if (_apps.isEmpty && _error == null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('mini_apps_empty'.tr),
            ),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: Text('mini_apps_refresh'.tr),
          ),
        ),
      ],
    );
  }
}
