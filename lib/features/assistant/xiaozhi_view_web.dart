import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import '../../core/config/backend_config.dart';

Widget xiaozhiWebView() => HtmlElementView.fromTagName(
  tagName: 'iframe',
  onElementCreated: (element) {
    final frame = element as web.HTMLIFrameElement;
    frame.src = Uri(
      path: 'xiaozhi.html',
      queryParameters: {'backend': resolveBackendUrl()},
    ).toString();
    frame.title = 'Trò chuyện với Trợ lí AI';
    frame.allow = 'microphone; autoplay';
    frame.style.border = '0';
  },
);
