import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../core/notifications/local_notifications.dart';
import '../../shared/widgets/pkg_ui.dart';
import 'notification_center.dart';

class NotificationSettingsScreen extends ConsumerStatefulWidget {
  const NotificationSettingsScreen({super.key});
  @override
  ConsumerState<NotificationSettingsScreen> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<NotificationSettingsScreen> {
  static const channel = MethodChannel('pkgenerus/push');
  bool saving = false;

  void message(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> confirm(String text, String action) async => mounted && await showDialog<bool>(
    context: context, builder: (context) => AlertDialog(title: const Text('Izin notifikasi'),
      content: Text(text), actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ])) == true;

  NotificationTone tone = NotificationTone.chat;

  Future<void> channelSettings() async {
    try {
      await channel.invokeMethod<void>('channelSettings', tone.channelId);
    } catch (_) {
      message('Buka Pengaturan Android > Aplikasi > Notifikasi.');
    }
  }

  Future<void> permission() => checkPermission();

  Future<void> checkPermission({NotificationTone? testSound}) async {
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        var status = await channel.invokeMethod<String>('status');
        final rationale = status == 'rationale';
        if (rationale && !await confirm('Izinkan pemberitahuan aktivitas di luar aplikasi. Kotak masuk tetap tersedia tanpa izin.', 'Lanjutkan')) return;
        if (status == 'request' || rationale) status = await channel.invokeMethod<String>('request', rationale);
        if (status == 'settings') {
          if (await confirm('Notifikasi diblokir. Aktifkan melalui pengaturan aplikasi.', 'Buka pengaturan')) {
            await channel.invokeMethod<void>('settings');
          }
          return;
        }
        if (status != 'granted') return message('Izin belum diberikan. Kotak masuk tetap tersedia.');
      } else if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        final settings = await FirebaseMessaging.instance.requestPermission();
        if (settings.authorizationStatus != AuthorizationStatus.authorized) return message('Periksa izin notifikasi di Pengaturan.');
      } else {
        return message('Push tidak didukung pada perangkat ini.');
      }
      if (!mounted) return;
      if (testSound != null) {
        final local = ref.read(notifikasiLokalProvider);
        if (local is FlutterLocalNotifikasi) {
          await local.testSound(testSound);
        } else {
          await local.tampilkan(
            id: 160025,
            judul: 'Tes bunyi PKGenerus',
            isi: 'Notifikasi lokal dari perangkat ini. Tidak dikirim ke akun lain.',
          );
        }
        message('Jika senyap, periksa volume, Jangan Ganggu, dan kanal ${testSound.label}.');
      } else {
        ref.read(fcmPushServiceProvider).retry();
        message('Izin notifikasi aktif.');
      }
    } catch (_) {
      message('Tidak dapat memeriksa izin notifikasi.');
    }
  }

  Future<void> save(NotificationApi api, Map patch) async {
    if (!mounted || saving || api != ref.read(notificationApiProvider)) return;
    setState(() => saving = true);
    try {
      await api.request('/preferences', method: 'PATCH', data: patch);
      if (mounted && api == ref.read(notificationApiProvider)) {
        ref.invalidate(notificationPreferencesProvider);
        if (patch['push_enabled'] == true) await permission();
      }
    } catch (_) {
      message('Gagal menyimpan pengaturan. Coba lagi.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> quiet(NotificationApi api) async {
    final start = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 21, minute: 0), helpText: 'Mulai (WIB)');
    if (!mounted || start == null) return;
    final end = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 6, minute: 0), helpText: 'Selesai (WIB)');
    if (end == null) return;
    if (start == end) return message('Waktu mulai dan selesai harus berbeda.');
    String fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    await save(api, {'quiet_start': fmt(start), 'quiet_end': fmt(end)});
  }

  @override
  Widget build(BuildContext context) {
    final api = ref.watch(notificationApiProvider);
    final prefs = ref.watch(notificationPreferencesProvider);
    return Scaffold(appBar: AppBar(title: const Text('Pengaturan notifikasi')),
      body: SafeArea(child: LayoutBuilder(builder: (context, bounds) => ListView(
        padding: pkgPagePadding(bounds.maxWidth, maxWidth: 720),
        children: [
        const PkgHero(title: 'Notifikasi', subtitle: 'Atur bunyi perangkat dan pemberitahuan akun secara terpisah.'),
        const SizedBox(height: 24),
        const PkgSectionTitle('Perangkat ini', icon: Icons.phone_android),
        const SizedBox(height: 8),
        Card(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(title: const Text('Periksa atau izinkan notifikasi perangkat'),
            trailing: const Icon(Icons.notifications_active_outlined), onTap: permission),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) ...[
            const Divider(),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: DropdownButtonFormField<NotificationTone>(
                initialValue: tone,
                decoration: const InputDecoration(labelText: 'Kanal bunyi'),
                isExpanded: true,
                itemHeight: null,
                items: [for (final item in NotificationTone.values)
                  DropdownMenuItem(value: item, child: Text(item.label))],
                onChanged: (value) {
                  if (value != null) setState(() => tone = value);
                },
              )),
            ListTile(title: const Text('Tes bunyi notifikasi'),
              subtitle: const Text('Hanya di HP ini. Mengikuti volume, kanal, dan mode Jangan Ganggu Android.'),
              trailing: const Icon(Icons.volume_up_outlined),
              onTap: () => checkPermission(testSound: tone)),
            ListTile(title: const Text('Pengaturan kanal Android'),
              subtitle: Text(tone.label), trailing: const Icon(Icons.open_in_new),
              onTap: channelSettings),
          ],
        ])),
        const SizedBox(height: 24),
        const PkgSectionTitle('Akun', icon: Icons.person_outline),
        const SizedBox(height: 8),
        if (saving || prefs.isLoading) const LinearProgressIndicator(),
        if (prefs.hasError) ListTile(title: const Text('Pengaturan tidak tersedia. Periksa koneksi atau dukungan server.'),
          subtitle: Align(alignment: AlignmentDirectional.centerStart, child: TextButton(
            onPressed: () => ref.invalidate(notificationPreferencesProvider), child: const Text('Coba lagi')))),
        if (prefs.value case final Map p when api != null) ...[
          SwitchListTile(title: const Text('Notifikasi push'), subtitle: const Text('Kotak masuk tetap aktif saat push dimatikan.'),
            value: p['push_enabled'] == true, onChanged: saving ? null : (v) => save(api, {'push_enabled': v})),
          SwitchListTile(title: const Text('Sembunyikan tujuan notifikasi'), subtitle: const Text('Isi pesan pribadi tidak pernah ditampilkan di push.'),
            value: p['hide_preview'] != false, onChanged: saving ? null : (v) => save(api, {'hide_preview': v})),
          ListTile(title: const Text('Jam tenang (WIB)'), onTap: saving ? null : () => quiet(api),
            subtitle: Text(p['quiet_start'] == null ? 'Tidak aktif' : '${p['quiet_start']} – ${p['quiet_end']}'),
            trailing: p['quiet_start'] == null ? const Icon(Icons.schedule) : IconButton(tooltip: 'Nonaktifkan jam tenang',
              onPressed: saving ? null : () => save(api, {'quiet_start': null, 'quiet_end': null}), icon: const Icon(Icons.clear))),
          const Divider(height: 32),
          const PkgSectionTitle('Kategori push', icon: Icons.tune),
          for (final key in ['direct_push', 'group_push'])
            if (p[key] is bool) SwitchListTile(title: Text(key == 'direct_push' ? 'Pesan pribadi' : 'Pesan grup'),
              value: p[key] == true, onChanged: saving || p['categories']?['chat'] != true ? null : (v) => save(api, {key: v})),
          if (p['muted_threads'] case final List threads)
            for (final key in threads) ListTile(title: Text('Dibisukan: $key'),
              subtitle: Align(alignment: AlignmentDirectional.centerStart, child: TextButton(
                onPressed: saving ? null : () => save(api, {'thread': key, 'muted': false}), child: const Text('Aktifkan')))),
          for (final e in categories.entries) SwitchListTile(title: Text(e.value),
            value: p['categories']?[e.key] == true,
            onChanged: saving ? null : (v) => save(api, {'categories': {e.key: v}})),
        ],
      ]))));
  }
}
