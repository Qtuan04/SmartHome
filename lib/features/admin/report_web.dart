import 'package:web/web.dart' as web;

Future<String> exportConfiguration(String content) async {
  web.HTMLAnchorElement()
    ..href =
        'data:application/json;charset=utf-8,${Uri.encodeComponent(content)}'
    ..download = 'Smart Home-config-${DateTime.now().millisecondsSinceEpoch}.json'
    ..click();
  return 'Đã yêu cầu tải bản sao cấu hình JSON.';
}

Future<String> exportReport(String csv) async {
  web.HTMLAnchorElement()
    ..href = 'data:text/csv;charset=utf-8,${Uri.encodeComponent('\uFEFF$csv')}'
    ..download = 'Smart Home-${DateTime.now().millisecondsSinceEpoch}.csv'
    ..click();
  return 'Đã gửi yêu cầu tải CSV cho trình duyệt.';
}
