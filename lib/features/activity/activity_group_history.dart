import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'models/activity_history.dart';
import '../../core/services/smart_home_service.dart';
import '../../core/services/supabase_service.dart';

class ActivityGroupHistory extends StatefulWidget {
  final SmartHome home;
  final String group;
  final ActivityHistoryLoader? loader;
  const ActivityGroupHistory({
    super.key,
    required this.home,
    required this.group,
    this.loader,
  });
  @override
  State<ActivityGroupHistory> createState() => _ActivityGroupHistoryState();
}

class _ActivityGroupHistoryState extends State<ActivityGroupHistory> {
  DateTime date = DateUtils.dateOnly(DateTime.now());
  bool monthly = false, loading = false, cached = false;
  String? error, loadedKey;
  ActivityHistoryData? history;
  String entity = '', accessMetric = 'opened';
  String deviceMetric = 'on_seconds';
  bool warningChart = false;
  String? safetyState;
  bool reloadAfterLoad = false;
  int request = 0;
  Timer? refresh;
  bool bridgeWasReachable = false;
  SmartHome get home => widget.home;
  String get group => widget.group;
  Color get tint => group == 'devices'
      ? const Color(0xFF2DD4BF)
      : group == 'safety'
      ? const Color(0xFFFB923C)
      : const Color(0xFFA78BFA);
  List<(String, String)> get entities => group == 'devices'
      ? [('light', 'Đèn phòng'), ('fan', 'Quạt'), ('porch_light', 'Đèn sân')]
      : group == 'safety'
      ? [('gas', 'Khí gas'), ('fire', 'Lửa')]
      : [('door', 'Cửa chính')];

  @override
  void initState() {
    super.initState();
    date = home.activityDate;
    monthly = home.activityMonthly;
    entity = entities.first.$1;
    bridgeWasReachable = home.bridgeReachable;
    safetyState = '${home.data['gas']}/${home.data['fire']}';
    home.addListener(onHomeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
    refresh = Timer.periodic(const Duration(seconds: 30), (_) {
      final now = DateTime.now();
      if (!loading &&
          date.year == now.year &&
          date.month == now.month &&
          (monthly || date.day == now.day)) {
        load(force: true);
      }
    });
  }

  void onHomeChanged() {
    final nextSafetyState = '${home.data['gas']}/${home.data['fire']}';
    if (group == 'safety' && nextSafetyState != safetyState) {
      safetyState = nextSafetyState;
      if (loading) {
        reloadAfterLoad = true;
      } else {
        unawaited(load(force: true));
      }
    }
    final recovered = !bridgeWasReachable && home.bridgeReachable;
    bridgeWasReachable = home.bridgeReachable;
    if (recovered && !loading) unawaited(load(force: true));
    if (!DateUtils.isSameDay(date, home.activityDate) ||
        monthly != home.activityMonthly) {
      setState(() {
        date = home.activityDate;
        monthly = home.activityMonthly;
      });
      load();
    }
    if (home.device != null &&
        !(loadedKey?.startsWith('${home.device}/') ?? false) &&
        !loading) {
      load();
    }
  }

  @override
  void dispose() {
    request++;
    refresh?.cancel();
    home.removeListener(onHomeChanged);
    super.dispose();
  }

  Future<void> load({bool force = false}) async {
    final device = home.device;
    if (device == null) return;
    final start = monthly
        ? DateTime(date.year, date.month)
        : DateUtils.dateOnly(date);
    final end = monthly
        ? DateTime(date.year, date.month + 1)
        : DateTime(date.year, date.month, date.day + 1);
    final key = '$device/$group/${start.toIso8601String()}/$monthly';
    final samePeriod = key == loadedKey;
    if (!force && samePeriod) return;
    loadedKey = key;
    final version = ++request;
    setState(() {
      loading = true;
      error = null;
      if (!samePeriod) history = null;
      cached = history != null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      dynamic raw = <String, dynamic>{};
      try {
        raw = jsonDecode(prefs.getString(home.preferenceKey('home_activity_cache')) ?? '{}');
      } catch (_) {}
      if (!mounted || version != request) return;
      if (history == null && raw is Map && raw[key] is Map) {
        setState(() {
          history = ActivityHistoryData.fromJson(
            Map<String, dynamic>.from(raw[key]),
          );
          cached = true;
        });
      }
      if (widget.loader == null && !SupabaseService.isInitialized) {
        setState(() => loading = false);
        return;
      }
      Map<String, dynamic>? json;
      final result = widget.loader != null
          ? await widget.loader!(device, group, start, end, monthly)
          : ActivityHistoryData.fromJson(
              json = await SupabaseService.getActivityHistoryJson(
                device,
                group,
                start,
                end,
                monthly,
              ),
            );
      if (!mounted || version != request) return;
      setState(() {
        history = result;
        cached = false;
        loading = false;
      });
      if (json != null) {
        final map = raw is Map
            ? Map<String, dynamic>.from(raw)
            : <String, dynamic>{};
        map.remove(key);
        map[key] = json;
        while (map.length > 8) {
          map.remove(map.keys.first);
        }
        try {
          await prefs.setString(home.preferenceKey('home_activity_cache'), jsonEncode(map));
        } catch (_) {
          /* Server result remains usable when browser storage is full. */
        }
      }
    } catch (_) {
      if (!mounted || version != request) return;
      setState(() {
        loading = false;
        error =
            'Chưa tải được lịch sử. Nếu chưa thiết lập, chạy file SUPABASE_ALL_IN_ONE.sql trong Supabase SQL Editor rồi bấm tải lại.';
      });
    } finally {
      if (mounted && version == request && reloadAfterLoad) {
        reloadAfterLoad = false;
        unawaited(load(force: true));
      }
    }
  }

  Widget panel(Widget child, {bool highlight = false}) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: highlight
          ? Color.alphaBlend(
              tint.withValues(alpha: .09),
              Theme.of(context).colorScheme.surface,
            )
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: tint.withValues(alpha: 0.2)),
    ),
    child: child,
  );
  String count(String key) =>
      history?.metric(entity, key)?.toInt().toString() ?? '—';
  String duration(double? seconds) {
    if (seconds == null) return '—';
    final total = seconds.round();
    if (total < 60) return '$total giây';
    return [
      if (total >= 3600) '${total ~/ 3600} giờ',
      if ((total ~/ 60) % 60 > 0) '${(total ~/ 60) % 60} phút',
      if (total % 60 > 0) '${total % 60} giây',
    ].join(' ');
  }

  String number(double? value) =>
      value == null ? '—' : value.toStringAsFixed(1);
  DateTime shifted(int step) => monthly
      ? DateTime(date.year, date.month + step)
      : DateTime(date.year, date.month, date.day + step);
  void move(int step) {
    setState(() => date = shifted(step));
    home.setActivityPeriod(date, monthly);
    load();
  }

  Future<void> chooseDate() async {
    final next = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(2020),
      lastDate: DateUtils.dateOnly(DateTime.now()),
    );
    if (next != null && mounted) {
      setState(() => date = next);
      home.setActivityPeriod(date, monthly);
      load();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: home,
    builder: (_, __) {
      final title = group == 'devices'
          ? 'Lịch sử thiết bị'
          : group == 'safety'
          ? 'Lịch sử an toàn'
          : 'Lịch sử ra vào';
      final summary = group == 'devices'
          ? [
              (
                'Thời gian bật',
                duration(history?.metric(entity, 'on_seconds')),
              ),
              ('Lần bật', count('on_count')),
              ('Lần tắt', count('off_count')),
            ]
          : group == 'safety'
          ? [
              ('Lượt cảnh báo', count('alerts')),
              (
                'Thời gian cảnh báo',
                duration(history?.metric(entity, 'on_seconds')),
              ),
              ('ADC trung bình', number(history?.metric(entity, 'avg_value'))),
            ]
          : [
              ('Lượt mở', count('opened')),
              ('Thẻ lạ', count('denied')),
              ('Báo động', count('security_alarms')),
            ];
      final points = (history?.series ?? <ActivityBucket>[])
          .where((point) => point.entity == entity)
          .toList();
      final observed = points.where((point) => point.observed).length;
      final metric = group == 'devices'
          ? deviceMetric
          : group == 'safety'
          ? (warningChart ? 'alerts' : 'avg_value')
          : accessMetric;
      final isDuration = metric == 'on_seconds';
      final isCount =
          group == 'access' ||
          (group == 'safety' && warningChart) ||
          (group == 'devices' && !isDuration);
      final durationScale =
          isDuration &&
              points.every((point) => (point.metric('on_seconds') ?? 0) < 60)
          ? 1.0
          : 60.0;
      final chartTitle = group == 'devices'
          ? isDuration
                ? 'Thời gian bật ghi nhận · ${durationScale == 1 ? 'giây' : 'phút'}'
                : deviceMetric == 'on_count'
                ? 'Lần bật ghi nhận'
                : 'Lần tắt ghi nhận'
          : group == 'safety'
          ? (warningChart
                ? 'Lượt cảnh báo ghi nhận'
                : 'Diễn biến cảm biến · ADC')
          : accessMetric == 'opened'
          ? 'Lượt mở cửa'
          : accessMetric == 'denied'
          ? 'Lượt quẹt thẻ lạ'
          : 'Lượt báo động cửa';
      final localEvents = home.events
          .where(
            (event) =>
                event.activityGroup == group &&
                (group == 'access' ||
                    event.title.startsWith(
                      entities.firstWhere((item) => item.$1 == entity).$2,
                    )) &&
                event.time.year == date.year &&
                event.time.month == date.month &&
                (monthly || event.time.day == date.day),
          )
          .toList();
      final serverEvents = history?.events
          .where((event) => event.entity == entity)
          .toList();
      final summaryPanel = panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tải lại hoạt động',
                  onPressed: loading ? null : () => load(force: true),
                  icon: const Icon(Icons.refresh, size: 20),
                ),
              ],
            ),
            if (loading)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error!,
                  style: const TextStyle(fontSize: 11, color: Colors.orange),
                ),
              ),
            if (cached)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Đang xem bản lưu trên máy; chưa xác nhận cập nhật mới.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            const SizedBox(height: 16),
            if (group != 'access')
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in entities)
                    ChoiceChip(
                      label: Text(item.$2),
                      selected: entity == item.$1,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => entity = item.$1),
                    ),
                ],
              ),
            const SizedBox(height: 18),
            LayoutBuilder(
              builder: (context, constraints) {
                final vertical =
                    MediaQuery.sizeOf(context).width >= 1100 &&
                    constraints.maxWidth < 500;
                Widget metric((String, String) item, int index) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.$1,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        item.$2,
                        style: TextStyle(
                          fontSize: vertical ? (index == 0 ? 36 : 27) : 20,
                          fontWeight: FontWeight.w700,
                          color: tint,
                        ),
                      ),
                    ),
                  ],
                );
                if (vertical) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (var index = 0; index < summary.length; index++) ...[
                        metric(summary[index], index),
                        if (index < summary.length - 1)
                          Divider(
                            height: 28,
                            color: tint.withValues(alpha: .15),
                          ),
                      ],
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var index = 0; index < summary.length; index++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: metric(summary[index], index),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (group == 'access')
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  'Mở bằng RFID: ${count('rfid_opened')} · Mở bằng app: ${count('app_opened')}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
          ],
        ),
        highlight: true,
      );
      final chartPanel = panel(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              chartTitle,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            if (group == 'devices')
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in [
                    ('on_seconds', 'Thời gian'),
                    ('on_count', 'Lượt bật'),
                    ('off_count', 'Lượt tắt'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      showCheckmark: false,
                      selected: deviceMetric == item.$1,
                      onSelected: (_) => setState(() => deviceMetric = item.$1),
                    ),
                ],
              ),
            if (group == 'safety')
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Mức cảm biến'),
                    showCheckmark: false,
                    selected: !warningChart,
                    onSelected: (_) => setState(() => warningChart = false),
                  ),
                  ChoiceChip(
                    label: const Text('Cảnh báo'),
                    showCheckmark: false,
                    selected: warningChart,
                    onSelected: (_) => setState(() => warningChart = true),
                  ),
                ],
              ),
            if (group == 'access')
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final item in [
                    ('opened', 'Mở cửa'),
                    ('denied', 'Thẻ lạ'),
                    ('security_alarms', 'Báo động'),
                  ])
                    ChoiceChip(
                      label: Text(item.$2),
                      showCheckmark: false,
                      selected: accessMetric == item.$1,
                      onSelected: (_) => setState(() => accessMetric = item.$1),
                    ),
                ],
              ),
            const SizedBox(height: 18),
            if (points.any((point) => point.metric(metric) != null))
              SizedBox(
                height: MediaQuery.sizeOf(context).width >= 1100 ? 260 : 205,
                child: chart(
                  points,
                  metric,
                  isDuration,
                  isCount,
                  durationScale,
                ),
              )
            else
              const SizedBox(
                height: 160,
                child: Center(
                  child: Text(
                    'Chưa có dữ liệu đã lưu trong khoảng này.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              '${monthly ? 'Theo ngày' : 'Theo giờ'} · $observed/${monthly ? DateTime(date.year, date.month + 1, 0).day : 24} khoảng có dữ liệu',
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
            const SizedBox(height: 6),
            Text(
              group == 'devices'
                  ? 'Thời gian bật chỉ tính đoạn có tín hiệu; không tính thời gian mất kết nối. Không phải số liệu điện năng.'
                  : group == 'safety'
                  ? 'Cảnh báo kéo dài qua nhiều mẫu chỉ tính một lượt; ADC không phải nồng độ khí đã hiệu chuẩn.'
                  : 'Thống kê theo sự kiện app/RFID đã ghi nhận. Trạng thái cửa vẫn dựa trên servo.',
              style: const TextStyle(fontSize: 10, color: Colors.grey),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                IconButton(
                  tooltip: 'Hoạt động trước',
                  onPressed: () => move(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: TextButton(
                    onPressed: chooseDate,
                    child: Text(
                      monthly
                          ? 'Tháng ${date.month}/${date.year}'
                          : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Hoạt động sau',
                  onPressed:
                      shifted(1).isAfter(DateUtils.dateOnly(DateTime.now()))
                      ? null
                      : () => move(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Ngày')),
                  ButtonSegment(value: true, label: Text('Tháng')),
                ],
                selected: {monthly},
                onSelectionChanged: (values) {
                  setState(() => monthly = values.first);
                  home.setActivityPeriod(date, monthly);
                  load();
                },
              ),
            ),
          ],
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth < 1000) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [summaryPanel, chartPanel],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: summaryPanel),
                  const SizedBox(width: 20),
                  Expanded(flex: 2, child: chartPanel),
                ],
              );
            },
          ),
          Text(
            'Nhật ký ${entities.firstWhere((item) => item.$1 == entity).$2} · ${monthly ? 'tháng' : 'ngày'}',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
          ),
          const SizedBox(height: 12),
          if (serverEvents == null)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text(
                'Nhật ký trên máy · chưa tải được lịch sử đầy đủ từ Supabase.',
                style: TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ),
          if (history?.hasMoreEvents == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Hiển thị ${serverEvents!.length}/${history!.eventCount} sự kiện mới nhất; thống kê phía trên tính toàn bộ.',
                style: const TextStyle(fontSize: 10, color: Colors.grey),
              ),
            ),
          if (serverEvents != null) ...[
            if (serverEvents.isEmpty) emptyLog(),
            for (final event in serverEvents)
              logRow(
                event.title,
                event.at,
                event.action == 'denied' ||
                    event.action == 'detected' ||
                    event.action == 'security_alarm',
              ),
          ] else ...[
            if (localEvents.isEmpty) emptyLog(),
            for (final event in localEvents)
              logRow(event.title, event.time, event.category == 'Cảnh báo'),
          ],
        ],
      );
    },
  );

  Widget emptyLog() => panel(
    Text(
      group == 'safety' &&
              history?.metric(entity, 'samples') != null &&
              history!.metric(entity, 'samples')! > 0
          ? 'Đã lưu ${history!.metric(entity, 'samples')!.toInt()} mẫu cảm biến. Không có thay đổi cảnh báo trong khoảng đã chọn.'
          : 'Chưa có sự kiện trong khoảng đã chọn.',
      style: const TextStyle(fontSize: 12, color: Colors.grey),
    ),
  );
  Widget logRow(String title, DateTime time, bool warning) => panel(
    Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          warning ? Icons.warning_amber_rounded : Icons.history,
          color: warning ? const Color(0xFFF87171) : tint,
          size: 20,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${time.day.toString().padLeft(2, '0')}/${time.month.toString().padLeft(2, '0')} · ${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}:${time.second.toString().padLeft(2, '0')}',
                style: const TextStyle(fontSize: 11, color: Colors.grey),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget chart(
    List<ActivityBucket> points,
    String metric,
    bool durationMetric,
    bool counts,
    double durationScale,
  ) {
    double? value(ActivityBucket point) {
      final v = point.metric(metric);
      return v == null
          ? null
          : durationMetric
          ? v / durationScale
          : v;
    }

    final values = points.map(value).whereType<double>().toList();
    final baseMaximum = math.max(
      values.reduce(math.max) * 1.2,
      counts
          ? 2.0
          : durationMetric
          ? 1.0
          : 10.0,
    );
    final maximum = counts ? baseMaximum.ceilToDouble() : baseMaximum;
    double x(ActivityBucket point) =>
        monthly ? point.at.day.toDouble() : point.at.hour.toDouble();
    final titles = FlTitlesData(
      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
      leftTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 38,
          interval: counts
              ? math.max(1, (maximum / 4).ceilToDouble())
              : maximum / 4,
          getTitlesWidget: (v, m) => Text(
            counts ? v.toInt().toString() : v.toStringAsFixed(1),
            style: const TextStyle(fontSize: 9, color: Colors.grey),
          ),
        ),
      ),
      bottomTitles: AxisTitles(
        sideTitles: SideTitles(
          showTitles: true,
          reservedSize: 25,
          interval: monthly ? 5 : 6,
          getTitlesWidget: (v, m) {
            final tick = v.toInt();
            final last = DateTime(date.year, date.month + 1, 0).day;
            final show = monthly
                ? tick == 1 || tick % 5 == 0 || (tick == last && last % 5 >= 3)
                : tick % 6 == 0 || tick == 23;
            if (!show) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                monthly ? '$tick' : '${tick}h',
                style: const TextStyle(fontSize: 9, color: Colors.grey),
              ),
            );
          },
        ),
      ),
    );
    final grid = FlGridData(
      show: true,
      drawVerticalLine: false,
      getDrawingHorizontalLine: (_) =>
          FlLine(color: Colors.grey.withValues(alpha: 0.14), strokeWidth: 1),
    );
    final unit = counts
        ? 'lượt'
        : durationMetric
        ? durationScale == 1
              ? 'giây'
              : 'phút'
        : 'ADC';
    if (counts || durationMetric) {
      return BarChart(
        BarChartData(
          minY: 0,
          maxY: maximum,
          alignment: BarChartAlignment.spaceAround,
          titlesData: titles,
          gridData: grid,
          borderData: FlBorderData(show: false),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipItem: (g, i, r, j) => BarTooltipItem(
                '${monthly ? 'Ngày' : 'Giờ'} ${g.x}\n${durationMetric ? duration(r.toY * durationScale) : '${counts ? r.toY.toInt() : r.toY.toStringAsFixed(1)} $unit'}',
                TextStyle(color: tint, fontSize: 11),
              ),
            ),
          ),
          barGroups: [
            for (
              var bucket = monthly ? 1 : 0;
              bucket <
                  (monthly
                      ? DateTime(date.year, date.month + 1, 0).day + 1
                      : 24);
              bucket++
            )
              BarChartGroupData(
                x: bucket,
                barRods: [
                  for (final point in points.where(
                    (point) =>
                        x(point).toInt() == bucket && value(point) != null,
                  ))
                    BarChartRodData(
                      toY: value(point)!,
                      color: tint,
                      width: MediaQuery.sizeOf(context).width >= 1100
                          ? (monthly ? 10 : 12)
                          : (monthly ? 5 : 7),
                      borderRadius: BorderRadius.circular(3),
                    ),
                ],
              ),
          ],
        ),
      );
    }
    return LineChart(
      LineChartData(
        minX: monthly ? 1 : 0,
        maxX: monthly
            ? DateTime(date.year, date.month + 1, 0).day.toDouble()
            : 24,
        minY: 0,
        maxY: maximum,
        titlesData: titles,
        gridData: grid,
        borderData: FlBorderData(show: false),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => spots
                .map(
                  (s) => LineTooltipItem(
                    '${monthly ? 'Ngày' : 'Giờ'} ${s.x.toInt()}\n${s.y.toStringAsFixed(1)} $unit',
                    TextStyle(color: tint, fontSize: 11),
                  ),
                )
                .toList(),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (final point in points)
                value(point) == null
                    ? FlSpot.nullSpot
                    : FlSpot(x(point), value(point)!),
            ],
            color: tint,
            barWidth: 2.5,
            isCurved: false,
            dotData: const FlDotData(show: true),
            belowBarData: BarAreaData(
              show: true,
              color: tint.withValues(alpha: 0.1),
            ),
          ),
        ],
      ),
    );
  }
}
