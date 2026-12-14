part of 'master_tugas_screen.dart';

class _MasterTugasForm extends ConsumerStatefulWidget {
  const _MasterTugasForm({this.task});
  final MasterTugas? task;

  @override
  ConsumerState<_MasterTugasForm> createState() => _MasterTugasFormState();
}

class _MasterTugasFormState extends ConsumerState<_MasterTugasForm> {
  final _form = GlobalKey<FormState>();
  final _dateFields = GlobalKey();
  final _fields = <String, TextEditingController>{};
  final _inputKeys = <String, GlobalKey<FormFieldState<String>>>{};
  final _scroll = ScrollController();
  String _kategori = 'harian';
  String _jenis = 'checklist';
  _KarakterLink? _karakter;
  DateTime? _start;
  DateTime? _end;
  bool _photo = false;
  bool _voice = false;
  String _requirement = 'optional';
  bool _saving = false;
  String? _error;
  String? _dateError;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    if (task == null) return;
    _active = task.isActive;
    _kategori = task.kategori;
    _jenis = task.jenisPenyelesaian;
    _photo = task.allowsPhotoProof;
    _voice = task.allowsVoiceNoteProof;
    _requirement = task.proofRequirement ?? 'optional';
    _start = DateTime.tryParse(task.tanggalMulai ?? '');
    _end = DateTime.tryParse(task.tanggalSelesai ?? '');
    final id = task.karakterLuhurId;
    if (id != null) _karakter = (id: id, label: task.karakterLabel ?? 'Karakter tertaut (ID $id)');
    final values = <String, Object?>{
      'nama': task.nama,
      'deskripsi': task.deskripsi,
      'poin': task.poin,
      'target_klik': task.targetKlik,
      'target_teks': task.targetTeks,
      'photo_proof_instruction': task.photoProofInstruction,
      'photo_proof_bonus_points': task.photoProofBonusPoints,
      'voice_note_instruction': task.voiceNoteInstruction,
      'voice_note_bonus_points': task.voiceNoteBonusPoints,
      'voice_note_max_seconds': task.voiceNoteMaxSeconds,
    };
    for (final entry in values.entries) {
      _fields[entry.key] = TextEditingController(text: entry.value?.toString());
    }
  }

  @override
  void dispose() {
    for (final controller in _fields.values) {
      controller.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  static String _ymd(DateTime date) => date.toIso8601String().split('T').first;

  bool get _datesValid =>
      _start == null || _end == null || !_end!.isBefore(_start!);

  Future<void> _pickDate({required bool start}) async {
    if (_saving) return;
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? DateTime.now(),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      helpText: start ? 'Pilih tanggal mulai' : 'Pilih tanggal selesai',
    );
    if (mounted && picked != null) _setDate(picked, start: start);
  }

  void _setDate(DateTime? value, {required bool start}) => setState(() {
    if (start) {
      _start = value;
    } else {
      _end = value;
    }
    if (_datesValid) _dateError = null;
  });

  Future<void> _save() async {
    if (_saving) return;
    final valid = _form.currentState!.validate();
    setState(() {
      _error = null;
      _dateError = _datesValid
          ? null
          : 'Tanggal selesai tidak boleh sebelum tanggal mulai.';
    });
    if (!valid || !_datesValid) {
      FocusScope.of(context).unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final key = valid
            ? _dateFields
            : _inputKeys.values.where((key) => key.currentState?.hasError == true).firstOrNull;
        final target = key?.currentContext;
        if (target != null) {
          Scrollable.ensureVisible(
            target,
            duration: const Duration(milliseconds: 250),
            alignment: 0.15,
          );
        }
      });
      return;
    }

    String? text(String key) {
      final value = _fields[key]?.text.trim();
      return value == null || value.isEmpty ? null : value;
    }

    int? number(String key) => int.tryParse(text(key) ?? '');
    final payload = <String, dynamic>{
      'nama': text('nama')!,
      'kategori': _kategori,
      'poin': number('poin')!,
      'jenis_penyelesaian': _jenis,
      'karakter_luhur_id': ?_karakter?.id,
      if (_jenis == 'klik') 'target_klik': number('target_klik')!,
      'deskripsi': ?text('deskripsi'),
      'target_teks': ?text('target_teks'),
      'tanggal_mulai': _start == null ? null : _ymd(_start!),
      'tanggal_selesai': _end == null ? null : _ymd(_end!),
      'allows_photo_proof': _photo,
      'allows_voice_note_proof': _voice,
      if (_photo || _voice) 'proof_requirement': _requirement,
      if (_photo) ...{
        'photo_proof_instruction': ?text('photo_proof_instruction'),
        'photo_proof_bonus_points': ?number('photo_proof_bonus_points'),
      },
      if (_voice) ...{
        'voice_note_instruction': ?text('voice_note_instruction'),
        'voice_note_bonus_points': ?number('voice_note_bonus_points'),
        'voice_note_max_seconds': ?number('voice_note_max_seconds'),
      },
    };

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final repo = ref.read(masterTugasRepositoryProvider);
    final task = widget.task;
    if (task != null) {
      payload['is_active'] = _active;
      payload['karakter_luhur_id'] = _karakter?.id;
      // Explicit null clears a previously populated optional value.
      for (final key in const [
        'deskripsi', 'target_teks', 'photo_proof_instruction',
        'photo_proof_bonus_points', 'voice_note_instruction',
        'voice_note_bonus_points', 'voice_note_max_seconds',
      ]) {
        payload.putIfAbsent(key, () => null);
      }
    }
    final result = task == null
        ? await repo.create(payload)
        : await repo.updateDetails(task.id, payload);
    if (!mounted) return;
    if (result.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = result.fieldErrors?['karakter_luhur_id']?.firstOrNull ??
          result.error ?? 'Gagal menyimpan tugas.';
    });
    _scrollToError();
  }

  void _scrollToError() {
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _input(
    String key,
    String label, {
    bool required = false,
    int? maxLength,
    int? min,
    int? max,
    int lines = 1,
  }) => KeyedSubtree(
    key: ValueKey(key),
    child: TextFormField(
      key: _inputKeys.putIfAbsent(key, GlobalKey<FormFieldState<String>>.new),
      controller: _fields.putIfAbsent(key, TextEditingController.new),
      enabled: !_saving,
      decoration: InputDecoration(labelText: label),
      keyboardType: min != null
          ? TextInputType.number
          : (lines == 1 ? TextInputType.text : TextInputType.multiline),
      maxLength: maxLength,
      maxLines: lines,
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) return required ? 'Wajib diisi.' : null;
        if (maxLength != null && text.runes.length > maxLength) {
          return 'Maksimal $maxLength karakter.';
        }
        if (min != null && max != null) {
          final number = RegExp(r'^\d+$').hasMatch(text) ? int.tryParse(text) : null;
          if (number == null || number < min || number > max) {
            return 'Masukkan angka $min–$max.';
          }
        }
        return null;
      },
    ),
  );

  Widget _dropdown(String label, String value, Map<String, String> options, ValueChanged<String> update) =>
      DropdownButtonFormField<String>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: _saving ? null : (value) {
          if (value != null) setState(() => update(value));
        },
      );

  Widget _dateField({required bool start}) {
    final date = start ? _start : _end;
    final label = start ? 'Tanggal mulai' : 'Tanggal selesai';
    return ListTile(
      key: start ? null : _dateFields,
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.calendar_today_outlined),
      title: Text(label),
      subtitle: Text(date == null ? 'Opsional' : _ymd(date)),
      onTap: _saving ? null : () => _pickDate(start: start),
      trailing: date == null ? null : IconButton(
        tooltip: 'Hapus ${label.toLowerCase()}',
        onPressed: _saving ? null : () => _setDate(null, start: start),
        icon: const Icon(Icons.clear),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final errorStyle = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: !_saving,
          title: Text(widget.task == null ? 'Tambah tugas' : 'Ubah tugas'),
        ),
        body: SafeArea(
          top: false,
          child: Form(
            key: _form,
            // Keep every visible field registered with Form, even offscreen.
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!, style: errorStyle),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (widget.task != null)
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Tugas aktif'),
                      subtitle: const Text('Matikan untuk menonaktifkan tanpa menghapus riwayat.'),
                      value: _active,
                      onChanged: _saving ? null : (value) => setState(() => _active = value),
                    ),
                  _input('nama', 'Nama tugas', required: true, maxLength: 255),
                  _input(
                    'deskripsi', 'Deskripsi (opsional)', maxLength: 1000, lines: 3,
                  ),
                  _dropdown(
                    'Kategori', _kategori, _kategoriLabels,
                    (value) => _kategori = value,
                  ),
                  const SizedBox(height: 12),
                  _input('poin', 'Poin', required: true, min: 1, max: 1000),
                  const SizedBox(height: 12),
                  _dropdown(
                    'Jenis penyelesaian', _jenis, _jenisLabels,
                    (value) => _jenis = value,
                  ),
                  if (_jenis == 'klik') ...[
                    const SizedBox(height: 12),
                    _input(
                      'target_klik', 'Target klik', required: true, min: 1, max: 10000,
                    ),
                  ],
                  const SizedBox(height: 12),
                  _input(
                    'target_teks', 'Target teks (opsional)', maxLength: 1000, lines: 2,
                  ),
                  _KarakterLinkField(
                    value: _karakter,
                    enabled: !_saving,
                    onChanged: (value) => setState(() => _karakter = value),
                  ),
                  _dateField(start: true),
                  _dateField(start: false),
                  if (_dateError != null)
                    Semantics(
                      liveRegion: true,
                      child: Text(_dateError!, style: errorStyle),
                    ),
                  const Divider(),
                  Text('Bukti penyelesaian', style: theme.textTheme.titleMedium),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Izinkan bukti foto'),
                    value: _photo,
                    onChanged: _saving ? null : (value) => setState(() {
                      _photo = value;
                      if (!_photo && !_voice) _requirement = 'optional';
                    }),
                  ),
                  if (_photo) ...[
                    _input(
                      'photo_proof_instruction', 'Petunjuk bukti foto (opsional)',
                      maxLength: 1000, lines: 2,
                    ),
                    _input(
                      'photo_proof_bonus_points', 'Bonus poin foto (opsional)',
                      min: 0, max: 1000,
                    ),
                  ],
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Izinkan bukti rekaman suara'),
                    value: _voice,
                    onChanged: _saving ? null : (value) => setState(() {
                      _voice = value;
                      if (!_photo && !_voice) _requirement = 'optional';
                    }),
                  ),
                  if (_voice) ...[
                    _input(
                      'voice_note_instruction', 'Petunjuk rekaman suara (opsional)',
                      maxLength: 1000, lines: 2,
                    ),
                    _input(
                      'voice_note_bonus_points', 'Bonus poin rekaman suara (opsional)',
                      min: 0, max: 1000,
                    ),
                    const SizedBox(height: 12),
                    _input(
                      'voice_note_max_seconds', 'Durasi maksimum (detik, opsional)',
                      min: 1, max: 1800,
                    ),
                  ],
                  if (_photo || _voice) ...[
                    const SizedBox(height: 12),
                    _dropdown(
                      'Ketentuan bukti',
                      _requirement,
                      const {
                        'optional': 'Opsional',
                        'required_any': 'Minimal satu bukti wajib',
                      },
                      (value) => _requirement = value,
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                              SizedBox(width: 8),
                              Text('Menyimpan…'),
                            ],
                          )
                        : const Text('Simpan tugas'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
