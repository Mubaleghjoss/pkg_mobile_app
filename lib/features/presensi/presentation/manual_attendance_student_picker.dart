part of 'presensi_form_screen.dart';

class _SiswaPicker extends ConsumerStatefulWidget {
  const _SiswaPicker();

  @override
  ConsumerState<_SiswaPicker> createState() => _SiswaPickerState();
}

class _SiswaPickerState extends ConsumerState<_SiswaPicker> {
  final _ctrl = TextEditingController();
  List<ManualAttendanceStudent> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _moreError;
  String _query = '';
  int _searchGeneration = 0;
  int _page = 0;
  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    final generation = ++_searchGeneration;
    setState(() {
      _query = q.trim();
      _loading = true;
      _loadingMore = false;
      _error = null;
      _moreError = null;
      _items = const [];
      _page = 0;
      _hasMore = false;
    });
    await _loadPage(1, generation);
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() {
      _loadingMore = true;
      _moreError = null;
    });
    await _loadPage(_page + 1, _searchGeneration);
  }

  Future<void> _loadPage(int page, int generation) async {
    final result = await ref.read(presensiRepositoryProvider).manualStudents(
          page: page,
          search: _query,
        );
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _loading = false;
      _loadingMore = false;
      final data = result.data;
      if (result.ok && data != null) {
        _items = [..._items, ...data.items];
        _page = data.meta.currentPage;
        _hasMore = _page < data.meta.lastPage;
      } else if (page == 1) {
        _error = result.error ?? 'Gagal memuat siswa.';
      } else {
        _moreError = result.error ?? 'Gagal memuat siswa lainnya.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.7,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
              decoration: InputDecoration(
                hintText: 'Cari nama atau NIS',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_forward),
                  onPressed: () => _search(_ctrl.text.trim()),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? ErrorPanel(
                          message: _error!,
                          onRetry: () => _search(_ctrl.text.trim()),
                        )
                      : _items.isEmpty
                          ? const Center(child: Text('Tidak ada hasil.'))
                          : ListView.separated(
                              itemCount: _items.length + (_hasMore ? 1 : 0),
                              separatorBuilder: (_, _) => const Divider(height: 1),
                              itemBuilder: (context, i) {
                                if (i == _items.length) {
                                  return _loadingMore
                                      ? const Center(child: CircularProgressIndicator())
                                      : TextButton(
                                          onPressed: _loadMore,
                                          child: Text(_moreError == null
                                              ? 'Muat lebih banyak'
                                              : '$_moreError Coba lagi'),
                                        );
                                }
                                final s = _items[i];
                                return ListTile(
                                  leading: CircleAvatar(
                                    child: Text(s.nama.isEmpty ? '?' : s.nama.characters.first),
                                  ),
                                  title: Text(s.nama),
                                  subtitle: Text(s.nis),
                                  onTap: () => Navigator.of(context).pop(s),
                                );
                              },
                            ),
            ),
          ],
        ),
      ),
    );
  }
}
