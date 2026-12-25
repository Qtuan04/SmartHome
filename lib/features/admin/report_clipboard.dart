import 'package:flutter/services.dart';

Future<String> exportConfiguration(String content) async {
  await Clipboard.setData(ClipboardData(text: content));
  return 'Đã sao chép cấu hình JSON vào bộ nhớ tạm.';
}

Future<String> exportReport(String csv) async {
  await Clipboard.setData(ClipboardData(text: csv));
  return 'Đã sao chép CSV vào bộ nhớ tạm.';
}
