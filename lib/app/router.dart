import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/admin/presentation/admin_accounts_screen.dart';
import '../features/announcements/announcement_screen.dart';
import '../features/notifications/group_messages_screen.dart';
import '../features/notifications/inbox.dart';
import '../features/notifications/settings.dart';
import '../features/materi/presentation/admin_materi_screen.dart';
import '../features/auth/application/auth_controller.dart';
import '../features/auth/presentation/login_screen.dart';
import '../features/kbm/kbm_screen.dart';
import '../features/app_update/presentation/app_update_coordinator.dart';
import '../features/calendar/presentation/calendar_screen.dart';
import '../features/chat/presentation/chat_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/doa/presentation/doa_screen.dart';
import '../features/game/presentation/arcade_screen.dart';
import '../features/game/presentation/game_screen.dart';
import '../features/gamifikasi/presentation/badge_screen.dart';
import '../features/gamifikasi/presentation/poin_screen.dart';
import '../features/karakter/presentation/karakter_reader_screen.dart';
import '../features/karakter/presentation/karakter_screen.dart';
import '../features/kelas/presentation/atur_binaan_screen.dart';
import '../features/kelas/presentation/kelas_screen.dart';
import '../features/kelompok_binaan/presentation/kelompok_binaan_screen.dart';
import '../features/master_tugas/presentation/master_tugas_screen.dart';
import '../features/materi/presentation/materi_detail_screen.dart';
import '../features/materi/presentation/materi_screen.dart';
import '../features/ortu/presentation/ortu_monitoring_screen.dart';
import '../features/pencapaian_pkg/pencapaian_pkg_screen.dart';
import '../features/presensi/presentation/presensi_form_screen.dart';
import '../features/presensi/presentation/presensi_screen.dart';
import '../features/presensi/presentation/presensi_statistik_screen.dart';
import '../features/presensi/presentation/face_attendance_screen.dart';
import '../features/presensi/presentation/scan_qr_screen.dart';
import '../features/profil/presentation/change_password_screen.dart';
import '../features/profil/presentation/profil_screen.dart';
import '../features/quran/presentation/quran_barcode_screen.dart';
import '../features/quran/presentation/quran_form_screen.dart';
import '../features/quran/presentation/quran_screen.dart';
import '../features/quran/presentation/quran_reader_screen.dart';
import '../features/quran/presentation/qcf_mushaf_screen.dart';
import '../features/siswa/presentation/siswa_detail_screen.dart';
import '../features/siswa/presentation/siswa_form_screen.dart';
import '../features/siswa/presentation/siswa_qr_screen.dart';
import '../features/server_features/presentation/server_feature_detail_screen.dart';
import '../features/server_features/presentation/server_features_screen.dart';
import '../features/siswa/presentation/siswa_screen.dart';
import '../features/tugas/presentation/tugas_riwayat_screen.dart';
import '../features/tugas/presentation/tugas_screen.dart';
import '../features/verifikasi/presentation/verifikasi_screen.dart';
import '../core/api_config.dart';
import '../core/storage/session_store.dart';
import 'package:pkgenerus_app/shared/motion/motion.dart';
import '../shared/widgets/pkg_logo.dart';
import '../shared/widgets/pkg_splash_screen.dart';
import '../shared/widgets/web_page_screen.dart';
import 'navigation/navigation_hubs.dart';
import 'navigation/navigation_policy.dart';
import 'navigation/notification_focus.dart';

export '../shared/widgets/pkg_splash_screen.dart' show PkgSplashScreen;

part 'navigation/pembelajaran_routes.dart';
part 'navigation/profil_server_routes.dart';
part 'navigation/shell_routes.dart';
part 'navigation/siswa_presensi_routes.dart';

/// Halaman dengan transisi geser+fade dari kanan (Material 3 style).
CustomTransitionPage<T> _slidePage<T>({
  required Widget child,
  required GoRouterState state,
  Offset begin = const Offset(0.06, 0),
}) {
  return CustomTransitionPage<T>(
    key: state.pageKey,
    transitionDuration: PkgMotion.enter,
    reverseTransitionDuration: PkgMotion.exit,
    child: child,
    transitionsBuilder: (context, animation, secondary, child) {
      if (!PkgMotion.enabled(context)) return child;
      final curved = animation.drive(CurveTween(curve: PkgMotion.ease));
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: begin, end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Halaman modal: masuk dari bawah. Untuk form & scanner.
CustomTransitionPage<T> _sheetPage<T>({
  required Widget child,
  required GoRouterState state,
}) => _slidePage<T>(child: child, state: state, begin: const Offset(0, 0.10));

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = ValueNotifier<AuthState>(ref.read(authControllerProvider));
  ref.listen<AuthState>(
    authControllerProvider,
    (_, next) => notifier.value = next,
  );
  ref.onDispose(notifier.dispose);

  final router = GoRouter(
    initialLocation: '/',
    refreshListenable: notifier,
    redirect: (context, state) {
      final auth = notifier.value;
      final loc = state.matchedLocation;
      final authRoute = loc == '/splash' || loc == '/login';
      final pendingLink = authRoute
          ? _localDeepLink(state.uri.queryParameters['next'])
          : null;
      if (auth.status == AuthStatus.unknown) {
        return loc == '/splash'
            ? null
            : _authLocation(
                '/splash',
                authRoute || loc == '/'
                    ? pendingLink
                    : _localDeepLink(state.uri.toString()),
              );
      }
      if (!auth.isAuthenticated) {
        // Scan QR presensi tetap publik, termasuk dari layar login.
        if (loc == '/login' || loc == '/scan-qr') return null;
        if (pendingLink != null && Uri.parse(pendingLink).path == '/scan-qr') {
          return pendingLink;
        }
        // Don't carry the previous account's page into a new login on logout.
        return _authLocation('/login', loc == '/splash' ? pendingLink : null);
      }
      if (auth.session?.isGuru == true) {
        return loc == '/kbm' ? null : '/kbm';
      }
      if (authRoute && pendingLink != null) {
        // The destination goes through normal authorization on the next pass.
        return pendingLink;
      }
      return NavigationPolicy(auth).redirectAuthenticated(loc);
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const PkgSplashScreen()),
      GoRoute(
        path: '/login',
        pageBuilder: (_, state) =>
            _slidePage(child: const LoginScreen(), state: state),
      ),
      GoRoute(path: '/monitoring/kbm', pageBuilder: (_, state) =>
          _slidePage(child: const ParentKbmReport(), state: state)),
      GoRoute(path: '/kbm', pageBuilder: (_, state) =>
          _slidePage(child: const KbmScreen(), state: state)),
      GoRoute(path: '/notifications', builder: (_, _) => const InboxScreen()),
      GoRoute(
        path: '/chat/group/:id',
        redirect: (_, state) {
          final session = notifier.value.session;
          final id = _idOf(state);
          return session == null || session.isExpired || session.actor == AuthActor.ortu ||
                  id <= 0 || '$id' != state.pathParameters['id']
              ? '/notifications' : null;
        },
        builder: (_, state) => GroupMessagesScreen(id: _idOf(state)),
      ),
      GoRoute(path: '/notifications/settings', builder: (_, _) => const NotificationSettingsScreen()),
      GoRoute(path: '/announcements', builder: (_, _) => const AnnouncementScreen()),
      GoRoute(path: '/announcements/:id',
          redirect: (_, state) => _idOf(state) > 0 ? null : '/announcements',
          builder: (_, state) => AnnouncementScreen(id: _idOf(state))),
      GoRoute(path: '/admin/announcements',
          redirect: (_, _) => NavigationPolicy(notifier.value).canManageBinaan ? null : '/',
          builder: (_, _) => const AnnouncementScreen(admin: true)),
      ..._siswaPresensiRoutes(),
      ..._profilServerRoutes(),
      ..._pembelajaranRoutes(),
      GoRoute(
        path: '/tugas/master',
        redirect: (_, _) => NavigationPolicy(notifier.value)
            .redirectAuthenticated('/tugas/master'),
        pageBuilder: (_, state) =>
            _slidePage(child: const MasterTugasScreen.admin(), state: state),
      ),
      GoRoute(
        path: NavigationPolicy.kelompokBinaanPath,
        pageBuilder: (_, state) =>
            _slidePage(child: const KelompokBinaanScreen(), state: state),
      ),
      GoRoute(
        path: NavigationPolicy.aturBinaanPath,
        pageBuilder: (_, state) =>
            _slidePage(child: const AturBinaanScreen(), state: state),
      ),
      _shellRoute(),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

Widget _focused(GoRouterState state, Widget child) {
  if (!state.uri.queryParameters.containsKey('focus')) return child;
  return Consumer(builder: (_, ref, _) => NotificationFocus.wrap(
    state.uri, ref.watch(authControllerProvider), child,
  ));
}

String _authLocation(String path, String? next) => next == null
    ? path
    : Uri(path: path, queryParameters: {'next': next}).toString();

String? _localDeepLink(String? value) {
  if (value == null || !value.startsWith('/') || value.startsWith('//') ||
      value.contains('\\')) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null || uri.hasScheme || uri.hasAuthority ||
      uri.path == '/login' || uri.path == '/splash') {
    return null;
  }
  return uri.toString();
}

int _idOf(GoRouterState state) =>
    int.tryParse(state.pathParameters['id'] ?? '') ?? 0;

/// Navigasi utama saja; fitur pendukung dibuka dari layar yang relevan.
class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.state, required this.child});

  final GoRouterState state;
  final Widget child;

  static String? fabActionPathForLocation(String location) => switch (location) {
    '/presensi' => '/scan-qr',
    '/siswa' => '/siswa/baru',
    _ => null,
  };

  /// Orang tua hanya dapat memantau progres Quran anaknya.
  static bool canScanQuranBarcode(AuthActor actor) => actor != AuthActor.ortu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final policy = NavigationPolicy(auth);
    final tabs = policy.destinations;
    // For a push within the same shell, the URI tracks the active leaf;
    // matchedLocation on ShellRouteMatch can still be the original tab.
    final location = state.uri.path;
    final primaryPath = policy.primaryPathFor(location);
    final index = tabs.indexWhere((tab) => tab.path == primaryPath);
    final hasNavigation = tabs.length > 1;
    final useRail = !policy.isParent && MediaQuery.sizeOf(context).width >= 800;
    final router = GoRouter.of(context);
    final hasBack = location != policy.home;

    void back() {
      if (router.canPop()) {
        router.pop();
      } else {
        router.go(
          primaryPath == null || primaryPath == location
              ? policy.home
              : primaryPath,
        );
      }
    }

    void goTab(int next) {
      if (location == tabs[next].path && state.uri.query.isEmpty) return;
      FocusManager.instance.primaryFocus?.unfocus();
      PkgMotion.haptic(context);
      router.go(tabs[next].path);
    }

    final body = GestureDetector(
      onHorizontalDragEnd: !policy.isParent && hasNavigation && location == primaryPath
          ? (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() < 220) return;
              final next = index + (velocity < 0 ? 1 : -1);
              if (next >= 0 && next < tabs.length) goTab(next);
            }
          : null,
      child: child,
    );

    final scaffold = Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: hasBack && location != primaryPath
            ? BackButton(onPressed: back)
            : null,
        titleSpacing: 16,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 22 ? 76 : 64,
        title: policy.isParent
            ? Text(_subtitle(location, tabs, index))
            : PkgWordmark(logoSize: 34, subtitle: _subtitle(location, tabs, index)),
        actions: [
          const NotificationBell(),
          if (!policy.isParent)
            IconButton(
              tooltip: 'Profil',
              icon: const Icon(Icons.account_circle_outlined),
              onPressed: () => context.push('/profil'),
            ),
        ],
      ),
      body: SafeArea(bottom: useRail || !hasNavigation, child: body),
      floatingActionButton: _fabFor(context, auth, location),
      bottomNavigationBar: useRail || !hasNavigation
          ? null
          : NavigationBar(
              animationDuration: PkgMotion.duration(context),
              indicatorColor: Theme.of(context).colorScheme.primaryContainer,
              selectedIndex: index < 0 ? 0 : index,
              labelBehavior: tabs.length >= 3 &&
                      MediaQuery.sizeOf(context).width / tabs.length <
                          MediaQuery.textScalerOf(context).scale(76)
                  ? NavigationDestinationLabelBehavior.onlyShowSelected
                  : NavigationDestinationLabelBehavior.alwaysShow,
              onDestinationSelected: goTab,
              destinations: [
                for (final tab in tabs)
                  NavigationDestination(
                    icon: Icon(tab.icon),
                    selectedIcon: Icon(_filled(tab), color: Theme.of(context).colorScheme.onPrimaryContainer),
                    label: tab.label,
                    tooltip: tab.label,
                  ),
              ],
            ),
    );

    return PopScope(
      canPop: !hasBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && hasBack) back();
      },
      child: useRail && hasNavigation
          ? Row(
              children: [
                NavigationRail(
                  scrollable: true,
                  selectedIndex: index < 0 ? null : index,
                  onDestinationSelected: goTab,
                  leading: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: PkgLogo(size: 36),
                  ),
                  labelType: NavigationRailLabelType.all,
                  destinations: [
                    for (final tab in tabs)
                      NavigationRailDestination(
                        icon: Icon(tab.icon),
                        selectedIcon: Icon(_filled(tab)),
                        label: Text(tab.label),
                      ),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: scaffold),
              ],
            )
          : scaffold,
    );
  }

  IconData _filled(PrimaryDestination tab) => switch (tab.path) {
    '/' => Icons.dashboard,
    '/presensi' => Icons.fact_check,
    '/tugas' => Icons.assignment_turned_in,
    '/kelas' || '/siswa' => Icons.groups,
    '/verifikasi' => Icons.verified,
    '/belajar' => Icons.auto_stories,
    '/quran' => Icons.menu_book,
    '/monitoring' => Icons.child_care,
    NavigationPolicy.parentProfilePath => Icons.account_circle,
    _ => tab.icon,
  };

  String _subtitle(String location, List<PrimaryDestination> tabs, int index) {
    if (index >= 0 && tabs[index].path == location) return tabs[index].label;
    return switch (location) {
      '/verifikasi' => 'Perlu Verifikasi',
      '/belajar' => 'Belajar',
      '/materi' => 'Materi',
      '/karakter' => 'Karakter',
      '/kalender' => 'Kalender',
      '/kelas' => 'Binaan & Kelas',
      '/chat' => 'Chat',
      '/tugas' => 'Tugas anak',
      '/quran' => 'Quran',
      _ => index >= 0 ? tabs[index].label : tabs.first.label,
    };
  }

  Widget? _fabFor(BuildContext context, AuthState auth, String location) {
    final action = fabActionPathForLocation(location);
    if (action == '/scan-qr') {
      return FloatingActionButton.extended(
        heroTag: 'fab-scan',
        onPressed: () => context.push('/scan-qr'),
        icon: const Icon(Icons.qr_code_scanner),
        label: const Text('Scan QR'),
      );
    }
    if (action == '/siswa/baru' && auth.can('manage_students')) {
      return FloatingActionButton.extended(
        heroTag: 'fab-siswa',
        onPressed: () => context.push('/siswa/baru'),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Siswa baru'),
      );
    }
    return null;
  }
}
