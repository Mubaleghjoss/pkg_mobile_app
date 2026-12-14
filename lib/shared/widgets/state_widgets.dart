import 'package:flutter/material.dart';

/// Keep localized validation messages; never show transport diagnostics.
String friendlyError(Object error) {
  final message = error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
  final lower = message.toLowerCase();
  if (lower.contains('timeout') || lower.contains('timed out')) {
    return 'Koneksi terlalu lama. Periksa jaringan dan coba lagi.';
  }
  if (RegExp(r'socketexception|connection (refused|reset|error)|failed host lookup|network is unreachable|clientexception|failed to fetch').hasMatch(lower)) {
    return 'Tidak dapat terhubung. Periksa koneksi internet dan coba lagi.';
  }
  if (message.isEmpty || RegExp(r'exception|https?://|<!doctype|<html|stack trace|^error:|^bad state:').hasMatch(lower)) {
    return 'Permintaan belum berhasil. Silakan coba lagi nanti.';
  }
  return message;
}

/// Panel error seragam dengan tombol coba lagi.
class ErrorPanel extends StatelessWidget {
  const ErrorPanel({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 40, color: scheme.error),
            const SizedBox(height: 12),
            Text(
              friendlyError(message),
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.error),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh),
                label: const Text('Coba lagi'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kartu metrik angka untuk dashboard.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone = color ?? scheme.primary;
    return Card(
      margin: const EdgeInsets.all(2),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: tone, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: Theme.of(context)
                  .textTheme
                  .headlineSmall
                  ?.copyWith(fontWeight: FontWeight.bold, color: tone),
            ),
          ],
        ),
      ),
    );
  }
}

/// Placeholder ketika user tidak punya permission untuk sebuah menu.
class NoPermissionPanel extends StatelessWidget {
  const NoPermissionPanel({super.key, required this.permission});

  final String permission;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.lock_outline, size: 40),
            const SizedBox(height: 12),
            Text(
              'Akun Anda tidak memiliki izin "$permission" '
              'untuk membuka data ini.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
