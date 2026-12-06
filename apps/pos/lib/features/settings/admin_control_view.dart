import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/pos_api.dart';

enum AdminCatalogPage {
  posMenus('/menus', 'manage_pos_menus');

  const AdminCatalogPage(this.path, this.title);
  final String path, title;
}

class AdminControlView extends StatefulWidget {
  const AdminControlView({
    super.key,
    required this.onClose,
    this.openPosProfiles = false,
    this.setupCode,
    this.requestCode,
    this.catalogPage,
  });

  final VoidCallback onClose;
  final bool openPosProfiles;
  final String? setupCode;
  final Future<String> Function()? requestCode;
  final AdminCatalogPage? catalogPage;

  static Future<void> openSetup(BuildContext context, {String? setupCode}) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (pageContext) => Scaffold(
            body: SafeArea(
              child: AdminControlView(
                openPosProfiles: true,
                setupCode: setupCode,
                onClose: () {
                  if (ModalRoute.of(pageContext)?.isCurrent == true) {
                    Navigator.of(pageContext).pop();
                  }
                },
              ),
            ),
          ),
        ),
      );

  static Uri? configuredUrl() {
    final uri = Uri.tryParse(
      const String.fromEnvironment('POS_ADMIN_URL').trim(),
    );
    if (uri == null || uri.host.isEmpty || uri.userInfo.isNotEmpty) return null;
    final local = const {'127.0.0.1', 'localhost', '::1'}.contains(uri.host);
    if (!(uri.scheme == 'https' || (uri.scheme == 'http' && local))) {
      return null;
    }
    return uri;
  }

  @override
  State<AdminControlView> createState() => _AdminControlViewState();
}

class _AdminControlViewState extends State<AdminControlView> {
  late final _url = AdminControlView.configuredUrl();
  WebViewEnvironment? _environment;
  Future<void>? _preparingEnvironment;
  InAppWebViewController? _web;
  Timer? _deadline;
  String? _code, _error;
  bool _preparing = true;
  bool _androidBootstrap = false;
  bool _bootstrapPending = false;
  bool _ready = false;
  bool _checkingPage = false;
  late bool _login = widget.setupCode == null && !_operatorSession;
  bool get _operatorSession => widget.requestCode != null;
  int _attempt = 0;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    if (_url != null) _start();
  }

  Future<void> _prepareWindowsEnvironment() async {
    if (!Platform.isWindows || _environment != null) return;
    await (_preparingEnvironment ??= _createWindowsEnvironment().whenComplete(
      () => _preparingEnvironment = null,
    )).timeout(const Duration(seconds: 30));
  }

  Future<void> _createWindowsEnvironment() async {
    // Installed executables may live in a read-only directory.
    final root = await getApplicationSupportDirectory();
    final directory = await Directory('${root.path}/AdminControlWebView')
        .create(recursive: true);
    final environment = await WebViewEnvironment.create(
      settings: WebViewEnvironmentSettings(userDataFolder: directory.path),
    );
    if (mounted) {
      _environment = environment;
    } else {
      await environment.dispose();
    }
  }

  Future<bool> _needsAndroidBootstrap() async {
    if (!Platform.isAndroid) return false;
    try {
      return !await WebViewFeature.isFeatureSupported(
        WebViewFeature.DOCUMENT_START_SCRIPT,
      );
    } catch (_) {
      return true;
    }
  }

  Future<void> _start() async {
    final attempt = ++_attempt;
    var code = _login ? null : widget.setupCode;
    var bootstrap = false;
    final requestCode = widget.requestCode;
    try {
      await Future.wait<void>([
        _prepareWindowsEnvironment(),
        _needsAndroidBootstrap().then((needed) => bootstrap = needed),
        if (requestCode != null) requestCode().then((issued) => code = issued),
      ], eagerError: true);
      if (!mounted || attempt != _attempt) return;
      setState(() {
        _code = code;
        _androidBootstrap = bootstrap;
        _bootstrapPending = bootstrap;
        _preparing = false;
      });
      _deadline = Timer(const Duration(seconds: 35), _startupFailed);
    } catch (error) {
      if (!mounted || attempt != _attempt) return;
      _loadFailed(switch (error) {
        FormatException(:final message) => message,
        PosApiError(code: 'ADMIN_ORIGIN_MISMATCH') =>
          'admin_control_unconfigured',
        PosApiError(status: 403) => 'PERMISSION_DENIED',
        _ => 'admin_control_load_failed',
      });
    }
  }

  void _restart({required bool login}) {
    _deadline?.cancel();
    setState(() {
      _login = login;
      _web = null;
      _ready = false;
      _error = null;
      _code = null;
      _checkingPage = false;
      _preparing = true;
      _progress = 0;
    });
    _start();
  }

  void _startupFailed() {
    if (!mounted || _ready || _error != null) return;
    if (!_operatorSession && !_login && _web != null) {
      _restart(login: true);
    } else {
      _loadFailed();
    }
  }

  @override
  void dispose() {
    _deadline?.cancel();
    unawaited(_environment?.dispose());
    super.dispose();
  }

  Future<void> _back() async {
    final web = _web;
    if (_ready && web != null && await web.canGoBack()) {
      if (_isCurrent(web)) await web.goBack();
    } else if (mounted) {
      widget.onClose();
    }
  }

  void _loadFailed([String error = 'admin_control_load_failed']) {
    if (!mounted) return;
    _deadline?.cancel();
    setState(() {
      _error = error;
      _ready = false;
      _web = null;
    });
  }

  bool _isCurrent(InAppWebViewController web) =>
      mounted && identical(_web?.platform, web.platform);

  bool _isAdminOrigin(Uri? url, Uri admin) =>
      url != null &&
      url.scheme == admin.scheme &&
      url.host == admin.host &&
      url.port == admin.port;

  Future<void> _checkPage(InAppWebViewController web) async {
    if (!_isCurrent(web) || _ready || _checkingPage || _bootstrapPending) {
      return;
    }
    _checkingPage = true;
    try {
      while (_isCurrent(web) && !_ready) {
        try {
          final state = await web.evaluateJavascript(
            source:
                '''
              (() => {
                if (location.origin !== ${jsonEncode(_url!.origin)}) return "loading";
                if ($_operatorSession && location.pathname === "/login") return "rejected";
                const content = location.pathname === "/login"
                  ? document.querySelector("form input[type=password]")
                  : document.querySelector("#app > *");
                if (content && content.getClientRects().length) {
                  if ($_operatorSession && (sessionStorage.getItem("pos_setup_view") !== "1" ||
                      !sessionStorage.getItem("mf_token"))) return "rejected";
                  return "ready";
                }
                return document.body?.childElementCount === 0 && document.body.innerText.trim()
                  ? "rejected" : "loading";
              })()
            ''',
          );
          if (!_isCurrent(web)) return;
          if (state == 'ready') {
            _deadline?.cancel();
            setState(() => _ready = true);
            return;
          }
          if (state == 'rejected') {
            if (_operatorSession) {
              _loadFailed('admin_control_handoff_failed');
            } else {
              _startupFailed();
            }
            return;
          }
        } catch (_) {
          // The browser can replace the document during navigation.
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } finally {
      if (_isCurrent(web)) _checkingPage = false;
    }
  }

  Widget _browser(Uri origin) {
    final attempt = _attempt;
    final code = _code;
    final marker = widget.openPosProfiles ? 'pos_setup' : 'pos_control';
    final catalog = widget.catalogPage;
    final destination = catalog == null ? origin : origin.resolve(catalog.path);
    final url = _login
        ? origin.resolve(
            widget.openPosProfiles ? '/login?next=posProfiles' : '/login',
          )
        : widget.openPosProfiles
        ? origin.resolve('/selling/pos-profiles')
        : destination;
    final entry = WebUri(
      (code == null ? url : url.replace(fragment: marker)).toString(),
    );
    // Older Android WebViews need a same-origin document to initialize the tab
    // before the Control router reads sessionStorage.
    final androidStart = _androidBootstrap
        ? InAppWebViewInitialData(
            baseUrl: WebUri('${url.origin}/'),
            data: '<!doctype html><html><body></body></html>',
          )
        : null;
    final prepareSession =
        '''
      sessionStorage.setItem("pos_setup_view", "1");
      sessionStorage.removeItem("mf_token");
      sessionStorage.removeItem("pos_setup_code");
      ${code == null ? '' : 'sessionStorage.setItem("pos_setup_code", ${jsonEncode(code)});'}
    ''';
    return InAppWebView(
      key: ValueKey(_attempt),
      webViewEnvironment: _environment,
      initialUserScripts: androidStart != null
          ? null
          : UnmodifiableListView([
              UserScript(
                injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                allowedOriginRules: {url.origin},
                forMainFrameOnly: true,
                source:
                    '''
            if (window === window.top && location.origin === ${jsonEncode(url.origin)}
                && location.pathname === ${jsonEncode(url.path.isEmpty ? '/' : url.path)}
                && location.hash === ${jsonEncode(code == null ? '' : '#$marker')}) {
              $prepareSession
            }
          ''',
              ),
            ]),
      initialData: androidStart,
      initialUrlRequest: androidStart == null ? URLRequest(url: entry) : null,
      initialSettings: InAppWebViewSettings(
        // Keep Windows asset caches for authenticated POS opens. Admin's
        // embedded session stays in sessionStorage for this WebView only.
        incognito: Platform.isWindows && !_operatorSession,
        javaScriptBridgeEnabled: false,
        domStorageEnabled: true,
        allowContentAccess: false,
        allowFileAccess: false,
        useShouldOverrideUrlLoading: true,
        isInspectable: false,
      ),
      onWebViewCreated: (web) {
        if (mounted && attempt == _attempt && _error == null) _web = web;
      },
      onUpdateVisitedHistory: (web, next, _) {
        if (_isCurrent(web) &&
            _operatorSession &&
            next?.path == '/login' &&
            _isAdminOrigin(next, origin)) {
          _loadFailed('admin_control_handoff_failed');
        }
      },
      onPageCommitVisible: (web, _) => unawaited(_checkPage(web)),
      onLoadStop: (web, next) async {
        if (!_isCurrent(web)) return;
        if (_operatorSession &&
            next?.path == '/login' &&
            _isAdminOrigin(next, origin)) {
          _loadFailed('admin_control_handoff_failed');
          return;
        }
        if (_ready) return;
        if (_bootstrapPending) {
          _bootstrapPending = false;
          try {
            final started = await web.evaluateJavascript(
              source:
                  '''
              (() => {
                if (window !== window.top || location.origin !== ${jsonEncode(url.origin)}) return false;
                $prepareSession
                location.replace(${jsonEncode(entry.toString())});
                return true;
              })()
            ''',
            );
            if (started == false && _isCurrent(web)) _loadFailed();
          } catch (_) {
            if (_isCurrent(web)) _loadFailed();
          }
          return;
        }
        await _checkPage(web);
      },
      shouldOverrideUrlLoading: (_, action) async {
        if (!action.isForMainFrame || _isAdminOrigin(action.request.url, url)) {
          return NavigationActionPolicy.ALLOW;
        }
        return NavigationActionPolicy.CANCEL;
      },
      onProgressChanged: (web, value) {
        if (_isCurrent(web) && !_ready && value != _progress) {
          setState(() => _progress = value);
        }
      },
      onReceivedError: (web, request, error) {
        if (_isCurrent(web) &&
            request.isForMainFrame == true &&
            error.type != WebResourceErrorType.CANCELLED) {
          _loadFailed();
        }
      },
      onReceivedHttpError: (web, request, response) {
        if (_isCurrent(web) &&
            request.isForMainFrame == true &&
            (response.statusCode ?? 0) >= 400) {
          _loadFailed();
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _back();
    },
    child: Column(
      children: [
        ListTile(
          leading: IconButton(
            icon: const BackButtonIcon(),
            tooltip: 'back'.tr,
            onPressed: _back,
          ),
          title: Text((widget.catalogPage?.title ?? 'admin_control').tr),
          trailing: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'close'.tr,
            onPressed: widget.onClose,
          ),
        ),
        if (_url != null && _error == null && !_ready)
          LinearProgressIndicator(
            value: _progress == 0 || _progress == 100 ? null : _progress / 100,
          ),
        Expanded(
          child: _url == null
              ? Center(
                  child: Text(
                    'admin_control_unconfigured'.tr,
                    textAlign: TextAlign.center,
                  ),
                )
              : _error != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error!.tr, textAlign: TextAlign.center),
                      if (_error != 'admin_control_sign_in') ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: () => _restart(login: _login),
                          icon: const Icon(Icons.refresh),
                          label: Text('retry'.tr),
                        ),
                      ],
                    ],
                  ),
                )
              : _preparing
              ? const SizedBox.shrink()
              : Stack(
                  fit: StackFit.expand,
                  children: [
                    _browser(_url),
                    if (_operatorSession && !_ready)
                      ColoredBox(color: Theme.of(context).colorScheme.surface),
                  ],
                ),
        ),
      ],
    ),
  );
}
