part of 'master_tugas_screen.dart';

typedef _KarakterLink = ({int id, String label});

final _catalogProvider = FutureProvider.autoDispose<List<KarakterLuhur>>((ref) async {
  final result = await ref.watch(karakterLuhurRepositoryProvider).list();
  final data = result.data;
  if (!result.ok || data == null) throw StateError('Katalog tidak tersedia.');
  return data.where((item) => item.nomor >= 1 && item.nomor <= 29 && item.id > 0)
      .toList(growable: false);
}, retry: (_, _) => null);

class _KarakterLinkField extends StatelessWidget {
  const _KarakterLinkField({
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final _KarakterLink? value;
  final bool enabled;
  final ValueChanged<_KarakterLink?> onChanged;

  Future<void> _pick(BuildContext context) async {
    final selected = await showDialog<_KarakterLink>(
      context: context,
      builder: (_) => _CatalogDialog(selectedId: value?.id),
    );
    if (context.mounted && selected != null) onChanged(selected);
  }

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const Icon(Icons.link),
    title: const Text('Karakter Luhur (opsional)'),
    subtitle: Text(value?.label ?? 'Tidak ditautkan'),
    onTap: enabled ? () => _pick(context) : null,
    trailing: value == null
        ? const Icon(Icons.chevron_right)
        : IconButton(
            tooltip: 'Hapus pilihan karakter',
            onPressed: enabled ? () => onChanged(null) : null,
            icon: const Icon(Icons.clear),
          ),
  );
}

class _CatalogDialog extends ConsumerWidget {
  const _CatalogDialog({this.selectedId});

  final int? selectedId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(_catalogProvider);
    return AlertDialog(
      title: const Text('Pilih Karakter Luhur'),
      content: SizedBox(
        width: 360,
        child: catalog.when(
          skipLoadingOnRefresh: false,
          loading: () => const Center(
            heightFactor: 2,
            child: CircularProgressIndicator(semanticsLabel: 'Memuat katalog'),
          ),
          error: (_, _) => ErrorPanel(
            message: 'Gagal memuat katalog karakter.',
            onRetry: () => ref.invalidate(_catalogProvider),
          ),
          data: (items) => items.isEmpty
              ? const Text('Tidak ada karakter aktif yang bisa dipilih.')
              : SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final item in items)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${item.nomor}. ${item.nama}'),
                          trailing: item.id == selectedId
                              ? const Icon(Icons.check, semanticLabel: 'Terpilih')
                              : null,
                          onTap: () => Navigator.of(context).pop((
                            id: item.id,
                            label: '${item.nomor}. ${item.nama}',
                          )),
                        ),
                    ],
                  ),
                ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Batal')),
      ],
    );
  }
}

class _EditKarakterLink extends ConsumerStatefulWidget {
  const _EditKarakterLink({required this.task});

  final MasterTugas task;

  @override
  ConsumerState<_EditKarakterLink> createState() => _EditKarakterLinkState();
}

class _EditKarakterLinkState extends ConsumerState<_EditKarakterLink> {
  late _KarakterLink? _link = switch (widget.task.karakterLuhurId) {
    final id? => (id: id, label: widget.task.karakterLabel ?? 'Karakter tertaut (ID $id)'),
    null => null,
  };
  bool _saving = false;
  String? _error;

  bool get _changed => _link?.id != widget.task.karakterLuhurId;

  Future<bool> _save() async {
    if (_saving || !_changed) return false;
    setState(() {
      _saving = true;
      _error = null;
    });
    final result = await ref.read(masterTugasRepositoryProvider)
        .updateKarakterLink(widget.task.id, _link?.id);
    if (!mounted) return false;
    if (result.ok && result.data != null) {
      Navigator.of(context).pop(true);
      return true;
    }
    setState(() {
      _saving = false;
      _error = result.fieldErrors?['karakter_luhur_id']?.firstOrNull ??
          result.error ?? 'Gagal menyimpan tautan karakter.';
    });
    return false;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !_saving,
        title: const Text('Ubah tautan karakter'),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(widget.task.nama, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text('Hanya tautan karakter yang diubah. Perubahan ini '
                'juga memengaruhi pengelompokan pengajuan yang sudah ada.'),
            _KarakterLinkField(
              value: _link,
              enabled: !_saving,
              onChanged: (value) => setState(() {
                _link = value;
                _error = null;
              }),
            ),
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 12),
            PkgAsyncButton(
              onPressed: _saving || !_changed ? null : _save,
              label: 'Simpan tautan',
              onError: (_, _) => setState(() {
                _saving = false;
                _error = 'Gagal menyimpan tautan karakter.';
              }),
            ),
          ],
        ),
      ),
    ),
  );
}
