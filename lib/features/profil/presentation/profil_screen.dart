import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/navigation/navigation_policy.dart';
import '../../../app/theme_controller.dart';
import '../../../core/api_config.dart';
import '../../../core/storage/session_store.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/pkg_logo.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../auth/application/auth_controller.dart';
import '../../server_features/data/server_features_models.dart';
import '../../server_features/presentation/server_feature_detail_screen.dart';

const _profileMaxWidth = 640.0;
const _profileGutter = 16.0;

/// Profil akun: identitas dari `GET /api/v1/me` (disimpan di [AuthSession])
/// plus daftar izin yang dimiliki akun.
class ProfilScreen extends ConsumerWidget {
  const ProfilScreen({super.key, this.inParentShell = false});

  /// The parent shell owns the app bar and system bottom inset in this mode.
  final bool inParentShell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final session = auth.session;
    final webOrigin = Uri.tryParse(ApiConfig.baseUrl);
    final showAdminWebPanels =
        NavigationPolicy(auth).isAdmin &&
        webOrigin != null &&
        webOrigin.scheme == 'https' &&
        webOrigin.host.isNotEmpty &&
        webOrigin.userInfo.isEmpty;

    return Scaffold(
      appBar: inParentShell ? null : AppBar(title: const Text('Profil saya')),
      body: session == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              // The footer owns the bottom inset; Scaffold reserves its space.
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: _profileMaxWidth),
                  child: ListView(
                    padding: const EdgeInsets.all(_profileGutter),
                    children: [
                      _ProfileHero(session: session),
                      const SizedBox(height: 16),
                      _ProfileSection(
                        title: 'Akun',
                        icon: Icons.badge_outlined,
                        children: [
                          if (!inParentShell)
                            _AccountField(
                              'ID pengguna',
                              session.userId?.toString() ?? '-',
                            ),
                          _AccountField('Username', session.username),
                          _AccountField('Email', session.email ?? '-'),
                          _AccountField('Telepon', session.phone ?? '-'),
                          _AccountField(
                            'Login terakhir',
                            _fmt(session.lastLoginAt),
                          ),
                          if (!inParentShell)
                            _AccountField(
                              'Token berlaku s.d.',
                              _fmt(session.expiresAt),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (!inParentShell) ...[
                        _ProfileSection(
                          title: 'Izin (${session.permissions.length})',
                          icon: Icons.verified_user_outlined,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                              child: session.permissions.isEmpty
                                  ? const Text(
                                      'Akun ini tidak memiliki izin khusus.',
                                    )
                                  : Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        for (final permission
                                            in session.permissions)
                                          DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: Theme.of(context).colorScheme.secondaryContainer,
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Padding(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                              child: Text(permission, style: TextStyle(
                                                color: Theme.of(context).colorScheme.onSecondaryContainer,
                                              )),
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      _ProfileSection(
                        title: 'Informasi',
                        icon: Icons.campaign_outlined,
                        children: [
                          ListTile(
                            title: const Text('Pengaturan notifikasi'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.push('/notifications/settings'),
                          ),
                          ListTile(
                            title: const Text('Pengumuman'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.push('/announcements'),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if (NavigationPolicy(auth).isAdmin && !session.isExpired) ...[
                        _ProfileSection(
                          title: 'Administrasi',
                          icon: Icons.admin_panel_settings_outlined,
                          children: [
                            ListTile(
                              title: const Text('Kelola akun'),
                              onTap: () => context.push('/profil/admin/akun'),
                            ),
                            ListTile(title: const Text('Kelola pengumuman'),
                              onTap: () => context.push('/admin/announcements')),
                            for (final group in ['PKG', 'PPG'])
                              ListTile(
                                title: Text('Kelola Materi $group'),
                                onTap: () => context.push('/profil/admin/materi?group=$group'),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (showAdminWebPanels) ...[
                        const _AdminWebPanels(),
                        const SizedBox(height: 16),
                      ],
                      const _ProfileSettings(),
                    ],
                  ),
                ),
              ),
            ),
      bottomNavigationBar: session == null
          ? null
          : _LogoutFooter(onPressed: () => _confirmLogout(context, ref)),
    );
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text('Token akses akan dicabut di server.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: _logoutStyle(dialogContext),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed == true && context.mounted) {
      await ref.read(authControllerProvider.notifier).logout();
    }
  }

  static String _fmt(DateTime? value) {
    if (value == null) return '-';
    final l = value.toLocal();
    String p(int v) => v.toString().padLeft(2, '0');
    return '${l.year}-${p(l.month)}-${p(l.day)} ${p(l.hour)}:${p(l.minute)}';
  }
}

ButtonStyle _logoutStyle(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: colors.error,
    foregroundColor: colors.onError,
  );
}

class _LogoutFooter extends StatelessWidget {
  const _LogoutFooter({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _profileMaxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                _profileGutter,
                8,
                _profileGutter,
                12,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: onPressed,
                  style: _logoutStyle(context),
                  icon: const Icon(Icons.logout),
                  label: const Text(
                    'Keluar dari akun',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.session});

  final AuthSession session;

  @override
  Widget build(BuildContext context) {
    final displayName = session.displayName?.trim();
    return PkgHero(
      leading: const PkgLogo(size: 52, showRing: true),
      title: displayName == null || displayName.isEmpty ? session.username : displayName,
      subtitle: session.actor == AuthActor.ortu
          ? 'Akun orang tua'
          : 'Peran: ${session.role ?? '-'} · ${session.permissions.length} izin',
    );
  }
}

class _ProfileSection extends StatelessWidget {
  const _ProfileSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: PkgSectionTitle(title, icon: icon),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _AccountField extends StatelessWidget {
  const _AccountField(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class _ProfileSettings extends ConsumerWidget {
  const _ProfileSettings();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isDark = ref.watch(themeModeProvider) == ThemeMode.dark;
    final motion = ref.watch(motionProvider);
    const labels = {
      PkgMotionMode.system: 'Ikuti sistem',
      PkgMotionMode.reduce: 'Kurangi animasi',
      PkgMotionMode.off: 'Nonaktif',
    };
    return _ProfileSection(
      title: 'Pengaturan',
      icon: Icons.settings_outlined,
      children: [
        SwitchListTile(
          secondary: Icon(
            isDark ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
          ),
          title: const Text('Mode gelap'),
          subtitle: Text(isDark ? 'Tema gelap aktif' : 'Tema cerah aktif'),
          value: isDark,
          onChanged: (_) => ref.read(themeModeProvider.notifier).toggle(),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        PkgPress(child: ListTile(
          leading: const Icon(Icons.animation),
          title: const Text('Animasi'),
          subtitle: Text(labels[motion.mode]!),
          trailing: const Icon(Icons.expand_more),
          onTap: () async {
            final choice = await showPkgSheet<PkgMotionMode>(context,
              builder: (context) => Column(mainAxisSize: MainAxisSize.min, children: [
                const PkgSectionTitle('Animasi'),
                for (final option in labels.entries)
                  ListTile(
                    title: Text(option.value),
                    selected: motion.mode == option.key,
                    trailing: motion.mode == option.key ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(context, option.key),
                  ),
                const Text('Pengaturan aksesibilitas perangkat selalu diutamakan.'),
              ]),
            );
            if (choice == null || !context.mounted) return;
            await ref.read(motionProvider.notifier).setMode(choice);
          },
        )),
        SwitchListTile(
          secondary: const Icon(Icons.vibration),
          title: const Text('Umpan balik getar'),
          subtitle: const Text('Nonaktif saat animasi dimatikan.'),
          value: motion.haptics && PkgMotion.modeOf(context) != PkgMotionMode.off,
          onChanged: PkgMotion.modeOf(context) == PkgMotionMode.off ? null : (enabled) {
            ref.read(motionProvider.notifier).setHaptics(enabled);
          },
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        ListTile(
          leading: const Icon(Icons.password_outlined),
          title: const Text('Ganti password'),
          subtitle: const Text('Semua sesi lain akan dikeluarkan.'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/profil/password'),
        ),
        const Divider(height: 1, indent: 16, endIndent: 16),
        ListTile(
          leading: const Icon(Icons.integration_instructions_outlined),
          title: const Text('Fitur server'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/fitur-server'),
        ),
      ],
    );
  }
}

class _AdminWebPanels extends StatelessWidget {
  const _AdminWebPanels();

  // Existing staff targets already allowlisted by the server's web bridge.
  static const _panels = [
    (label: 'Target materi', path: '/materi-targets'),
    (label: 'Daftar laporan penyaksian', path: '/laporan-penyaksian'),
    (label: 'Daftar ulang generus', path: '/daftar-ulang-generus'),
  ];

  @override
  Widget build(BuildContext context) => _ProfileSection(
    title: 'Panel web admin',
    icon: Icons.admin_panel_settings_outlined,
    children: [
      for (final panel in _panels)
        ServerFeatureActionTile(
          aksi: ServerFeatureAction(
            label: panel.label,
            tipe: ServerFeatureActionType.web,
            target: panel.path,
            butuhSesiWeb: true,
          ),
        ),
    ],
  );
}
