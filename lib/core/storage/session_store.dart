import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Sesi login yang dapat disimpan secara aman.
/// Jenis pemilik token. Backend punya dua tabel akun berbeda:
/// `users` (admin/pamong, endpoint `/login`) dan `siswa` (siswa & orang tua,
/// endpoint `/siswa/login` dan `/ortu/login`). Token keduanya sama-sama
/// Sanctum, tetapi endpoint yang boleh diakses berbeda — karena itu jenis
/// aktor harus ikut dipersist, bukan disimpulkan dari `role`.
enum AuthActor {
  staff,
  siswa,
  ortu;

  static AuthActor parse(Object? raw) => switch ('$raw') {
        'siswa' => AuthActor.siswa,
        'ortu' => AuthActor.ortu,
        _ => AuthActor.staff,
      };

  /// Siswa & ortu memakai antarmuka pembinaan (tugas, quran, materi),
  /// bukan antarmuka administrasi.
  bool get isGenerus => this != AuthActor.staff;
}

class AuthSession {
  const AuthSession({
    required this.token,
    required this.expiresAt,
    required this.username,
    required this.role,
    required this.permissions,
    this.actor = AuthActor.staff,
    this.userId,
    this.email,
    this.phone,
    this.lastLoginAt,
    this.displayName,
    this.mustChangePassword = false,
  });

  final bool mustChangePassword;
  bool get isGuru => actor == AuthActor.staff && role == 'guru';
  String? get kbmRole => switch ((actor, role)) {
    (AuthActor.siswa, 'siswa') => 'siswa',
    (AuthActor.staff, 'teacher' || 'admin' || 'guru') => role,
    _ => null,
  };

  final String token;
  final DateTime? expiresAt;
  final String username;
  final String? role;
  final List<String> permissions;

  /// Pemilik token: staff (users) vs siswa/ortu (tabel siswa).
  final AuthActor actor;

  /// Nama yang enak dibaca di AppBar (nama siswa / nama staff).
  final String? displayName;

  /// Field profil dari `GET /me` — dipakai layar Profil. Null bila sesi dibuat
  /// dari respons login yang tidak mengirimkannya.
  final int? userId;
  final String? email;
  final String? phone;
  final DateTime? lastLoginAt;

  bool get isExpired =>
      expiresAt != null && DateTime.now().isAfter(expiresAt!);

  bool can(String permission) => permissions.contains(permission);

  Map<String, dynamic> toJson() => {
        'token': token,
        'must_change_password': mustChangePassword,
        'expires_at': expiresAt?.toIso8601String(),
        'username': username,
        'role': role,
        'permissions': permissions,
        'actor': actor.name,
        'display_name': displayName,
        'user_id': userId,
        'email': email,
        'phone': phone,
        'last_login_at': lastLoginAt?.toIso8601String(),
      };

  static AuthSession? fromJson(Map<String, dynamic> json) {
    final token = json['token'];
    if (token is! String || token.isEmpty) return null;
    return AuthSession(
      token: token,
      mustChangePassword: json['must_change_password'] == true ||
          (json['role'] == 'guru' && json['must_change_password'] != false),
      expiresAt: DateTime.tryParse('${json['expires_at']}'),
      username: '${json['username'] ?? ''}',
      role: json['role'] as String?,
      permissions: (json['permissions'] as List?)
              ?.map((e) => '$e')
              .toList(growable: false) ??
          const <String>[],
      actor: AuthActor.parse(json['actor']),
      displayName: json['display_name'] as String?,
      userId: json['user_id'] as int?,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      lastLoginAt: DateTime.tryParse('${json['last_login_at']}'),
    );
  }

  AuthSession copyWith({String? token, DateTime? expiresAt}) => AuthSession(
        token: token ?? this.token,
        expiresAt: expiresAt ?? this.expiresAt,
        username: username,
        mustChangePassword: mustChangePassword,
        role: role,
        permissions: permissions,
        actor: actor,
        displayName: displayName,
        userId: userId,
        email: email,
        phone: phone,
        lastLoginAt: lastLoginAt,
      );
}

/// Sesi yang dipakai satu request. Login baru punya identitas berbeda walaupun
/// backend mengembalikan bearer token yang sama.
class SessionSnapshot {
  SessionSnapshot._(this.session, [Object? identity])
      : _identity = identity ?? Object();

  final AuthSession session;
  final Object _identity;

  bool isSameSession(SessionSnapshot? other) =>
      identical(_identity, other?._identity);
}

/// Menyerialkan perubahan cache dan penyimpanan supaya perbandingan sesi dan
/// mutasinya atomik, termasuk saat beberapa respons 401 tiba bersamaan.
abstract class SessionStore {
  Future<void> _pending = Future<void>.value();
  bool _loaded = false;
  SessionSnapshot? _current;

  Future<AuthSession?> _load();
  Future<void> _persist(AuthSession? session);

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _pending.then((_) => action());
    _pending = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<SessionSnapshot?> readSnapshot() => _enqueue(() async {
        if (!_loaded) {
          final session = await _load();
          if (session != null) _current = SessionSnapshot._(session);
          _loaded = true;
        }
        return _current;
      });

  Future<AuthSession?> read() async => (await readSnapshot())?.session;

  Future<void> _set(SessionSnapshot? snapshot) async {
    _loaded = true;
    _current = snapshot;
    await _persist(snapshot?.session);
  }

  Future<void> write(AuthSession session) =>
      _enqueue(() => _set(SessionSnapshot._(session)));

  Future<void> clear() => _enqueue(() => _set(null));

  /// Abaikan balasan profil bila sesi atau profil berubah selama request.
  Future<bool> updateProfileIfCurrent(
    SessionSnapshot expected,
    AuthSession session,
  ) => _enqueue(() async {
        if (!identical(_current, expected)) return false;
        await _set(SessionSnapshot._(session, expected._identity));
        return true;
      });

  /// Refresh mengganti kredensial, tetapi tidak menimpa metadata profil terbaru.
  Future<AuthSession?> rotateIfCurrent(
    SessionSnapshot expected, {
    required String token,
    DateTime? expiresAt,
  }) => _enqueue(() async {
        final current = _current;
        if (current == null || !expected.isSameSession(current)) return null;
        final next = current.session.copyWith(token: token, expiresAt: expiresAt);
        await _set(SessionSnapshot._(next));
        return next;
      });

  /// [onCleared] berjalan sebelum mutasi sesi berikutnya; callback jangan await
  /// operasi store. Pembaruan profil saja tidak mengubah identitas sesi.
  Future<bool> clearIfCurrent(
    SessionSnapshot expected, {
    void Function()? onCleared,
  }) => _enqueue(() async {
        if (!expected.isSameSession(_current)) return false;
        await _set(null);
        onCleared?.call();
        return true;
      });
}

class SecureSessionStore extends SessionStore {
  SecureSessionStore({FlutterSecureStorage? storage, bool staging = false})
      : _key = staging ? 'pkg_staging_auth_session_v1' : 'pkg_auth_session_v1',
        _secure = storage ?? const FlutterSecureStorage(
          aOptions: AndroidOptions(resetOnError: false),
        );

  final String _key;

  final FlutterSecureStorage _secure;
  bool _fallback = false;

  /// Operasi secure storage terakhir gagal; cache proses tetap digunakan.
  bool get usingFallback => _fallback;

  @override
  Future<AuthSession?> _load() async {
    String? raw;
    try {
      raw = await _secure.read(key: _key);
    } catch (_) {
      _fallback = true;
      return null;
    }
    if (raw == null || raw.isEmpty) return null;
    try {
      return AuthSession.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // Abaikan data yang rusak. Jangan baca atau hapus legacy plain prefs.
      return null;
    }
  }

  @override
  Future<void> _persist(AuthSession? session) async {
    try {
      if (session == null) {
        await _secure.delete(key: _key);
      } else {
        await _secure.write(key: _key, value: jsonEncode(session.toJson()));
      }
      _fallback = false;
    } catch (_) {
      // Cache sudah diperbarui. Jangan jatuh ke penyimpanan plaintext.
      _fallback = true;
    }
  }
}

/// Store in-memory untuk test.
class MemorySessionStore extends SessionStore {
  @override
  Future<AuthSession?> _load() async => null;

  @override
  Future<void> _persist(AuthSession? session) async {}
}
