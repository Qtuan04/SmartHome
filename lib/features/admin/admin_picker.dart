part of 'admin_console.dart';

extension _Pickers on _AdminConsoleState {
  Future<void> _chooseScope(BuildContext context) async {
    final selection = await showDialog<({_House? house, bool readOnly})>(
      context: context,
      builder: (_) => _ScopePicker(repository: _repo, selectedId: _house?.id),
    );
    if (!mounted || selection == null) return;
    final tab = _usesTelemetry || _tab == _Tab.events ? _tab : _Tab.overview;
    _setHouse(
      selection.house,
      readOnly: selection.readOnly,
      tab: tab,
      fromPicker: true,
    );
  }

  Future<String?> _pickLogin(
    BuildContext context, {
    required bool owner,
    required Set<String> excluded,
  }) => showDialog<String>(
    context: context,
    builder: (_) =>
        _AccountPicker(repository: _repo, owner: owner, excluded: excluded),
  );
}

class _ScopePicker extends StatefulWidget {
  const _ScopePicker({required this.repository, required this.selectedId});
  final AdminRepository repository;
  final String? selectedId;

  @override
  State<_ScopePicker> createState() => _ScopePickerState();
}

class _ScopePickerState extends State<_ScopePicker> {
  late Future<_Json> _request = Future.sync(widget.repository.homes);
  String _query = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Phạm vi giám sát'),
    insetPadding: const EdgeInsets.all(16),
    content: SizedBox(
      width: 460,
      height: 420,
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Chủ nhà, thành viên hoặc ESP32',
            ),
            onChanged: (value) => setState(() => _query = _searchText(value)),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<_Json>(
              future: _request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (!snapshot.hasData) {
                  return _PickerError(
                    error: snapshot.error,
                    retry: () => setState(() {
                      _request = Future.sync(widget.repository.homes);
                    }),
                  );
                }
                final data = snapshot.requireData;
                final readOnly = data['read_only'] == true;
                final houses = _rows(data, 'homes')
                    .map(_House.new)
                    .where((house) => house.matches(_query))
                    .toList();
                return ListView.builder(
                  itemCount: houses.length + 1 + (houses.isEmpty ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.domain_outlined),
                        title: const Text('Toàn hệ thống'),
                        trailing: widget.selectedId == null
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, (
                          house: null,
                          readOnly: false,
                        )),
                      );
                    }
                    if (houses.isEmpty) {
                      return const Text('Không tìm thấy nhà phù hợp.');
                    }
                    final house = houses[index - 1];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      enabled: !house.locked,
                      leading: Icon(
                        house.locked ? Icons.lock_outline : Icons.home_outlined,
                      ),
                      title: Text(house.name),
                      subtitle: Text(
                        house.locked
                            ? 'Đã khóa'
                            : '${house.people} người · ${house.nodes.length} ESP32',
                      ),
                      trailing: widget.selectedId == house.id
                          ? const Icon(Icons.check)
                          : null,
                      onTap: house.locked
                          ? null
                          : () => Navigator.pop(context, (
                              house: house,
                              readOnly: readOnly,
                            )),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Đóng'),
      ),
    ],
  );
}

class _AccountPicker extends StatefulWidget {
  const _AccountPicker({
    required this.repository,
    required this.owner,
    required this.excluded,
  });
  final AdminRepository repository;
  final bool owner;
  final Set<String> excluded;

  @override
  State<_AccountPicker> createState() => _AccountPickerState();
}

class _AccountPickerState extends State<_AccountPicker> {
  final _search = TextEditingController();
  int _offset = 0;
  String _query = '';
  late Future<_Json> _request = _load();

  Future<_Json> _load() =>
      Future.sync(() => widget.repository.accounts(_query, _offset));

  void _selectPage(int offset, {String? query}) => setState(() {
    _offset = offset;
    if (query != null) _query = query.trim();
    _request = _load();
  });

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.all(16),
    title: Text(widget.owner ? 'Chọn chủ nhà' : 'Chọn thành viên'),
    content: SizedBox(
      width: 480,
      height: 420,
      child: Column(
        children: [
          const SizedBox(height: 6),
          _AdminSearch(
            controller: _search,
            label: 'Tên hoặc mã tài khoản',
            searchTooltip: 'Tra cứu tài khoản',
            onSearch: (term) => _selectPage(0, query: term),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: FutureBuilder<_Json>(
              future: _request,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (!snapshot.hasData) {
                  return _PickerError(
                    error: snapshot.error,
                    retry: () => _selectPage(_offset),
                  );
                }
                final rows = _rows(snapshot.requireData, 'rows');
                final total =
                    (snapshot.requireData['total'] as num?)?.toInt() ??
                    rows.length;
                return Column(
                  children: [
                    Expanded(
                      child: rows.isEmpty
                          ? const Center(
                              child: Text('Không tìm thấy tài khoản.'),
                            )
                          : ListView.builder(
                              key: ValueKey((_query, _offset)),
                              itemCount: rows.length,
                              itemBuilder: (context, index) {
                                final account = rows[index];
                                final name = account['display_name'];
                                final login = account['login'] as String;
                                final taken =
                                    widget.owner &&
                                    _rows(
                                      account,
                                      'homes',
                                    ).any((home) => home['is_owner'] == true);
                                final reason =
                                    widget.excluded.contains(
                                      login.toLowerCase(),
                                    )
                                    ? 'Đã chọn'
                                    : taken
                                    ? 'Đã là chủ nhà khác'
                                    : login == account['id']
                                    ? 'Chưa có tên đăng nhập'
                                    : null;
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  enabled: reason == null,
                                  leading: Icon(
                                    reason == null
                                        ? Icons.person_outline
                                        : Icons.person_off_outlined,
                                  ),
                                  title: Text(login),
                                  subtitle: Text(
                                    [
                                      if (name is String && name.isNotEmpty)
                                        name,
                                      if (reason != null)
                                        reason
                                      else if (account['confirmed'] != true)
                                        'Chưa xác nhận'
                                      else
                                        'Đã xác nhận',
                                    ].join(' · '),
                                  ),
                                  onTap: reason != null
                                      ? null
                                      : () => Navigator.pop(context, login),
                                );
                              },
                            ),
                    ),
                    if (_offset > 0 || total > 20)
                      _pageControls(
                        '${_offset + 1}–${_offset + rows.length} / $total',
                        previous: _offset == 0
                            ? null
                            : () => _selectPage(_offset - 20),
                        next: _offset + 20 >= total
                            ? null
                            : () => _selectPage(_offset + 20),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Hủy'),
      ),
    ],
  );
}

class _PickerError extends StatelessWidget {
  const _PickerError({required this.error, required this.retry});
  final Object? error;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Column(
        children: [
          Text(
            error is PostgrestException &&
                    (error as PostgrestException).code == '42501'
                ? 'Cần quyền quản trị'
                : 'Chưa tải được danh sách.',
          ),
          TextButton(onPressed: retry, child: const Text('Thử lại')),
        ],
      ),
    ),
  );
}
