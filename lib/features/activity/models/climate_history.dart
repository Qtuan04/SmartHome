class ClimateHour {
  final String device;
  final DateTime time;
  double temperatureSum, humiditySum;
  int count;

  ClimateHour(this.device, this.time, this.temperatureSum, this.humiditySum,
      this.count);

  factory ClimateHour.reading(
      String device, DateTime time, double temperature, double humidity) {
    final utc = time.toUtc();
    return ClimateHour(
        device,
        DateTime.utc(utc.year, utc.month, utc.day, utc.hour),
        temperature,
        humidity,
        1);
  }

  String get key => '$device/${time.toUtc().toIso8601String()}';
  double get temperature => temperatureSum / count;
  double get humidity => humiditySum / count;
  void add(double temperature, double humidity) {
    temperatureSum += temperature;
    humiditySum += humidity;
    count++;
  }

  Map<String, dynamic> toJson() => {
        'device': device,
        'time': time.toUtc().toIso8601String(),
        't': temperatureSum,
        'h': humiditySum,
        'n': count,
      };

  static ClimateHour? fromJson(Map value) {
    final time = DateTime.tryParse(value['time']?.toString() ?? '');
    final t = value['t'], h = value['h'], n = value['n'];
    if (value['device'] is! String ||
        time == null ||
        t is! num ||
        h is! num ||
        n is! int ||
        n <= 0 ||
        !t.isFinite ||
        !h.isFinite ||
        h / n < 0 ||
        h / n > 100) {
      return null;
    }
    return ClimateHour(
        value['device'], time.toUtc(), t.toDouble(), h.toDouble(), n);
  }
}

class ClimatePoint {
  final int bucket;
  final double? value;
  final int samples;
  const ClimatePoint(this.bucket, this.value, this.samples);
}

/// Missing periods remain null: absence is never plotted as zero.
List<ClimatePoint> climatePoints(
    Iterable<ClimateHour> history, String? device, DateTime date,
    {required bool monthly, required bool humidity}) {
  final size = monthly ? DateTime(date.year, date.month + 1, 0).day : 24;
  final sums = List<double>.filled(size, 0);
  final counts = List<int>.filled(size, 0);
  for (final hour in history) {
    final local = hour.time.toLocal();
    if (hour.device != device ||
        local.year != date.year ||
        local.month != date.month ||
        (!monthly && local.day != date.day)) {
      continue;
    }
    final index = monthly ? local.day - 1 : local.hour;
    sums[index] += humidity ? hour.humiditySum : hour.temperatureSum;
    counts[index] += hour.count;
  }
  return List.generate(
      size,
      (index) => ClimatePoint(
          monthly ? index + 1 : index,
          counts[index] == 0 ? null : sums[index] / counts[index],
          counts[index]));
}

class ClimateHistoryResult {
  final List<ClimateHour> hours;
  final bool partial;
  const ClimateHistoryResult(this.hours, {this.partial = false});
}
