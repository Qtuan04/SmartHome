import 'dart:async';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'models/climate_history.dart';
import 'models/activity_history.dart';
import 'activity_group_history.dart';
import '../../core/services/smart_home_service.dart';
import '../../core/services/supabase_service.dart';

typedef ClimateHistoryLoader = Future<ClimateHistoryResult> Function(
    String device, DateTime start, DateTime end);

class ActivityPanel extends StatefulWidget {
  final SmartHome home;
  final ClimateHistoryLoader? historyLoader;
  final ActivityHistoryLoader? activityLoader;
  const ActivityPanel(
      {super.key, required this.home, this.historyLoader, this.activityLoader});
  @override
  State<ActivityPanel> createState() => _ActivityPanelState();
}

class _ActivityPanelState extends State<ActivityPanel> {
  String group = 'climate';
  bool humidity = false, monthly = false, loading = false, partial = false;
  DateTime date = DateUtils.dateOnly(DateTime.now());
  String? historyError, requestKey;
  int requestVersion = 0;
  List<ClimateHour> serverHours = [];
  Timer? refresh;
  bool bridgeWasReachable = false;
  SmartHome get home => widget.home;
  static const blue = Color(0xFF60A5FA), teal = Color(0xFF2DD4BF);

  @override
  void initState() {
    super.initState();
    date = home.activityDate;
    monthly = home.activityMonthly;
    group = home.activityGroup;
    bridgeWasReachable = home.bridgeReachable;
    home.addListener(onHomeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) loadHistory();
    });
    refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = DateTime.now();
      if (!loading &&
          group == 'climate' &&
          date.year == now.year &&
          date.month == now.month &&
          (monthly || date.day == now.day)) {
        unawaited(loadHistory(force: true));
      }
    });
  }

  @override
  void didUpdateWidget(covariant ActivityPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.home != home) {
      oldWidget.home.removeListener(onHomeChanged);
      home.addListener(onHomeChanged);
      requestKey = null;
      requestVersion++;
      serverHours = [];
      loading = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) loadHistory();
      });
    }
  }

  @override
  void dispose() {
    requestVersion++;
    refresh?.cancel();
    home.removeListener(onHomeChanged);
    super.dispose();
  }

  void onHomeChanged() {
    final recovered = !bridgeWasReachable && home.bridgeReachable;
    bridgeWasReachable = home.bridgeReachable;
    if (recovered && !loading) unawaited(loadHistory(force: true));
    if (!DateUtils.isSameDay(date, home.activityDate) ||
        monthly != home.activityMonthly ||
        group != home.activityGroup) {
      setState(() {
        date = home.activityDate;
        monthly = home.activityMonthly;
        group = home.activityGroup;
      });
      loadHistory();
    }
    if (home.device != null &&
        !(requestKey?.startsWith('${home.device}/') ?? false)) {
      loadHistory();
    }
  }

  Future<void> loadHistory({bool force = false}) async {
    final device = home.device;
    if (device == null ||
        (widget.historyLoader == null && !SupabaseService.isInitialized)) {
      return;
    }
    final start =
        monthly ? DateTime(date.year, date.month) : DateUtils.dateOnly(date);
    final end = monthly
        ? DateTime(date.year, date.month + 1)
        : DateTime(date.year, date.month, date.day + 1);
    final key =
        '$device/${start.toIso8601String()}/${monthly ? 'month' : 'day'}';
    if (!force && requestKey == key) return;
    final samePeriod = requestKey == key;
    requestKey = key;
    final version = ++requestVersion;
    setState(() {
      loading = true;
      historyError = null;
      partial = false;
      if (!samePeriod) serverHours = [];
    });
    try {
      final result = await (widget.historyLoader?.call(device, start, end) ??
          SupabaseService.getClimateHistory(
              device: device,
              start: start,
              end: end,
              isCurrent: () => mounted && version == requestVersion));
      if (!mounted || version != requestVersion) return;
      setState(() {
        serverHours = result.hours;
        partial = result.partial;
        loading = false;
      });
      home.mergeClimateHistory(result.hours.where((hour) => !hour.time
          .isBefore(DateTime.now().subtract(const Duration(days: 62)))));
      unawaited(home.savePreferences());
    } catch (_) {
      if (!mounted || version != requestVersion) return;
      setState(() {
        loading = false;
        historyError =
            'Chưa tải được lịch sử máy chủ. Đang dùng dữ liệu đã lưu trên máy.';
      });
    }
  }

  Widget panel(Widget child, {Color? tint}) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        gradient: tint == null
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                    Color.alphaBlend(tint.withValues(alpha: 0.22),
                        Theme.of(context).colorScheme.surface),
                    Color.alphaBlend(tint.withValues(alpha: 0.04),
                        Theme.of(context).colorScheme.surface),
                  ]),
        border: Border.all(color: (tint ?? Colors.grey).withValues(alpha: 0.2)),
        borderRadius: BorderRadius.circular(24),
      ),
      child: child);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: home,
      builder: (_, __) =>
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final item in [
                ('climate', 'Cảm biến nhiệt độ', Icons.thermostat_outlined),
                ('devices', 'Thiết bị', Icons.power_outlined),
                ('safety', 'An toàn', Icons.local_fire_department_outlined),
                ('access', 'Ra vào', Icons.door_front_door_outlined),
              ])
                ChoiceChip(
                    showCheckmark: false,
                    avatar: Icon(item.$3, size: 17),
                    label: Text(item.$2),
                    selected: group == item.$1,
                    onSelected: (_) => home.setActivityGroup(item.$1)),
            ]),
            const SizedBox(height: 18),
            if (home.useBridge &&
                home.bridgeChecked &&
                ((!home.bridgeReachable && !home.historyStorageFresh) ||
                    (home.bridgeReachable &&
                        (home.bridgeStatus['database_error'] != null ||
                            home.bridgeStatus['mqtt_connected'] == false))))
              panel(
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.cloud_off_outlined,
                    color: Colors.orange, size: 20),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(
                        !home.bridgeReachable
                            ? 'Chưa xác nhận được dữ liệu mới trên Supabase. Kiểm tra kết nối mạng và bộ thu nền; lịch sử đã lưu vẫn xem được.'
                            : home.bridgeStatus['database_error'] != null
                                ? 'Chưa lưu được Supabase. Bộ thu đang giữ dữ liệu để thử lại.'
                                : 'Bộ thu chưa kết nối MQTT. Chưa nhận được dữ liệu mới để lưu.',
                        style: const TextStyle(fontSize: 12, height: 1.5))),
                IconButton(
                    tooltip: 'Kiểm tra lưu lịch sử',
                    onPressed: () => home.refreshBridgeStatus(),
                    icon: const Icon(Icons.refresh, size: 20)),
              ])),
            if (group == 'climate') ...climate() else ...eventGroup(),
          ]));

  List<Widget> climate() {
    final combined = {for (final hour in serverHours) hour.key: hour};
    for (final hour in home.climateHistory.values) {
      if (combined[hour.key] == null ||
          combined[hour.key]!.count < hour.count) {
        combined[hour.key] = hour;
      }
    }
    final points = climatePoints(combined.values, home.device, date,
        monthly: monthly, humidity: humidity);
    final available = points.where((point) => point.value != null).toList();
    final samples = available.fold<int>(0, (sum, point) => sum + point.samples);
    final average = samples == 0
        ? null
        : available.fold<double>(
                0, (sum, point) => sum + point.value! * point.samples) /
            samples;
    final live = !monthly &&
        DateUtils.isSameDay(date, DateTime.now()) &&
        home.fresh('esp32/dht22/data');
    final current =
        live ? home.data[humidity ? 'hum_pct' : 'temp_c'] as num? : average;
    final unit = humidity ? '%' : '°C';
    final tint = humidity ? const Color(0xFF38BDF8) : blue;
    String liveLabel(String key, String unit) =>
        home.fresh('esp32/dht22/data') && home.data[key] is num
            ? '${(home.data[key] as num).toStringAsFixed(1)}$unit'
            : '—';
    final cards = <Widget>[
      panel(
          Column(children: [
            Row(children: [
              for (final isHumidity in [false, true])
                Expanded(
                    child: Padding(
                        padding: EdgeInsets.only(right: isHumidity ? 0 : 8),
                        child: TextButton(
                          style: TextButton.styleFrom(
                              backgroundColor: humidity == isHumidity
                                  ? tint.withValues(alpha: 0.2)
                                  : Colors.transparent,
                              foregroundColor: humidity == isHumidity
                                  ? tint
                                  : Theme.of(context).colorScheme.onSurface,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 12)),
                          onPressed: () =>
                              setState(() => humidity = isHumidity),
                          child: Column(children: [
                            Text(isHumidity ? 'Độ ẩm' : 'Nhiệt độ',
                                style: const TextStyle(fontSize: 13)),
                            const SizedBox(height: 4),
                            Text(
                                isHumidity
                                    ? liveLabel('hum_pct', '%')
                                    : liveLabel('temp_c', '°C'),
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                          ]),
                        ))),
            ]),
            const SizedBox(height: 24),
            Icon(
                humidity
                    ? Icons.water_drop_outlined
                    : Icons.thermostat_outlined,
                size: 30,
                color: tint),
            const SizedBox(height: 8),
            FittedBox(
                child: Text(
                    current == null
                        ? '—'
                        : '${current.toStringAsFixed(1)}$unit',
                    style: const TextStyle(
                        fontSize: 54,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -2))),
            Text(humidity ? 'Độ ẩm xung quanh' : 'Nhiệt độ xung quanh',
                style: const TextStyle(fontSize: 14)),
            const SizedBox(height: 10),
            Text(
                live
                    ? '● Đang cập nhật'
                    : average == null
                        ? 'Chưa có dữ liệu trong khoảng đã chọn'
                        : 'Trung bình dữ liệu đã ghi nhận',
                style:
                    TextStyle(fontSize: 11, color: live ? teal : Colors.grey)),
            const SizedBox(height: 8),
          ]),
          tint: tint),
      panel(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.show_chart, color: tint, size: 18),
          const SizedBox(width: 8),
          Expanded(
              child: Text(humidity ? 'Biểu đồ độ ẩm' : 'Biểu đồ nhiệt độ',
                  style: const TextStyle(fontWeight: FontWeight.w600))),
          IconButton(
              tooltip: 'Tải lại lịch sử',
              icon: const Icon(Icons.refresh, size: 19),
              onPressed: loading ? null : () => loadHistory(force: true)),
        ]),
        if (loading) LinearProgressIndicator(color: tint, minHeight: 2),
        const SizedBox(height: 16),
        if (available.isEmpty)
          const SizedBox(
              height: 180,
              child: Center(
                  child: Text('Chưa có dữ liệu cho khoảng thời gian này.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.grey))))
        else
          SizedBox(height: 210, child: climateChart(points, tint, unit)),
        const SizedBox(height: 12),
        Text(
            monthly
                ? 'Trung bình theo ngày · ngày trống chưa có mẫu'
                : 'Trung bình theo giờ · giờ trống chưa có mẫu',
            style: const TextStyle(fontSize: 10, color: Colors.grey)),
        if (available.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(children: [
            for (final item in [
              (
                'TB thấp nhất',
                available.map((point) => point.value!).reduce(math.min)
              ),
              ('Trung bình', average!),
              (
                'TB cao nhất',
                available.map((point) => point.value!).reduce(math.max)
              ),
            ])
              Expanded(
                  child: Column(children: [
                Text(item.$1,
                    style: const TextStyle(fontSize: 10, color: Colors.grey)),
                const SizedBox(height: 5),
                FittedBox(
                    child: Text('${item.$2.toStringAsFixed(1)}$unit',
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w600))),
              ])),
          ]),
        ],
        const SizedBox(height: 14),
        Row(children: [
          IconButton(
              tooltip: 'Khoảng trước',
              onPressed: () => shiftDate(-1),
              icon: const Icon(Icons.chevron_left)),
          Expanded(
              child: TextButton(
                  onPressed: pickDate,
                  child: Text(monthly
                      ? 'Tháng ${date.month}/${date.year}'
                      : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}'))),
          IconButton(
              tooltip: 'Khoảng sau',
              onPressed: canGoNext ? () => shiftDate(1) : null,
              icon: const Icon(Icons.chevron_right)),
        ]),
        const SizedBox(height: 8),
        SizedBox(
            width: double.infinity,
            child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Ngày')),
                  ButtonSegment(value: true, label: Text('Tháng'))
                ],
                selected: {monthly},
                onSelectionChanged: (selection) {
                  setState(() => monthly = selection.first);
                  home.setActivityPeriod(date, monthly);
                  loadHistory();
                })),
        if (historyError != null)
          Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(historyError!,
                  style: const TextStyle(fontSize: 11, color: Colors.orange))),
        if (partial)
          const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text(
                  'Lịch sử máy chủ chưa tải đầy đủ. Biểu đồ đang kết hợp những mẫu đã tải với dữ liệu lưu trên máy.',
                  style: TextStyle(fontSize: 11, color: Colors.orange))),
      ])),
    ];
    return [
      LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 1000) {
          return Column(
              crossAxisAlignment: CrossAxisAlignment.start, children: cards);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: cards[0]),
          const SizedBox(width: 20),
          Expanded(flex: 2, child: cards[1]),
        ]);
      })
    ];
  }

  Widget climateChart(List<ClimatePoint> points, Color color, String unit) {
    final values = points
        .where((point) => point.value != null)
        .map((point) => point.value!)
        .toList();
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final padding = math.max((high - low) * 0.2, humidity ? 2.0 : 1.0);
    final minY = humidity ? math.max(0.0, low - padding) : low - padding;
    final maxY = humidity ? math.min(100.0, high + padding) : high + padding;
    return LineChart(LineChartData(
      minX: monthly ? 1 : 0,
      maxX: monthly ? points.length.toDouble() : 24,
      minY: minY,
      maxY: maxY,
      borderData: FlBorderData(show: false),
      gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
              color: Colors.grey.withValues(alpha: 0.15), strokeWidth: 1)),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles:
            const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: AxisTitles(
            sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: (maxY - minY) / 4,
                getTitlesWidget: (value, meta) {
                  if ((value - minY).abs() < 0.0001 ||
                      (value - maxY).abs() < 0.0001) {
                    return const SizedBox.shrink();
                  }
                  return Text(value.toStringAsFixed(1),
                      style: const TextStyle(fontSize: 9, color: Colors.grey));
                })),
        bottomTitles: AxisTitles(
            sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 24,
                interval: monthly ? 5 : 6,
                getTitlesWidget: (value, meta) => Padding(
                    padding: const EdgeInsets.only(top: 7),
                    child: Text(
                        monthly ? '${value.toInt()}' : '${value.toInt()}h',
                        style: const TextStyle(
                            fontSize: 9, color: Colors.grey))))),
      ),
      lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
              getTooltipItems: (spots) => spots
                  .map((spot) => LineTooltipItem(
                      '${monthly ? 'Ngày' : 'Giờ'} ${spot.x.toInt()}\n${spot.y.toStringAsFixed(1)}$unit',
                      TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600)))
                  .toList())),
      lineBarsData: [
        LineChartBarData(
          spots: points
              .map((point) => point.value == null
                  ? FlSpot.nullSpot
                  : FlSpot(point.bucket.toDouble(), point.value!))
              .toList(),
          color: color,
          barWidth: 2.5,
          isCurved: false,
          dotData: const FlDotData(show: true),
          belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    color.withValues(alpha: 0.24),
                    color.withValues(alpha: 0.01)
                  ])),
        )
      ],
    ));
  }

  DateTime shifted(int step) => monthly
      ? DateTime(date.year, date.month + step, 1)
      : DateTime(date.year, date.month, date.day + step);
  bool get canGoNext => !shifted(1).isAfter(DateUtils.dateOnly(DateTime.now()));
  void shiftDate(int step) {
    setState(() => date = shifted(step));
    home.setActivityPeriod(date, monthly);
    loadHistory();
  }

  Future<void> pickDate() async {
    final selected = await showDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2020),
        lastDate: DateUtils.dateOnly(DateTime.now()));
    if (selected != null && mounted) {
      setState(() => date = selected);
      home.setActivityPeriod(date, monthly);
      loadHistory();
    }
  }

  List<Widget> eventGroup() => [
        ActivityGroupHistory(
            key: ValueKey(group),
            home: home,
            group: group,
            loader: widget.activityLoader),
      ];
}
