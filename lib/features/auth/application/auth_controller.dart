import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/network/api_result.dart';
import '../../../core/storage/session_store.dart';

enum AuthStatus { unknown, unauthenticated, authenticated }

class AuthState {
  const AuthState({
    required this.status,
    this.session,
    this.error,
    this.submitting = false,
  });

  const AuthState.unknown()
      : status = AuthStatus.unknown,
        session = null,
        error = null,
        submitting = false;

  final AuthStatus status;
  final AuthSession? session;
  final String? error;
  final bool submitting;

  bool get isAuthenticated => status == AuthStatus.authenticated;

  /// Cek permission dari daftar yang dikirim backend (`role.permissions`).
  bool can(String permission) => session?.can(permission) ?? false;

  AuthState copyWith({
    AuthStatus? status,
    AuthSession? session,
    String? error,
    bool? submitting,
    bool clearError = false,
    bool clearSession = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      session: clearSession ? null : (session ?? this.session),
      error: clearError ? null : (error ?? this.error),
      submitting: submitting ?? this.submitting,
    );
  }
}

/// Sumber kebenaran status login. Router menonton provider ini.
class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() {
    Future.microtask(restoreSession);
    return const AuthState.unknown();
  }

  /// Dipanggil saat start: pakai token tersimpan, verifikasi ke `/me`.
  Future<void> restoreSession() async {
    final initialState = state;
    if (initialState.submitting) return;
    final repo = ref.read(authRepositoryProvider);
    final snapshot = await repo.restoreSnapshot();
    if (!identical(state, initialState)) return;
    if (snapshot == null || snapshot.session.isExpired) {
      if (snapshot != null) await repo.logout(expected: snapshot);
      if (await repo.restore() != null || !identical(state, initialState)) return;
      state = const AuthState(status: AuthStatus.unauthenticated);
      return;
    }

    final stored = snapshot.session;
    // Endpoint verifikasi berbeda: token siswa/ortu ditolak oleh `/me` staff.
    final result = stored.actor.isGenerus
        ? await repo.meGenerus(expected: snapshot)
        : await repo.me(expected: snapshot);
    final current = await repo.restoreSnapshot();
    if (!identical(state, initialState) || !snapshot.isSameSession(current)) {
      return;
    }
    if (result.ok && result.data != null) {
      state = AuthState(
        status: AuthStatus.authenticated,
        session: result.data,
      );
      return;
    }

    // Offline: tetap izinkan masuk hanya jika sesi tersimpan masih aktif.
    if (result.isNetworkError) {
      state = AuthState(status: AuthStatus.authenticated, session: stored);
      return;
    }
    state = AuthState(
      status: AuthStatus.unauthenticated,
      error: result.error,
    );
  }

  Future<bool> login({
    required String username,
    required String password,
  }) async {
    state = state.copyWith(submitting: true, clearError: true);
    final result = await ref
        .read(authRepositoryProvider)
        .login(username: username, password: password);
    return _finishLogin(result);
  }

  /// Login siswa dengan NIS.
  Future<bool> loginSiswa({
    required String nis,
    required String password,
  }) async {
    state = state.copyWith(submitting: true, clearError: true);
    final result = await ref
        .read(authRepositoryProvider)
        .loginSiswa(nis: nis, password: password);
    return _finishLogin(result);
  }

  /// Login orang tua dengan username wali.
  Future<bool> loginOrtu({
    required String username,
    required String password,
  }) async {
    state = state.copyWith(submitting: true, clearError: true);
    final result = await ref
        .read(authRepositoryProvider)
        .loginOrtu(username: username, password: password);
    return _finishLogin(result);
  }

  Future<bool> _finishLogin(ApiResult<AuthSession> result) async {
    final session = result.data;
    if (result.ok && session != null) {
      final previous = state;
      final current = await ref.read(authRepositoryProvider).restore();
      if (!identical(current, session) || !identical(state, previous)) {
        return false;
      }
      state = AuthState(status: AuthStatus.authenticated, session: session);
      return true;
    }

    // Kredensial login yang salah tidak membatalkan sesi yang sudah valid.
    state = AuthState(
      status: state.isAuthenticated
          ? AuthStatus.authenticated
          : AuthStatus.unauthenticated,
      session: state.session,
      error: result.error ?? 'Login gagal',
    );
    return false;
  }

  void onRotated(AuthSession previous, AuthSession next) {
    if (state.isAuthenticated && identical(state.session, previous)) {
      state = state.copyWith(session: next);
    }
  }

  Future<void> logout() async {
    final session = state.session;
    if (session == null) return;
    final repo = ref.read(authRepositoryProvider);
    final snapshot = await repo.restoreSnapshot();
    // The store may already contain a new login not yet reflected in the UI.
    if (!identical(state.session, session) ||
        (snapshot != null && !identical(snapshot.session, session))) {
      return;
    }
    if (snapshot != null) {
      try {
        if (!session.isGuru) {
          await ref.read(fcmPushServiceProvider).revokeCurrentToken(snapshot);
        }
      } catch (_) {
        // Push cleanup is best effort; do not block logout if it fails.
      }
      await repo.logout(expected: snapshot);
    }
    if (await repo.restoreSnapshot() != null ||
        !identical(state.session, session) ||
        state.status == AuthStatus.unauthenticated) {
      return;
    }
    state = AuthState(
      status: AuthStatus.unauthenticated,
      submitting: state.submitting,
    );
  }

  /// Dipanggil interceptor ketika server membalas 401.
  void onServerRejectedToken() {
    if (state.status == AuthStatus.unauthenticated) return;
    state = const AuthState(
      status: AuthStatus.unauthenticated,
      error: 'Sesi berakhir. Silakan masuk kembali.',
    );
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);
