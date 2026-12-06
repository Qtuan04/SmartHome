const sceneDevices = ['light', 'fan'];

bool sceneHasTimer(
        Map<String, dynamic> scene, String device, String direction) =>
    scene['${device}_${direction}_at_minute'] is int ||
    (scene['${device}_${direction}_timer_s'] is num &&
        (scene['${device}_${direction}_timer_s'] as num) > 0);

/// Resolve saved wall-clock choices when Run is pressed, never when saved.
Map<String, dynamic> sceneCommand(Map<String, dynamic> scene, DateTime now) {
  final command = Map<String, dynamic>.of(scene);
  for (final device in sceneDevices) {
    final times = <String, int>{};
    for (final direction in ['on', 'off']) {
      final key = '${device}_${direction}_timer_s';
      final clockKey = '${device}_${direction}_at_minute';
      final clock = command.remove(clockKey);
      var seconds = command[key];
      if (clock != null) {
        if (clock is! int || clock < 0 || clock >= 1440) {
          throw const FormatException('Giờ hẹn không hợp lệ.');
        }
        var target =
            DateTime(now.year, now.month, now.day, clock ~/ 60, clock % 60);
        if (!target.isAfter(now)) {
          target = DateTime(
              now.year, now.month, now.day + 1, clock ~/ 60, clock % 60);
        }
        seconds = (target.difference(now).inMilliseconds / 1000).ceil();
        command[key] = seconds;
      }
      if (seconds != null &&
          (seconds is! int || seconds < 0 || seconds > 86400)) {
        throw const FormatException('Thời gian hẹn phải từ 1 đến 1440 phút.');
      }
      if (seconds is int && seconds > 0) times[direction] = seconds;
    }
    if (times.containsKey('on') &&
        times.containsKey('off') &&
        times['off']! <= times['on']!) {
      throw FormatException(
          '${device == 'light' ? 'Đèn phòng' : 'Quạt'}: hẹn tắt phải sau hẹn bật.');
    }
    if (times.isNotEmpty) {
      for (final direction in ['on', 'off']) {
        command.putIfAbsent('${device}_${direction}_timer_s', () => 0);
      }
    }
    if (times.containsKey('on')) {
      command[device] =
          'off'; // Wait for the scheduled start instead of starting immediately.
      if (device == 'fan') command.remove('fan_speed');
    }
  }
  return command;
}
