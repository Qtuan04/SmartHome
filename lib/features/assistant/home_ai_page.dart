import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'home_ai_service.dart';
import '../../core/services/smart_home_service.dart';
import 'xiaozhi_view_native.dart'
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
  late final scope = jsonEncode([
    widget.home.storageOwner,
    widget.home.assignedDevice,
  ]);
  late final webChat = widget.service == null ? xiaozhiWebView(scope) : null;
  final chats = <String, List<Map>>{};
  String? active;
  String get storageKey => 'home_ai_chat_v3:$scope';
  bool busy = false, restoring = true;
  String progress = '';

  @override
  void initState() {
    super.initState();
    if (webChat == null) restoreChat();
  }

  Future<void> restoreChat() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(storageKey);
      final raw = jsonDecode(saved ?? '{}');
      if (!mounted) return;
      if (raw is Map) {
        for (final entry in raw.entries) {
          if (entry.value is List) {
            final rows = (entry.value as List)
                .whereType<Map>()
                .where((r) => r['text'] is String && r['user'] is bool)
                .toList();
            if (rows.isNotEmpty) chats[entry.key] = rows;
          }
        }
      }
      if (saved == null && widget.home.storageOwner == null) {
        final old = jsonDecode(prefs.getString('home_ai_chat_v2') ?? '[]');
        if (old is List && old.isNotEmpty)
          chats['legacy'] = old.whereType<Map>().toList();
      }
      if (chats.isNotEmpty) openChat(chats.keys.last);
    } catch (_) {
    } finally {
      if (mounted) {
        setState(() => restoring = false);
        scrollDown();
      }
    }
  }

  void openChat(String? id) {
    input.clear();
    setState(() {
      active = id;
      messages.clear();
      for (final row in chats[id] ?? const <Map>[]) {
        messages.add((
          text: row['text'],
          user: row['user'],
          error: row['error'] == true,
        ));
      }
    });
    scrollDown();
  }

  Future<void> saveChat() async {
    if (messages.isNotEmpty) {
      final id = active ??= DateTime.now().microsecondsSinceEpoch.toString();
      final pinned = chats.remove(id)?.first['pinned'] == true;
      chats[id] = messages
          .map((m) => {'text': m.text, 'user': m.user, 'error': m.error})
          .toList();
      if (pinned) chats[id]!.first['pinned'] = true;
    }
    await persistChats();
  }

  Future<void> persistChats() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(storageKey, jsonEncode(chats))) {
        throw StateError('storage');
      }
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không lưu được lịch sử trên thiết bị.'),
          ),
        );
    }
  }

  Future<void> showHistory() async {
    var query = '';
    final id = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Đóng lịch sử',
      transitionDuration: const Duration(milliseconds: 220),
      transitionBuilder: (_, animation, secondary, child) => SlideTransition(
        position: Tween(
          begin: const Offset(-1, 0),
          end: Offset.zero,
        ).animate(animation),
        child: child,
      ),
      pageBuilder: (sheet, animation, secondary) => Align(
        alignment: Alignment.centerLeft,
        child: Drawer(
          child: SafeArea(
            child: StatefulBuilder(
              builder: (context, refresh) {
                final results = chats.keys
                    .toList()
                    .reversed
                    .where(
                      (key) => chats[key]!.any(
                        (m) =>
                            m['text'].toString().toLowerCase().contains(query),
                      ),
                    )
                    .toList();
                final pinned = results
                    .where((id) => chats[id]!.first['pinned'] == true)
                    .toList();
                results.removeWhere(pinned.contains);
                results.insertAll(0, pinned);
                return Padding(
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: SizedBox(
                    height: double.infinity,
                    child: Column(
                      children: [
                        ListTile(
                          title: const Text('Smart Home'),
                          trailing: IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => Navigator.pop(sheet),
                          ),
                        ),
                        ListTile(
                          leading: const Icon(Icons.edit_square),
                          title: const Text('Trò chuyện mới'),
                          onTap: () => Navigator.pop(sheet, 'new'),
                        ),
                        TextField(
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Tìm trong tin nhắn',
                          ),
                          onChanged: (value) =>
                              refresh(() => query = value.trim().toLowerCase()),
                        ),
                        if (results.isEmpty)
                          const ListTile(
                            title: Text('Không có cuộc trò chuyện.'),
                          ),
                        Expanded(
                          child: ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (context, index) {
                              final key = results[index];
                              final rows = chats[key]!;
                              final isPinned = index < pinned.length;
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (index == 0 || index == pinned.length)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        20,
                                        16,
                                        8,
                                      ),
                                      child: Text(
                                        isPinned ? 'Đã ghim' : 'Gần đây',
                                        style: Theme.of(
                                          context,
                                        ).textTheme.labelLarge,
                                      ),
                                    ),
                                  ListTile(
                                    selectedTileColor: Theme.of(
                                      context,
                                    ).colorScheme.secondaryContainer,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    selected: active == key,
                                    title: Text(
                                      rows.first['text'],
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text('${rows.length} tin nhắn'),
                                    onTap: () => Navigator.pop(sheet, key),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: isPinned
                                              ? 'Bỏ ghim'
                                              : 'Ghim',
                                          icon: Icon(
                                            isPinned
                                                ? Icons.star
                                                : Icons.star_border,
                                          ),
                                          onPressed: () async {
                                            refresh(
                                              () => rows.first['pinned'] =
                                                  !isPinned,
                                            );
                                            await persistChats();
                                          },
                                        ),
                                        IconButton(
                                          tooltip: 'Xóa cuộc trò chuyện',
                                          icon: const Icon(
                                            Icons.delete_outline,
                                          ),
                                          onPressed: () async {
                                            final yes = await showDialog<bool>(
                                              context: sheet,
                                              builder: (dialog) => AlertDialog(
                                                title: const Text(
                                                  'Xóa cuộc trò chuyện này?',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(dialog),
                                                    child: const Text('Hủy'),
                                                  ),
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          dialog,
                                                          true,
                                                        ),
                                                    child: const Text('Xóa'),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (yes != true ||
                                                !mounted ||
                                                !sheet.mounted)
                                              return;
                                            refresh(() => chats.remove(key));
                                            if (active == key) openChat(null);
                                            await persistChats();
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    if (mounted && id != null) openChat(id == 'new' ? null : id);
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
    final voice = webChat;
    if (voice != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Trợ lý AI')),
        body: voice,
      );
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
        title: const Text('Trợ lý AI'),
        actions: [
          IconButton(
            tooltip: 'Lịch sử trò chuyện',
            icon: const Icon(Icons.history),
            onPressed: busy || restoring ? null : showHistory,
          ),
          IconButton(
            tooltip: 'Nhật ký AI',
            icon: const Icon(Icons.receipt_long_outlined),
            onPressed: widget.home.bridgeMatches
                ? () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => HomeAiAuditPage(service: service),
                    ),
                  )
                : null,
          ),
          IconButton(
            tooltip: 'Cuộc trò chuyện mới',
            icon: const Icon(Icons.add_comment_outlined),
            onPressed: busy || restoring ? null : () => openChat(null),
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
                            hintText: 'Nhắn cho trợ lý AI…',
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
                  'confirmed': 'Ứng dụng đã nhận xác nhận từ ESP32',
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
