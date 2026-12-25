import 'package:flutter/material.dart';
import '../../core/services/smart_home_service.dart';
import '../../core/services/scene_schedule.dart';

class SceneEditor extends StatefulWidget {
  final SmartHome home;
  final String name;
  const SceneEditor({super.key, required this.home, required this.name});
  @override
  State<SceneEditor> createState() => _SceneEditorState();
}

class _SceneEditorState extends State<SceneEditor> {
  late final Map<String, dynamic> draft =
      Map.of(widget.home.scenes[widget.name]!);
  bool saving = false;
  String? error;
  @override
  void initState() {
    super.initState();
    for (final device in sceneDevices) {
      draft.putIfAbsent(device, () => 'off');
      for (final direction in ['on', 'off']) {
        final key = '${device}_${direction}_timer_s';
        if (draft[key] == 0) draft.remove(key);
      }
    }
  }

  String mode(String device, String direction) =>
      draft['${device}_${direction}_at_minute'] != null
          ? 'clock'
          : draft['${device}_${direction}_timer_s'] != null
              ? 'delay'
              : 'none';

  Widget timer(String device, String direction) {
    final key = '${device}_${direction}_timer_s';
    final clockKey = '${device}_${direction}_at_minute';
    final selected = mode(device, direction);
    final minutes = draft[clockKey] as int?;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(direction == 'on' ? 'Hẹn bật' : 'Hẹn tắt',
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
          key: ValueKey('$device-$direction-$selected'),
          initialValue: selected,
          isExpanded: true,
          decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10)),
          style: Theme.of(context).textTheme.bodySmall!.copyWith(
              fontSize: 12, color: Theme.of(context).colorScheme.onSurface),
          items: const [
            DropdownMenuItem(value: 'none', child: Text('Không hẹn')),
            DropdownMenuItem(value: 'delay', child: Text('Sau số phút')),
            DropdownMenuItem(value: 'clock', child: Text('Giờ cụ thể'))
          ],
          onChanged: saving
              ? null
              : (value) => setState(() {
                    draft.remove(key);
                    draft.remove(clockKey);
                    error = null;
                    if (value == 'delay') {
                      draft[key] = direction == 'on' ? 600 : 3600;
                    }
                    if (value == 'clock') {
                      final next = DateTime.now()
                          .add(Duration(minutes: direction == 'on' ? 10 : 60));
                      draft[clockKey] = next.hour * 60 + next.minute;
                    }
                    if (direction == 'on' && value != 'none') {
                      draft[device] = 'off';
                      if (device == 'fan') draft.remove('fan_speed');
                    }
                  })),
      if (selected == 'delay')
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextFormField(
              key: ValueKey('scene-$device-$direction-minutes'),
              initialValue: draft[key] is int && draft[key] >= 0
                  ? '${(draft[key] as int) ~/ 60}'
                  : '',
              enabled: !saving,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                  isDense: true,
                  labelText: 'Số phút',
                  suffixText: 'phút',
                  border: OutlineInputBorder()),
              onChanged: (value) {
                final amount = int.tryParse(value);
                draft[key] = amount != null && amount >= 1 && amount <= 1440
                    ? amount * 60
                    : -1;
              },
            )),
      if (selected == 'clock')
        Padding(
            padding: const EdgeInsets.only(top: 8),
            child: OutlinedButton.icon(
                icon: const Icon(Icons.schedule, size: 16),
                label: Text(
                    '${(minutes! ~/ 60).toString().padLeft(2, '0')}:${(minutes % 60).toString().padLeft(2, '0')}'),
                onPressed: saving
                    ? null
                    : () async {
                        final value = await showTimePicker(
                            context: context,
                            initialTime: TimeOfDay(
                                hour: minutes ~/ 60, minute: minutes % 60));
                        if (value != null && mounted) {
                          setState(() =>
                              draft[clockKey] = value.hour * 60 + value.minute);
                        }
                      })),
    ]);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
      child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Chỉnh sửa · ${widget.name}',
                    style: const TextStyle(
                        fontSize: 24, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                const Text(
                    'Hẹn một lần khi bấm Chạy. Số phút tính từ lúc chạy; giờ cụ thể là lần tới trong 24 giờ.',
                    style: TextStyle(fontSize: 12, height: 1.5)),
                const SizedBox(height: 16),
                for (final device in sceneDevices) ...[
                  SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      secondary: Icon(
                          device == 'light'
                              ? Icons.lightbulb_outline
                              : Icons.air,
                          color: device == 'light'
                              ? Colors.amber
                              : Colors.lightBlue),
                      title: Text(device == 'light' ? 'Đèn phòng' : 'Quạt',
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                          sceneHasTimer(draft, device, 'on')
                              ? 'Chờ đến hẹn bật'
                              : draft[device] == 'on'
                                  ? 'Bật khi chạy'
                                  : 'Tắt khi chạy',
                          style: const TextStyle(fontSize: 12)),
                      value: draft[device] == 'on',
                      onChanged: saving || sceneHasTimer(draft, device, 'on')
                          ? null
                          : (on) => setState(() {
                                draft[device] = on ? 'on' : 'off';
                                if (device == 'fan') {
                                  if (on) {
                                    draft.putIfAbsent('fan_speed', () => 235);
                                  } else {
                                    draft.remove('fan_speed');
                                  }
                                }
                              })),
                  if (device == 'fan' && draft['fan'] == 'on')
                    Wrap(spacing: 8, children: [
                      for (final speed in [
                        (215, 'Nhẹ'),
                        (235, 'Vừa'),
                        (255, 'Mạnh')
                      ])
                        ChoiceChip(
                            label: Text(speed.$2),
                            selected: (draft['fan_speed'] ?? 255) == speed.$1,
                            onSelected: saving
                                ? null
                                : (_) => setState(
                                    () => draft['fan_speed'] = speed.$1))
                    ]),
                  const SizedBox(height: 8),
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: timer(device, 'on')),
                    const SizedBox(width: 12),
                    Expanded(child: timer(device, 'off'))
                  ]),
                  if (device == 'fan' && sceneHasTimer(draft, device, 'on'))
                    const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                            'Khi hẹn bật, quạt dùng tốc độ đang lưu trên ESP32.',
                            style: TextStyle(fontSize: 11))),
                  const SizedBox(height: 16),
                  if (device == 'light') const Divider(height: 8),
                ],
                const Text(
                    'Hẹn mới thay lịch cũ của cùng thiết bị. ESP32 vẫn chạy lịch khi đóng ứng dụng. Lịch bị hủy khi ESP32 khởi động lại.',
                    style: TextStyle(fontSize: 11, height: 1.5)),
                if (error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(error!,
                          style: const TextStyle(
                              color: Colors.orange, fontSize: 12))),
                const SizedBox(height: 16),
                SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: Text(saving ? 'Đang lưu…' : 'Lưu thiết lập'),
                        onPressed: saving
                            ? null
                            : () async {
                                try {
                                  sceneCommand(draft, DateTime.now());
                                } on FormatException catch (e) {
                                  setState(() => error = e.message);
                                  return;
                                }
                                setState(() {
                                  saving = true;
                                  error = null;
                                });
                                try {
                                  await widget.home
                                      .saveScene(widget.name, draft);
                                  if (context.mounted) Navigator.pop(context);
                                } catch (_) {
                                  if (mounted) {
                                    setState(() {
                                      saving = false;
                                      error =
                                          'Chưa lưu được. Kiểm tra kết nối rồi thử lại.';
                                    });
                                  }
                                }
                              })),
              ])));
}
