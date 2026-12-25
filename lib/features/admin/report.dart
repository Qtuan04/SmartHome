String hourlyReport(
  List<Map<String, dynamic>> buckets,
  String scope,
  Object? generated,
) {
  String date(Object? value) =>
      DateTime.tryParse('$value')?.toUtc().toIso8601String() ?? '';
  String quote(String value) => '"${value.replaceAll('"', '""')}"';
  int count(Object? value) => (value as num?)?.toInt() ?? 0;
  final scopeCell = quote(
    RegExp(r'^\s*[=+@-]|^[\t\r\n]').hasMatch(scope) ? "'$scope" : scope,
  );
  final timestamp = date(generated);
  return [
    'Phạm vi,Thời điểm tạo (UTC),Đầu giờ (UTC),Bản tin,Cảnh báo',
    for (final row in buckets)
      [
        scopeCell,
        timestamp,
        date(row['bucket']),
        count(row['messages']),
        count(row['alerts']),
      ].join(','),
  ].join('\r\n');
}
