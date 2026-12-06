import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_ai_service.dart';
import '../../core/services/smart_home_service.dart';
import 'xiaozhi_view_stub.dart'
    if (dart.library.js_interop) 'xiaozhi_view_web.dart';

class HomeAiPage extends StatefulWidget {
  final SmartHome home;
  final HomeAiService? service;
  const HomeAiPage({super.key, required this.home, this.service});
  @override
  State<HomeAiPage> createState() => _HomeAiPageState();
}

class _HomeAiPageState extends State<HomeAiPage> {
  late final service = widget.service ?? HomeAiService();
  final input = TextEditingController();
  final scroll = ScrollController();
  final messages = <({String text, bool user, bool error})>[];
  bool busy = false, restoring = true;
  String progress = '';

  @override
  void initState() {
    super.initState();
    restoreChat();
  }

  Future<void> restoreChat() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = jsonDecode(prefs.getString('home_ai_chat_v2') ?? '[]');
      if (!mounted) return;
      if (raw is List) {
        for (final row in raw.whereType<Map>()) {
          if (row['text'] is String && row['user'] is bool) {
            messages.add((
              text: row['text'],
              user: row['user'],
              error: row['error'] == true,
            ));
          }
        }
      }
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => restoring = false);
        scrollDown();
      }
    }
  }

  Future<void> saveChat() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'home_ai_chat_v2',
        jsonEncode(
          messages
              .skip(messages.length > 60 ? messages.length - 60 : 0)
              .map((m) => {'text': m.text, 'user': m.user, 'error': m.error})
              .toList(),
        ),
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void scrollDown() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && scroll.hasClients) {
      scroll.animateTo(
        scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  });
  Future<void> send([String? suggestion]) async {
    final text = (suggestion ?? input.text).trim();
    if (busy || restoring || text.isEmpty) return;
    if (text.length > 1200) return;
    final contextHistory = messages
        .skip(messages.length > 6 ? messages.length - 6 : 0)
        .map(
          (m) => <String, String>{
            'role': m.user ? 'user' : 'assistant',
            'text': m.error ? 'Lỗi hoặc chưa xác nhận: ${m.text}' : m.text,
          },
        )
        .toList();
    input.clear();
    setState(() {
      messages.add((text: text, user: true, error: false));
      busy = true;
      progress = 'Đang hiểu yêu cầu…';
    });
    scrollDown();
    HomeAiPlan? plan;
    try {
      final result = await service.ask(
        text,
        widget.home,
        history: contextHistory,
      );
      plan = result;
      if (!mounted) return;
      if (result.command.isNotEmpty) {
        setState(() => progress = 'Đang chờ ESP32 xác nhận…');
        final requestId = await service.execute(result, widget.home);
        await service.report(result, 'confirmed', requestId: requestId);
      }
      if (!mounted) return;
      setState(
        () => messages.add((
          text: result.command.isEmpty
              ? result.reply
              : 'ESP32 đã xác nhận:\n${result.description}',
          user: false,
          error: false,
        )),
      );
    } catch (error) {
      if (plan != null && plan.command.isNotEmpty) {
        await service.report(
          plan,
          error.toString().contains('Đã gửi nhưng') ? 'unknown' : 'failed',
        );
      }
      if (!mounted) return;
      setState(
        () => messages.add((
          text: error
              .toString()
              .replaceFirst('Exception: ', '')
              .replaceFirst('FormatException: ', ''),
          user: false,
          error: true,
        )),
      );
    } finally {
      if (mounted) {
        setState(() => busy = false);
        saveChat();
        scrollDown();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = widget.service == null ? xiaozhiWebView() : null;
    if (voice != null) {
      return Scaffold(appBar: AppBar(title: const Text('Trợ lí AI')), body: voice);
    }
    return buildExistingChat(context);
  }

  Widget buildExistingChat(BuildContext context) => AnimatedBuilder(
    animation: widget.home,
    builder: (context, _) => Theme(
      data: ThemeData(
        useMaterial3: true,
        fontFamily: 'Inter',
        brightness: widget.home.themeMode == ThemeMode.system
            ? MediaQuery.platformBrightnessOf(context)
            : widget.home.themeMode == ThemeMode.light
            ? Brightness.light
            : Brightness.dark,
        colorSchemeSeed: const Color(0xFF2DD4BF),
      ),
      child: Builder(builder: content),
    ),
  );

  Widget content(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Trợ lý Nhà Tuấn'),
        actions: [
          IconButton(
            tooltip: 'Nhật ký AI',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => HomeAiAuditPage(service: service),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Cuộc trò chuyện mới',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: busy || restoring
                ? null
                : () {
                    setState(() => messages.clear());
                    saveChat();
                  },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960),
            child: Column(
              children: [
                Expanded(
                  child: ListView(
                    controller: scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    children: [
                      if (messages.isEmpty) ...[
                        const SizedBox(height: 40),
                        Center(
                          child: Container(
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: colors.primary.withValues(alpha: .12),
                              borderRadius: BorderRadius.circular(24),
                            ),
                            child: Icon(
                              Icons.auto_awesome_rounded,
                              size: 32,
                              color: colors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Chào Tuấn, tôi có thể giúp gì?',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -.6,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Theo dõi ngôi nhà, điều khiển và hẹn giờ.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 32),
                        LayoutBuilder(
                          builder: (context, constraints) {
                            final wide = constraints.maxWidth >= 640;
                            final suggestions = [
                              (
                                Icons.thermostat_rounded,
                                'Môi trường',
                                'Nhà đang bao nhiêu độ?',
                              ),
                              (
                                Icons.timer_outlined,
                                'Điều khiển',
                                'Bật quạt nhẹ và tắt sau 20 phút',
                              ),
                              (
                                Icons.insights_rounded,
                                'Hoạt động',
                                'Tóm tắt ngôi nhà hôm nay',
                              ),
                            ];
                            return Wrap(
                              spacing: 12,
                              runSpacing: 12,
                              children: [
                                for (final item in suggestions)
                                  SizedBox(
                                    width: wide
                                        ? (constraints.maxWidth - 24) / 3
                                        : constraints.maxWidth,
                                    child: Material(
                                      color: colors.surfaceContainerLow,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                        side: BorderSide(
                                          color: colors.outlineVariant
                                              .withValues(alpha: .5),
                                        ),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: busy || restoring
                                            ? null
                                            : () {
                                                input.text = item.$3;
                                                input.selection =
                                                    TextSelection.collapsed(
                                                      offset: input.text.length,
                                                    );
                                              },
                                        child: Padding(
                                          padding: const EdgeInsets.all(18),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Icon(
                                                    item.$1,
                                                    size: 20,
                                                    color: colors.primary,
                                                  ),
                                                  const SizedBox(width: 10),
                                                  Text(
                                                    item.$2,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  const Spacer(),
                                                  Icon(
                                                    Icons.north_west_rounded,
                                                    size: 15,
                                                    color:
                                                        colors.onSurfaceVariant,
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 12),
                                              Text(
                                                item.$3,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  height: 1.5,
                                                  color:
                                                      colors.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            );
                          },
                        ),
                      ],
                      for (final message in messages)
                        Align(
                          alignment: message.user
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            constraints: const BoxConstraints(maxWidth: 680),
                            decoration: BoxDecoration(
                              color: message.error
                                  ? colors.errorContainer
                                  : message.user
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: SelectableText(
                              message.text,
                              style: TextStyle(
                                height: 1.5,
                                color: message.error
                                    ? colors.onErrorContainer
                                    : message.user
                                    ? colors.onPrimaryContainer
                                    : colors.onSurface,
                              ),
                            ),
                          ),
                        ),
                      if (busy)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Row(
                            children: [
                              const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  progress,
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          enabled: !busy && !restoring,
                          minLines: 1,
                          maxLines: 3,
                          maxLength: 1200,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => send(),
                          decoration: InputDecoration(
                              hintText: 'Nhắn cho trợ lý Nhà Tuấn…',
                            counterText: '',
                            filled: true,
                            fillColor: colors.surfaceContainerLow,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 18,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: 'Gửi yêu cầu',
                        onPressed: busy || restoring ? null : () => send(),
                        icon: const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class HomeAiAuditPage extends StatefulWidget {
  final HomeAiService service;
  const HomeAiAuditPage({super.key, required this.service});
  @override
  State<HomeAiAuditPage> createState() => _HomeAiAuditPageState();
}

class _HomeAiAuditPageState extends State<HomeAiAuditPage> {
  late Future<List<Map<String, dynamic>>> records = widget.service.audit();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Nhật ký trợ lý AI'),
      actions: [
        IconButton(
          tooltip: 'Tải lại',
          onPressed: () => setState(() => records = widget.service.audit()),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: FutureBuilder<List<Map<String, dynamic>>>(
      future: records,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text('Chưa tải được nhật ký. Kiểm tra bộ thu nền.'),
            ),
          );
        }
        final rows = snapshot.data ?? [];
        if (rows.isEmpty) {
          return const Center(child: Text('Chưa có yêu cầu AI được ghi lại.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: rows.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final row = rows[index];
            final status =
                {
                  'planned': 'Chưa có xác nhận thực hiện',
                  'answered': 'Đã trả lời',
                  'confirmed': 'ESP32 đã xác nhận (app báo)',
                  'failed': 'Không thực hiện được',
                  'unknown': 'Đã gửi, chưa rõ kết quả',
                }[row['status']] ??
                'Chưa rõ';
            final date = DateTime.tryParse(
              row['at']?.toString() ?? '',
            )?.toLocal();
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row['message']?.toString() ?? '',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      status,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    if (date != null)
                      Text(
                        '${date.day}/${date.month} · ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    if (row['request_id'] != null)
                      Text(
                        'Mã lệnh: ${row['request_id']}',
                        style: const TextStyle(fontSize: 11),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
