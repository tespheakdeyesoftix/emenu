import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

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
    this.onRetry,
    this.catalogPage,
  });

  final VoidCallback onClose;
  final bool openPosProfiles;
  final String? setupCode;
  final VoidCallback? onRetry;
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
  InAppWebViewController? _web;
  Timer? _deadline;
  bool _preparing = true;
  bool _androidBootstrap = false;
  bool _ready = false;
  late bool _login = widget.setupCode == null;
  bool _failed = false;
  bool _openCatalogAfterLogin = false;
  int _progress = 0;

  @override
  void initState() {
    super.initState();
    _openCatalogAfterLogin = _login && widget.catalogPage != null;
    if (_url != null) _start();
  }

  Future<void> _start() async {
    _androidBootstrap = Platform.isAndroid;
    try {
      if (Platform.isWindows && _environment == null) {
        // The installed EXE may be read-only. WebView2 needs a writable profile.
        final root = await getApplicationSupportDirectory();
        final directory = await Directory('${root.path}/AdminControlWebView')
            .create(recursive: true);
        final environment = await WebViewEnvironment.create(
          settings: WebViewEnvironmentSettings(userDataFolder: directory.path),
        ).timeout(const Duration(seconds: 30));
        if (!mounted) {
          await environment.dispose();
          return;
        }
        _environment = environment;
      }
      if (!mounted) return;
      setState(() => _preparing = false);
      _deadline = Timer(const Duration(seconds: 35), _startupFailed);
    } catch (_) {
      _loadFailed();
    }
  }

  void _restart({required bool login}) {
    _deadline?.cancel();
    setState(() {
      _login = login;
      _web = null;
      _ready = false;
      _failed = false;
      _preparing = true;
      _progress = 0;
      _openCatalogAfterLogin = login && widget.catalogPage != null;
    });
    _start();
  }

  void _startupFailed() {
    if (!mounted || _ready || _failed) return;
    if (!_login && _web != null) {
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
    if (!_failed && web != null && await web.canGoBack()) {
      if (mounted) await web.goBack();
    } else if (mounted) {
      widget.onClose();
    }
  }

  void _loadFailed() {
    if (!mounted) return;
    _deadline?.cancel();
    setState(() {
      _failed = true;
      _web = null;
    });
  }

  bool _isCurrent(InAppWebViewController web) =>
      mounted && identical(_web?.platform, web.platform);

  Widget _browser(Uri origin) {
    final code = _login ? null : widget.setupCode;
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
    // Android shares local storage across WebViews. Prepare this tab before
    // the Control router reads credentials, even on older Android WebViews.
    final androidStart = Platform.isAndroid
        ? InAppWebViewInitialData(
            baseUrl: WebUri('${url.origin}/'),
            data: '<!doctype html><html><body></body></html>',
          )
        : null;
    return InAppWebView(
      key: ValueKey(_login),
      webViewEnvironment: _environment,
      initialUserScripts: Platform.isAndroid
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
              ${code == null ? 'sessionStorage.setItem("pos_setup_view", "1"); sessionStorage.removeItem("mf_token");' : 'sessionStorage.setItem("pos_setup_code", ${jsonEncode(code)});'}
            }
          ''',
              ),
            ]),
      initialData: androidStart,
      initialUrlRequest: androidStart == null ? URLRequest(url: entry) : null,
      initialSettings: InAppWebViewSettings(
        incognito: Platform.isWindows,
        javaScriptBridgeEnabled: false,
        domStorageEnabled: true,
        allowContentAccess: false,
        allowFileAccess: false,
        useShouldOverrideUrlLoading: true,
        isInspectable: false,
      ),
      onWebViewCreated: (web) => _web = web,
      onUpdateVisitedHistory: (web, next, _) async {
        if (!_isCurrent(web) ||
            !_openCatalogAfterLogin ||
            next == null ||
            next.scheme != origin.scheme ||
            next.host != origin.host ||
            next.port != origin.port ||
            const {'/login', '/workspace-unavailable'}.contains(next.path) ||
            (Platform.isAndroid && _androidBootstrap)) {
          return;
        }
        _openCatalogAfterLogin = false;
        if (next.path != destination.path) {
          try {
            await web.loadUrl(
              urlRequest: URLRequest(url: WebUri(destination.toString())),
            );
          } catch (_) {
            if (_isCurrent(web)) _loadFailed();
          }
        }
      },
      onLoadStop: (web, _) async {
        if (!_isCurrent(web) || _ready) return;
        if (_androidBootstrap) {
          _androidBootstrap = false;
          try {
            await web.evaluateJavascript(
              source:
                  '''
              localStorage.removeItem("mf_token");
              sessionStorage.setItem("pos_setup_view", "1");
              sessionStorage.removeItem("mf_token");
              ${code == null ? '' : 'sessionStorage.setItem("pos_setup_code", ${jsonEncode(code)});'}
              location.replace(${jsonEncode(entry.toString())});
            ''',
            );
          } catch (_) {
            if (_isCurrent(web)) _loadFailed();
          }
          return;
        }
        // The document can finish loading before Vue mounts or redeems the
        // grant. A completed navigation alone can still be a blank screen.
        while (_isCurrent(web) && !_ready) {
          try {
            final state = await web.evaluateJavascript(
              source: '''
              (() => {
                const content = location.pathname === "/login"
                  ? document.querySelector("form input[type=password]")
                  : document.querySelector("#app > *");
                if (content && content.getClientRects().length) return "ready";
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
              _startupFailed();
              return;
            }
          } catch (_) {
            // A redirect can replace the document during evaluation.
          }
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      },
      shouldOverrideUrlLoading: (_, action) async {
        final next = action.request.url;
        if (!action.isForMainFrame ||
            (next != null &&
                next.scheme == url.scheme &&
                next.host == url.host &&
                next.port == url.port)) {
          return NavigationActionPolicy.ALLOW;
        }
        return NavigationActionPolicy.CANCEL;
      },
      onProgressChanged: (_, value) {
        if (mounted && value != _progress) setState(() => _progress = value);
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
        if (_url != null && !_failed && !_ready)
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
              : _failed
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'admin_control_load_failed'.tr,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: !_login && widget.onRetry != null
                            ? widget.onRetry
                            : () => _restart(login: _login),
                        icon: const Icon(Icons.refresh),
                        label: Text('retry'.tr),
                      ),
                    ],
                  ),
                )
              : _preparing
              ? const SizedBox.shrink()
              : _browser(_url),
        ),
      ],
    ),
  );
}
