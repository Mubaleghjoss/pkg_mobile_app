import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/api_config.dart';
import '../../../shared/motion/motion.dart';
import '../../../shared/widgets/pkg_logo.dart';
import '../../../shared/widgets/pkg_ui.dart';
import '../../../shared/widgets/state_widgets.dart';
import '../application/auth_controller.dart';
import '../../presensi/presentation/face_camera_screen.dart';

const bool faceLocalDemo = bool.fromEnvironment(
  'PKG_FACE_LOCAL_DEMO',
  defaultValue: false,
);

@visibleForTesting
bool get isFaceLocalDemoEnabled => faceLocalDemo;

void openFaceLocalDemo(BuildContext context) {
  if (!faceLocalDemo) return;
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const FaceCameraScreen()));
}

/// Guru memakai endpoint yang sama dengan pamong, tanpa akses menu staf.
///
/// Backend memakai tiga endpoint berbeda karena tabel akunnya berbeda:
/// - Pamong/Admin → `POST /login` (`username` + `password`, tabel `users`)
/// - Siswa        → `POST /siswa/login` (`nis` + `password`, tabel `siswa`)
/// - Orang tua    → `POST /ortu/login` (`username` wali + `password`)
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.redirectAfterLogin});

  final String? redirectAfterLogin;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  @override
  void dispose() {
    _idCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  final _formKey = GlobalKey<FormState>();
  final _idCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  bool _obscure = true;
  int _account = 0;
  static const _roles = ['Pamong', 'Siswa', 'Orang tua', 'Guru'];

  ({String label, IconData icon, String hint}) get _mode =>
      switch (_account) {
        3 => (
          label: 'Username, email, atau nomor HP',
          icon: Icons.school_outlined,
          hint: 'Khusus Guru KBM. Gunakan nomor terdaftar (10–15 digit tanpa spasi).',
        ),
        1 => (
          label: 'NIS siswa',
          icon: Icons.badge_outlined,
          hint: 'Masuk dengan NIS dan password yang diberikan pamong.',
        ),
        2 => (
          label: 'Username wali',
          icon: Icons.family_restroom_outlined,
          hint:
              'Akun wali dibuat pamong. Orang tua hanya bisa memantau '
              'dan memberi komentar.',
        ),
        _ => (
          label: 'Username',
          icon: Icons.person_outline,
          hint:
              'Untuk admin dan pamong. Login dibatasi 5 percobaan '
              'per 5 menit.',
        ),
      };

  Future<bool> _submit() async {
    final auth = ref.read(authControllerProvider);
    if (auth.submitting || auth.isAuthenticated) return false;
    if (!(_formKey.currentState?.validate() ?? false)) return false;
    final notifier = ref.read(authControllerProvider.notifier);
    final id = _idCtrl.text.trim();
    final pass = _passwordCtrl.text;

    FocusScope.of(context).unfocus();
    return switch (_account) {
      1 => notifier.loginSiswa(nis: id, password: pass),
      2 => notifier.loginOrtu(username: id, password: pass),
      _ => notifier.login(username: id, password: pass),
    };
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final mode = _mode;
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 448),
              child: Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const PkgHero(
                    leading: PkgLogo(size: 64, showRing: true),
                    title: 'PKG Panunggangan',
                    subtitle: 'Portal resmi PKG Panunggangan',
                  ),
                  const SizedBox(height: 24),
                  const PkgSectionTitle('Masuk sebagai'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (var i = 0; i < _roles.length; i++)
                        ChoiceChip(
                          label: Text(_roles[i]),
                          selected: i == _account,
                          onSelected: auth.submitting ? null : (selected) {
                            if (selected) setState(() => _account = i);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    // Reset validation when the account type changes.
                    key: ValueKey('id-$_account'),
                    controller: _idCtrl,
                    autofillHints: ApiConfig.staging ? null : const [AutofillHints.username],
                    textInputAction: TextInputAction.next,
                    keyboardType: _account == 1
                        ? TextInputType.number
                        : TextInputType.text,
                    decoration: InputDecoration(
                      labelText: mode.label,
                      prefixIcon: Icon(mode.icon),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? '${mode.label} wajib diisi'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _passwordCtrl,
                    obscureText: _obscure,
                    autofillHints: ApiConfig.staging ? null : const [AutofillHints.password],
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: 'Password',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(
                        tooltip: _obscure
                            ? 'Tampilkan password'
                            : 'Sembunyikan password',
                        icon: Icon(
                          _obscure
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                    validator: (v) => (v == null || v.isEmpty)
                        ? 'Password wajib diisi'
                        : null,
                  ),
                  if (auth.error != null) ...[
                    const SizedBox(height: 16),
                    PkgStagger(index: 0, id: 'login-error',
                      child: Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.error_outline,
                                size: 18,
                                color: theme.colorScheme.onErrorContainer,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  friendlyError(auth.error!),
                                  style: TextStyle(
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  PkgAsyncButton(
                    label: 'Masuk',
                    onPressed: auth.submitting || auth.isAuthenticated ? null : _submit,
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/scan-qr'),
                    icon: const Icon(Icons.qr_code_scanner_outlined),
                    label: const Text('Scan QR presensi tanpa login'),
                  ),
                  if (faceLocalDemo) ...[
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () => openFaceLocalDemo(context),
                      icon: const Icon(Icons.face_retouching_natural),
                      label: const Text('Demo kamera wajah lokal'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Build demo: tidak login, tidak upload, tidak membuat presensi.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelSmall,
                    ),
                  ],
                  const SizedBox(height: 12),
                  PkgSwap(child: Text(
                    mode.hint, key: ValueKey(_account),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall,
                  )),
                ],
              ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
