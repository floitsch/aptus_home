// Copyright (C) 2026 Toit contributors.

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Credentials captured from a WebView login form submission.
class CapturedCredentials {
  final String baseUrl;
  final String username;
  final String password;

  CapturedCredentials({
    required this.baseUrl,
    required this.username,
    required this.password,
  });
}

/// Presents the real Aptus login page inside a WebView so Android autofill
/// (Google Password Manager) can fill and save credentials for the real
/// domain. When the user submits the form, intercepts the values via a JS
/// hook and returns them — we then re-use the regular HTTP client for the
/// actual session.
class WebViewLoginPage extends StatefulWidget {
  final String baseUrl;

  const WebViewLoginPage({super.key, required this.baseUrl});

  @override
  State<WebViewLoginPage> createState() => _WebViewLoginPageState();
}

class _WebViewLoginPageState extends State<WebViewLoginPage> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _handled = false;

  // JS hook: intercept form submit and forward the field values back to Dart.
  static const _captureJs = r'''
    (function() {
      if (window.__aptusHooked) return;
      window.__aptusHooked = true;
      function hookForms() {
        var forms = document.getElementsByTagName('form');
        for (var i = 0; i < forms.length; i++) {
          forms[i].addEventListener('submit', function() {
            try {
              var u = document.querySelector('input[name="UserName"], input[name="Username"], input[type="text"]');
              var p = document.querySelector('input[name="Password"], input[type="password"]');
              if (u && p && window.AptusCapture) {
                window.AptusCapture.postMessage(JSON.stringify({u: u.value, p: p.value}));
              }
            } catch (err) {}
          }, true);
        }
      }
      if (document.readyState === 'loading') {
        document.addEventListener('DOMContentLoaded', hookForms);
      } else {
        hookForms();
      }
    })();
  ''';

  String? _capturedUsername;
  String? _capturedPassword;

  @override
  void initState() {
    super.initState();

    final params = WebViewPlatform.instance is AndroidWebViewPlatform
        ? AndroidWebViewControllerCreationParams()
        : const PlatformWebViewControllerCreationParams();

    final controller = WebViewController.fromPlatformCreationParams(params);
    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'AptusCapture',
        onMessageReceived: (msg) {
          final text = msg.message;
          final uMatch = RegExp(r'"u":"([^"]*)"').firstMatch(text);
          final pMatch = RegExp(r'"p":"([^"]*)"').firstMatch(text);
          _capturedUsername = uMatch?.group(1);
          _capturedPassword = pMatch?.group(1);
        },
      )
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (url) async {
          if (mounted) setState(() => _loading = false);
          await controller.runJavaScript(_captureJs);
          _maybeFinish(url);
        },
      ))
      ..loadRequest(Uri.parse(
          '${widget.baseUrl}/AptusPortal/Account/Login?ReturnUrl=%2fAptusPortal%2f'));

    if (controller.platform is AndroidWebViewController) {
      (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    _controller = controller;
  }

  void _maybeFinish(String url) {
    if (_handled) return;
    // We consider login complete when we navigate away from the login page
    // AND we have captured credentials from the form submit.
    if (url.contains('/Account/Login')) return;
    final u = _capturedUsername;
    final p = _capturedPassword;
    if (u == null || p == null || u.isEmpty || p.isEmpty) return;

    _handled = true;
    Navigator.of(context).pop(CapturedCredentials(
      baseUrl: widget.baseUrl,
      username: u,
      password: p,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Login'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}
