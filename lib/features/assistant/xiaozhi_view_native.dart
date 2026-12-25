import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'xiaozhi_memory.dart';

Widget? xiaozhiWebView(String scope) =>
    defaultTargetPlatform == TargetPlatform.android
    ? _AndroidAssistant(scope)
    : null;

class _AndroidAssistant extends StatefulWidget {
  const _AndroidAssistant(this.scope);

  final String scope;

  @override
  State<_AndroidAssistant> createState() => _AndroidAssistantState();
}

class _AndroidAssistantState extends State<_AndroidAssistant> {
  static const speech = MethodChannel('iothome/assistant');
  final bridgeClient = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
      followRedirects: false,
    ),
  );
  static const backend = String.fromEnvironment(
    'AI_BACKEND_URL',
    defaultValue: kDebugMode ? 'http://127.0.0.1:8787' : '',
  );
  late final Uri page = Uri.parse(backend)
      .resolve('/xiaozhi.html')
      .replace(queryParameters: {'backend': backend}, fragment: widget.scope);
  WebViewController? controller;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    openAssistant();
  }

  @override
  void dispose() {
    final view = controller;
    if (view != null) closeSession(view);
    bridgeClient.close(force: true);
    super.dispose();
  }

  Future<void> closeSession(WebViewController view) async {
    try {
      await view.runJavaScript("window.dispatchEvent(new Event('pagehide'))");
    } on PlatformException {
      // The underlying WebView may already have been detached.
    }
  }

  void showError(String message) {
    if (mounted) {
      setState(() {
        controller = null;
        error = message;
        loading = false;
      });
    }
  }

  Future<void> openAssistant() async {
    setState(() {
      error = null;
      loading = true;
    });
    try {
      if (!page.hasAuthority ||
          (page.scheme != 'https' &&
              !(kDebugMode &&
                  page.scheme == 'http' &&
                  ['127.0.0.1', 'localhost'].contains(page.host)))) {
        showError('Hãy cấu hình địa chỉ backend Xiaozhi cho app Android.');
        return;
      }
      final device = (jsonDecode(widget.scope) as List).last;
      if (device != null) {
        final response = await bridgeClient.getUri(page.resolve('/bridge'));
        final status = response.data;
        if (status is! Map || status['device'] != device) {
          showError('Backend Xiaozhi đang kết nối với ESP32 khác.');
          return;
        }
      }
      if (!mounted) return;
      final view = WebViewController(
        onPermissionRequest: (request) async {
          if (request.types.length == 1 &&
              request.types.contains(
                WebViewPermissionResourceType.microphone,
              ) &&
              (await Permission.microphone.request()).isGranted &&
              mounted) {
            await request.grant();
          } else {
            await request.deny();
          }
        },
      );
      await view.setJavaScriptMode(JavaScriptMode.unrestricted);
      await view.setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) =>
              request.isMainFrame && Uri.tryParse(request.url) == page
              ? NavigationDecision.navigate
              : NavigationDecision.prevent,
          onPageFinished: (_) {
            if (mounted && controller == view) setState(() => loading = false);
          },
          onWebResourceError: (failure) {
            if (failure.isForMainFrame == true && controller == view) {
              showConnectionError();
            }
          },
          onHttpError: (failure) {
            if (failure.request?.uri.path == page.path && controller == view) {
              showConnectionError();
            }
          },
        ),
      );
      await view.addJavaScriptChannel(
        'IotHomeAssistant',
        onMessageReceived: (message) => receive(view, message.message),
      );
      if (!mounted) return;
      setState(() => controller = view);
      await view.loadRequest(page);
    } catch (_) {
      showConnectionError();
    }
  }

  void showConnectionError() => showError(
    'Không mở được Xiaozhi. Kiểm tra backend trên máy tính và kết nối '
    'Android. Nếu dùng cổng USB, chạy adb reverse tcp:8787 tcp:8787.',
  );

  Future<void> receive(WebViewController view, String message) async {
    if (!mounted || controller != view) return;
    void send(Map data) {
      if (mounted && controller == view) {
        view.runJavaScript(
          'window.receiveIotHomeAssistantMessage(${jsonEncode(jsonEncode(data))})',
        );
      }
    }

    if (message == 'xiaozhi-dictate') {
      try {
        send({'dictation': await speech.invokeMethod<String>('dictate')});
      } on PlatformException {
        send({'dictationError': true});
      }
      return;
    }
    if (message.startsWith('xiaozhi-link:')) {
      final url = Uri.tryParse(message.substring('xiaozhi-link:'.length));
      if (url != null &&
          url.hasAuthority &&
          ['https', 'http'].contains(url.scheme)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
      }
      return;
    }
    await handleXiaozhiMessage(
      message,
      widget.scope,
      page.resolve('/xiaozhi/history'),
      send,
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (view != null) WebViewWidget(controller: view),
        if (loading) const Center(child: CircularProgressIndicator()),
        if (error case final message?)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: openAssistant,
                    child: const Text('Thử lại'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
