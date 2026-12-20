import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../app/providers.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../auth/application/auth_controller.dart';

class AdminAccountsScreen extends ConsumerStatefulWidget {
  const AdminAccountsScreen({super.key});
  @override
  ConsumerState<AdminAccountsScreen> createState() => _AdminAccountsState();
}

class _AdminAccountsState extends ConsumerState<AdminAccountsScreen> {
  final search = TextEditingController();
  String role = 'pamong';
  String? error;
  int page = 1, last = 1;
  bool busy = false, rename = false, reset = false;
  List<Map> accounts = [];
  Dio get dio => ref.read(dioProvider);
  bool get allowed {
    final auth = ref.read(authControllerProvider);
    return NavigationPolicy(auth).isAdmin && auth.session?.isExpired == false;
  }

  @override
  void initState() {
    super.initState();
    Future.microtask(load);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Map checked(Response response) {
    if (response.statusCode != 200 || response.data is! Map) {
      throw const FormatException();
    }
    return response.data as Map;
  }

  Future<void> load() async {
    if (!mounted || !allowed || busy) return;
    setState(() { busy = true; accounts = []; error = null; });
    try {
      final caps = checked(await dio.get('/admin/capabilities'))['data']['accounts'][role];
      if (!mounted || !allowed) return;
      final body = checked(await dio.get('/admin/accounts/$role', queryParameters: {
        'page': page, 'search': search.text.trim(),
      }));
      if (!mounted || !allowed) return;
      last = body['meta']['last_page'] as int;
      rename = caps['can_rename'] == true &&
          (role == 'pamong' || caps['reservation_version'] == 1);
      reset = caps['can_reset_password'] == true;
      accounts = List<Map>.from(body['data'] as List);
    } catch (_) {
      error = 'Daftar akun tidak tersedia.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(Map account, {required bool password}) async {
    if (busy || !allowed) return;
    final token = ref.read(authControllerProvider).session?.token;
    final id = account['id'] as int;
    final path = '/admin/accounts/$role/$id';
    final label = role == 'siswa' ? 'NIS' : 'username';
    String login = '';
    final confirmed = await showPkgSheet<bool>(context, builder: (c) => Column(
      mainAxisSize: MainAxisSize.min, children: [
        Text(password ? 'Reset kata sandi?' : 'Ubah $label', style: Theme.of(c).textTheme.titleLarge),
        const SizedBox(height: 12),
        Text('$role • ${account['name']} (${account['username']})'),
        if (password) const Text('Kata sandi lama tidak akan berlaku. Kata sandi baru hanya ditampilkan sekali.')
        else TextField(
          maxLength: role == 'siswa' ? 20 : role == 'ortu' ? 50 : 120,
          onChanged: (v) => login = v.trim(),
          decoration: InputDecoration(labelText: role == 'siswa' ? 'NIS baru' : 'Username baru'),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 12, children: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(password ? 'Reset' : 'Simpan')),
        ]),
      ],
    ));
    bool sameSession() => mounted && allowed && ref.read(authControllerProvider).session?.token == token;
    if (confirmed != true || !sameSession() || (!password && login.isEmpty)) return;
    if (!password && role != 'pamong') {
      if (!mounted) return;
      final approved = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
        title: Text('Konfirmasi perubahan $label'),
        scrollable: true,
        content: Text('${account['name']} ($role)\n${account['username']} → $login\n\n'
            'Identitas lama tidak dapat digunakan kembali untuk peran ini. Kata sandi tidak berubah.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Konfirmasi')),
        ],
      ));
      if (approved != true || !sameSession()) return;
    }
    setState(() => busy = true);
    try {
      final result = checked(password
          ? await dio.post('$path/reset-password', data: {'confirm': true})
          : await dio.patch(path, data: {
              'username': login,
              if (role != 'pamong') ...{
                'current_username': account['username'],
                'confirm': true,
              },
            }));
      if (!mounted || !sameSession()) return;
      if (password) {
        final secret = result['data']['temporary_password'] as String;
        if (secret.isEmpty) throw const FormatException();
        await showDialog<void>(context: context, barrierDismissible: false, builder: (c) => AlertDialog(
          title: const Text('Kata sandi sementara'),
          content: Consumer(builder: (_, ref, _) => Text(
            ref.watch(authControllerProvider).session?.token == token ? secret : 'Sesi berakhir',
          )),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Tutup'))],
        ));
      }
    } catch (e) {
      if (!sameSession() || !mounted) return;
      final status = e is DioException ? e.response?.statusCode : null;
      final message = !password && status == 422
          ? 'Identitas tidak valid atau sudah dicadangkan.'
          : !password && status == 409
              ? 'Perubahan diblokir. Periksa identitas dan kesiapan kata sandi.'
              : 'Perubahan tidak dapat dikonfirmasi. Periksa akun.';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      if (password) return;
    } finally {
      if (mounted) setState(() => busy = false);
    }
    if (!password) await load();
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    if (!NavigationPolicy(auth).isAdmin || auth.session?.isExpired != false) {
      return const Scaffold(body: Center(child: Text('Akses khusus admin.')));
    }
    return Scaffold(appBar: AppBar(title: const Text('Kelola akun')), body: ListView(
      padding: pkgPagePadding(MediaQuery.sizeOf(context).width, maxWidth: 760), children: [
        const PkgHero(title: 'Direktori akun', subtitle: 'Pilih peran dan periksa identitas sebelum mengubah akses.'),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (final r in const ['pamong', 'siswa', 'ortu']) ChoiceChip(
            label: Text(r), selected: r == role,
            onSelected: busy ? null : (_) { role = r; page = 1; search.clear(); load(); },
          ),
        ]),
        TextField(controller: search, enabled: !busy, maxLength: 120,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) { page = 1; load(); },
          decoration: InputDecoration(labelText: 'Cari akun', suffixIcon: IconButton(
            icon: PkgSwap(child: busy ? const Icon(Icons.hourglass_top, key: ValueKey('busy')) : const Icon(Icons.search)),
            onPressed: busy ? null : () { page = 1; load(); },
          )),
        ),
        if (busy) const PkgSkeleton(height: 72),
        if (error != null) TextButton(onPressed: load, child: Text('$error Coba lagi'))
        else if (!busy && accounts.isEmpty) const Text('Akun tidak ditemukan.'),
        for (final (index, row) in accounts.indexed) PkgStagger(
          key: ValueKey((role, row['id'])), index: index, id: ('account', role, row['id']),
          child: Card(child: ListTile(
          title: Text('${row['name']}'), subtitle: Text('${row['username']}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (rename && row['can_rename'] == true) IconButton(tooltip: role == 'siswa' ? 'Ubah NIS' : 'Ubah username', icon: const Icon(Icons.edit), onPressed: busy ? null : () => change(row, password: false)),
            if (reset) IconButton(tooltip: 'Reset kata sandi', icon: const Icon(Icons.key), onPressed: busy ? null : () => change(row, password: true)),
          ]),
        ))),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          IconButton(onPressed: busy || page <= 1 ? null : () { page--; load(); }, icon: const Icon(Icons.chevron_left)),
          Text('$page / $last'),
          IconButton(onPressed: busy || page >= last ? null : () { page++; load(); }, icon: const Icon(Icons.chevron_right)),
        ]),
      ],
    ));
  }
}
