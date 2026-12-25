import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../../core/config/backend_config.dart';
import 'xiaozhi_memory.dart';

Widget xiaozhiWebView(String scope) => _AssistantFrame(scope);

class _AssistantFrame extends StatefulWidget {
  const _AssistantFrame(this.scope);
  final String scope;

  @override
  State<_AssistantFrame> createState() => _AssistantFrameState();
}

class _AssistantFrameState extends State<_AssistantFrame> {
  StreamSubscription<web.MessageEvent>? subscription;

  @override
  void dispose() {
    subscription?.cancel();
    super.dispose();
  }

  void connectMemory(web.HTMLIFrameElement frame) {
    final origin = web.window.location.origin;
    final endpoint = Uri.parse(resolveBackendUrl()).resolve('/xiaozhi/history');
    subscription?.cancel();
    subscription = web.window.onMessage.listen((event) async {
      if (event.origin != origin || event.source != frame.contentWindow) return;
      final raw = event.data.dartify();
      if (raw is! String) return;
      await handleXiaozhiMessage(raw, widget.scope, endpoint, (data) {
        if (mounted) {
          frame.contentWindow?.postMessage(jsonEncode(data).toJS, origin.toJS);
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) => HtmlElementView.fromTagName(
    tagName: 'iframe',
    onElementCreated: (element) {
      final frame = element as web.HTMLIFrameElement;
      connectMemory(frame);
      frame.src = Uri(
        path: 'xiaozhi.html',
        queryParameters: {'backend': resolveBackendUrl()},
        fragment: widget.scope,
      ).toString();
      frame.title = 'Trò chuyện với Trợ lý AI';
      frame.allow = 'microphone; autoplay';
      frame.style.border = '0';
    },
  );
}
