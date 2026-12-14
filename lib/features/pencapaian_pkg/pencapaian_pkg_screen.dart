import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/navigation/notification_focus.dart';
import '../../core/storage/session_store.dart';
import '../../shared/widgets/pkg_ui.dart';
import '../../shared/widgets/state_widgets.dart';
import '../auth/application/auth_controller.dart';
import 'pencapaian_pkg.dart';

class PencapaianPkgScreen extends ConsumerWidget {
  const PencapaianPkgScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final session = auth.session;
    final hint = NotificationFocus.maybeOf(context);
    final id = hint?.type == 'achievement' ? hint?.id : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(session?.actor == AuthActor.ortu
            ? 'Pencapaian PKG anak'
            : 'Pencapaian PKG'),
      ),
      body: SafeArea(
        top: false,
        child: auth.isAuthenticated && session != null && !session.isExpired && session.actor.isGenerus
            ? _Summary(key: ValueKey(id ?? session), session: session, id: id)
            : const Center(child: Text('Pencapaian PKG tersedia untuk siswa dan orang tua.')),
      ),
    );
  }
}

class _Summary extends ConsumerStatefulWidget {
  const _Summary({super.key, required this.session, required this.id});

  final AuthSession session;
  final int? id;

  @override
  ConsumerState<_Summary> createState() => _SummaryState();
}

class _SummaryState extends ConsumerState<_Summary> {
  bool _ready = false;
  late final AuthSession _initialSession;

  @override
  void initState() {
    super.initState();
    _initialSession = widget.session;
    if (widget.id == null) {
      _ready = true;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !identical(_initialSession, ref.read(authControllerProvider).session)) return;
        ref.invalidate(pencapaianPkgProvider(widget.session));
        setState(() => _ready = true);
      });
    }
  }

  Widget get _inbox => TextButton(
    onPressed: () => context.pushReplacement('/notifications'),
    child: const Text('Kembali ke notifikasi'),
  );

  @override
  Widget build(BuildContext context) {
    if (!identical(_initialSession, widget.session)) return Center(child: _inbox);
    if (!_ready) return const Center(child: CircularProgressIndicator());
    final provider = pencapaianPkgProvider(widget.session);
    final state = ref.watch(provider);
    return state.when(
      skipLoadingOnRefresh: false,
      loading: () => const Center(
        child: CircularProgressIndicator(semanticsLabel: 'Memuat pencapaian PKG'),
      ),
      error: (error, _) => ListView(children: [
        ErrorPanel(
          message: error is PencapaianPkgException
              ? error.message
              : 'Gagal memuat pencapaian PKG.',
          onRetry: () => ref.invalidate(provider),
        ),
        if (widget.id != null) _inbox,
      ]),
      data: (data) {
        final focus = widget.id == null ? null : data.karakter.items.where((item) => item.id == widget.id).firstOrNull;
        return RefreshIndicator(
        onRefresh: () async {
          try {
            ref.invalidate(provider);
            await ref.read(provider.future);
          } catch (_) {
            // The AsyncValue displays the error and retry action.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: pkgPagePadding(MediaQuery.sizeOf(context).width),
          children: [
            if (widget.id != null) ...[
              const PkgSectionTitle('Dari notifikasi', icon: Icons.notifications_outlined),
              if (focus != null)
                _Character(focus, highlighted: true)
              else
                const Text('Karakter ini tidak tersedia.'),
              _inbox,
            ],
            PkgHero(
              title: '${data.karakter.denganBukti}/${data.karakter.total} karakter',
              subtitle: 'Dengan pengajuan terverifikasi',
            ),
            _CharacterSummary(data.karakter),
            _Attendance(data.presensi),
            const SizedBox(height: 16),
            PkgGrid(maxColumns: 3, minWidth: 270, children: [
              for (final item in data.karakter.items)
                if (!identical(item, focus)) _Character(item),
            ]),
          ],
        ),
      );
      },
    );
  }
}

class _Attendance extends StatelessWidget {
  const _Attendance(this.data);
  final PresensiPkg data;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(data.label, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          const Text('Mencakup semua catatan, bukan khusus kegiatan PKG. '
              'Tanggal tanpa catatan tidak dihitung sebagai absen.'),
          const SizedBox(height: 12),
          Text('${data.tercatat} tercatat · ${data.terverifikasi} terverifikasi'),
          for (final status in attendanceStatuses.entries)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('${status.value}: ${data.statusTercatat[status.key]} tercatat'
                  ' · ${data.statusTerverifikasi[status.key]} terverifikasi'),
            ),
        ],
      ),
    ),
  );
}

class _CharacterSummary extends StatelessWidget {
  const _CharacterSummary(this.data);
  final CakupanKarakter data;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('29 Karakter Luhur', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          semanticsLabel: 'Karakter dengan pengajuan terverifikasi: ${data.denganBukti} dari ${data.total}',
          minHeight: 10,
          value: data.total == 0 ? 0 : (data.denganBukti / data.total).clamp(0.0, 1.0),
        ),
        const SizedBox(height: 12),
        Text('${data.total} karakter tersedia'),
        Text('${data.terpetakan} karakter terpetakan ke tugas'),
        Text('${data.denganBukti} karakter dengan pengajuan terverifikasi'),
        const SizedBox(height: 8),
        const Text('Karakter dihitung sekali setelah pengajuan terverifikasi. '
            'Perubahan tautan hanya berlaku untuk pengajuan baru. '
            'Ini bukan penilaian penguasaan karakter.'),
        if (data.items.isEmpty) const Text('Belum ada karakter dalam katalog.'),
      ],
    ),
  );
}

class _Character extends StatelessWidget {
  const _Character(this.data, {this.highlighted = false});
  final bool highlighted;
  final BuktiKarakter data;

  @override
  Widget build(BuildContext context) => Card(
    color: highlighted ? Theme.of(context).colorScheme.primaryContainer : null,
    child: ListTile(
      textColor: highlighted ? Theme.of(context).colorScheme.onPrimaryContainer : null,
      leading: Icon(highlighted ? Icons.star : data.terverifikasi > 0
          ? Icons.verified : data.menunggu > 0 ? Icons.hourglass_top : Icons.circle_outlined,
        color: highlighted ? Theme.of(context).colorScheme.onPrimaryContainer : Theme.of(context).colorScheme.primary),
      title: Text('${data.nomor}. ${data.nama}'),
      subtitle: Text([
        if (data.kategori case final kategori? when kategori.isNotEmpty) kategori,
        data.tugas == 0
            ? 'Belum ada tugas terpetakan'
            : '${data.tugas} tugas terpetakan',
        '${data.terverifikasi} pengajuan terverifikasi',
        '${data.menunggu} pengajuan menunggu verifikasi',
      ].join('\n')),
    ),
  );
}
