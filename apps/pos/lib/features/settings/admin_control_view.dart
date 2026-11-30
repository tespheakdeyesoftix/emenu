import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:get/get.dart';

class AdminControlView extends StatefulWidget {
  const AdminControlView({
    super.key,
    required this.onClose,
    this.openPosProfiles = false,
    this.setupCode,
    this.onRetry,
  });

  final VoidCallback onClose;
  final bool openPosProfiles;
  final String? setupCode;
  final VoidCallback? onRetry;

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
  late final _url = widget.openPosProfiles
      ? AdminControlView.configuredUrl()?.resolve('/selling/pos-profiles')
      : AdminControlView.configuredUrl();
  InAppWebViewController? _web;
  bool _failed = false;
  int _progress = 0;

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
    setState(() {
      _failed = true;
      _web = null;
    });
  }

  Widget _browser(Uri url) {
    final code = widget.setupCode;
    final marker = widget.openPosProfiles ? 'pos_setup' : 'pos_control';
    final entry = WebUri(
      (code != null ? url.replace(fragment: marker) : url).toString(),
    );
    // The Android WebView shares origin storage across WebView instances.
    // Start a fresh Control login before loading its SPA on a shared till.
    final androidStart = Platform.isAndroid
        ? InAppWebViewInitialData(
            baseUrl: WebUri('${url.origin}/'),
            data:
                '<!doctype html><script>localStorage.removeItem("mf_token");'
                'location.replace(${jsonEncode(entry.toString()).replaceAll('<', r'\u003c')});</script>',
          )
        : null;
    return InAppWebView(
      initialUserScripts: code == null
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
                && location.hash === "#$marker") {
              sessionStorage.setItem("pos_setup_code", ${jsonEncode(code)});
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
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame == true &&
            error.type != WebResourceErrorType.CANCELLED) {
          _loadFailed();
        }
      },
      onReceivedHttpError: (_, request, response) {
        if (request.isForMainFrame == true &&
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
          title: Text('admin_control'.tr),
          trailing: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'close'.tr,
            onPressed: widget.onClose,
          ),
        ),
        if (_url != null && !_failed && _progress < 100)
          LinearProgressIndicator(
            value: _progress == 0 ? null : _progress / 100,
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
                        onPressed:
                            widget.onRetry ??
                            () => setState(() {
                              _failed = false;
                              _progress = 0;
                            }),
                        icon: const Icon(Icons.refresh),
                        label: Text('retry'.tr),
                      ),
                    ],
                  ),
                )
              : _browser(_url),
        ),
      ],
    ),
  );
}
