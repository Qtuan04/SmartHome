import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/services/smart_home_service.dart';

class FireAlarmScreen extends StatefulWidget {
  final SmartHome home;
  final Future<bool> Function(Uri)? dialer;
  const FireAlarmScreen({super.key, required this.home, this.dialer});
  @override
  State<FireAlarmScreen> createState() => _FireAlarmScreenState();
}

class _FireAlarmScreenState extends State<FireAlarmScreen> {
  static const red = Color(0xFFBC191D);
  bool openingDialer = false;
  String? callError;
  Future<void> call() async {
    setState(() {
      openingDialer = true;
      callError = null;
    });
    try {
      final uri = Uri(scheme: 'tel', path: '114');
      final opened = await (widget.dialer?.call(uri) ??
          launchUrl(uri, mode: LaunchMode.externalApplication));
      if (!opened && mounted) {
        setState(() => callError =
            'Không mở được trình gọi điện. Hãy gọi 114 bằng điện thoại.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => callError =
            'Không mở được trình gọi điện. Hãy gọi 114 bằng điện thoại.');
      }
    } finally {
      if (mounted) setState(() => openingDialer = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
      animation: widget.home,
      builder: (context, _) {
        final home = widget.home;
        final muted =
            home.enabled('buzzer_muted') && home.fresh('esp32/device/state');
        final waiting = home.pending.containsKey('buzzer_mute_s');
        final canMute = home.fresh('esp32/device/state') &&
            home.data['alarm_controls_version'] == 1 &&
            !muted &&
            !waiting;
        final at = home.fireStartedAt;
        final time = at == null
            ? ''
            : '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
        return PopScope(
            canPop: false,
            child: Theme(
                data: ThemeData(
                    useMaterial3: true,
                    brightness: Brightness.dark,
                    fontFamily: 'Inter'),
                child: Material(
                    color: red,
                    child: SafeArea(
                        child: LayoutBuilder(
                            builder: (context, constraints) =>
                                SingleChildScrollView(
                                    child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                            minHeight: constraints.maxHeight),
                                        child: IntrinsicHeight(
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                        24, 32, 24, 24),
                                                child: Column(children: [
                                                  const Spacer(flex: 2),
                                                  Semantics(
                                                      label: 'Cảnh báo cháy',
                                                      child: const CircleAvatar(
                                                          radius: 48,
                                                          backgroundColor:
                                                              Colors.white,
                                                          child: Icon(
                                                              Icons
                                                                  .local_fire_department_outlined,
                                                              color: red,
                                                              size: 46))),
                                                  const SizedBox(height: 24),
                                                  const Text('Phát hiện lửa',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 28,
                                                          fontWeight:
                                                              FontWeight.w700)),
                                                  const SizedBox(height: 12),
                                                  const Text(
                                                      'Cảm biến lửa đang báo động.\nRời khỏi nhà và đến nơi an toàn.',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style: TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 14,
                                                          height: 1.5)),
                                                  const SizedBox(height: 12),
                                                  Text('Nhà của tôi · $time',
                                                      style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 12)),
                                                  if (!home.online)
                                                    const Padding(
                                                        padding:
                                                            EdgeInsets.only(
                                                                top: 16),
                                                        child: Text(
                                                            'Mất kết nối. Chưa xác nhận cảnh báo đã kết thúc.',
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: TextStyle(
                                                                color: Colors
                                                                    .white))),
                                                  const Spacer(flex: 3),
                                                  if (callError != null)
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(
                                                                bottom: 16),
                                                        child: Text(callError!,
                                                            textAlign: TextAlign
                                                                .center,
                                                            style: const TextStyle(
                                                                color: Colors
                                                                    .white))),
                                                  SizedBox(
                                                      width: double.infinity,
                                                      child: FilledButton(
                                                          style: FilledButton.styleFrom(
                                                              backgroundColor:
                                                                  Colors.white,
                                                              foregroundColor:
                                                                  red,
                                                              disabledBackgroundColor:
                                                                  Colors
                                                                      .white70,
                                                              disabledForegroundColor:
                                                                  red,
                                                              minimumSize:
                                                                  const Size.fromHeight(
                                                                      52)),
                                                          onPressed:
                                                              openingDialer
                                                                  ? null
                                                                  : call,
                                                          child: Text(
                                                              openingDialer
                                                                  ? 'Đang mở trình gọi…'
                                                                  : 'Gọi 114',
                                                              style: const TextStyle(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700)))),
                                                  const SizedBox(height: 12),
                                                  SizedBox(
                                                      width: double.infinity,
                                                      child: OutlinedButton(
                                                          style: OutlinedButton.styleFrom(
                                                              foregroundColor:
                                                                  Colors.white,
                                                              disabledForegroundColor:
                                                                  Colors
                                                                      .white70,
                                                              side: const BorderSide(
                                                                  color: Colors
                                                                      .white),
                                                              minimumSize:
                                                                  const Size
                                                                      .fromHeight(
                                                                      52)),
                                                          onPressed: canMute
                                                              ? () {
                                                                  home.command({
                                                                    'buzzer_mute_s':
                                                                        60
                                                                  });
                                                                }
                                                              : null,
                                                          child: Text(waiting
                                                              ? 'Đang chờ ESP32…'
                                                              : muted
                                                                  ? 'Còi tạm tắt · ${home.data['buzzer_mute_remaining_s'] ?? 0}s'
                                                                  : 'Yêu cầu tắt còi'))),
                                                  if (home.error != null &&
                                                      !canMute)
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .only(top: 8),
                                                        child: Text(home.error!,
                                                            textAlign: TextAlign
                                                                .center,
                                                            style:
                                                                const TextStyle(
                                                                    color: Colors
                                                                        .white,
                                                                    fontSize:
                                                                        12))),
                                                ]))))))))));
      });
}
