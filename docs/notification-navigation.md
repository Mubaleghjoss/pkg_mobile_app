# Notification navigation handoff

Source of truth: sibling `pkgenerus/docs/NOTIFICATION_TARGETS.md`, `routes/api.php`, `MobileNotificationController`, `MobileDomainTiming`, `MobileChatController`. All HTTP paths below are relative to `/api/v1`.

## Entry points (wired)

- FCM opened/initial and foreground-local tap callbacks must emit **only** `/notifications/<positive decimal notification_id>` or `/notifications` without a usable key. `main.dart` holds a startup key while login resolves, drops it on logout/session change and opens after the router frame. `allowForeground` checks a detail without reading it; the actual tap must fetch again. Never emit an arbitrary data route, object ID, URL, action or thread.
- Inbox row callback (including already-read): `onTap: () => openNotification(ref, GoRouter.of(context), row.id)` from `lib/app/navigation/notification_navigation.dart`. Already wired in `lib/features/notifications/inbox.dart`; preserve this when redesigning. No `mutate` before opening. Keep explicit menu read/delete/read-all separate. `Notice.thread` is only a validated mute preference key. `openNotificationTarget` is a low-level helper for trusted local paths (e.g. bell), **not** for row or FCM data.
- `NotificationCenter.open` asks `GET /notifications/{id}` for exactly that ID under a pinned session snapshot, never a first-page search. Only an unread matching row gets a separate `POST /notifications/{id}/read` then badge refresh, even if the target is null. A changed session or superseded tap drops navigation. Missing detail endpoint on old servers, unavailable, denied, unknown, malformed, unsupported or explicitly null targets fall back to inbox and a generic message; do not recover from list/route/legacy fields (404 is also revocation). No domain write as part of resolving an ID. Existing detail screens own their own normal read receipts.
- Shell pages use `go` to prevent duplicate keyed shells; standalone pages use `push` (replace on repeated same detail). Keep the existing shell. The router invalidates destination data providers on tap. Refresh/revalidate in destination code too; a query parameter is **not authorization**.

## Domain agent contract / remaining work

Import `package:pkgenerus_app/app/navigation/notification_focus.dart`. In `build` or `didChangeDependencies` read `final focus = NotificationFocus.maybeOf(context);` (nullable `({String type, int id})`). This inherited widget is scoped to the routed page; no constructor changes, global events or additional router edits needed. It validates `?focus=<type>&focusId=<positive decimal>` against role and path. Normal entry returns null. Check type before using ID. Pass the record down explicitly to dialogs/new routes as needed. Do not read dependencies in initState. After fresh authorized fetch, select/highlight/scroll or open detail once per hint; never auto-submit, confirm, verify, scan, comment, or launch a URL. Keep normal UI when no hint. Guard async results by mounted, current session and current hint. For denied/missing/expired results show friendly Indonesian text with a return-to-notifications action; never substitute the first item. Follow real pagination to last page (stop on error/no progress) rather than assuming first-page membership.

| Actor / type | Page (query added unless explicitly noted) | Domain next step |
|---|---|---|
| family `task` | `/tugas` TugasScreen | Find `GET /tugas-pkg` item.id (Karakter), not checklist. Date provider reset to today. |
| staff `task` | `/kalender` CalendarScreen | Task overview only via `/calendar/events`; no edit permission or fabricated endpoint. |
| staff `submission` | `/verifikasi` VerifikasiScreen | Match `/pamong/verifikasi` pending checklist row.id, **not** karakter_id. |
| parent `submission`, family `verification` | `/tugas/riwayat` TugasRiwayatScreen | Locate `/tugas-pkg/history` checklist row.id, show current verified/undone/pending status. |
| parent `attendance_record` | `/monitoring` OrtuMonitoringScreen | Select Presensi, locate `/ortu/presensi` row.id, same-day only. |
| `attendance_schedule` | parent `/monitoring`, student `/presensi-wajah`, permitted staff `/presensi`, otherwise staff `/kalender` | Attendance overview, parent select Presensi. Recurring schedule ID is not a record, date or QR. No automatic camera. |
| staff `teaching_period` | `/kalender` | Calendar overview + portal guidance already wired. No mobile teaching-period/session detail endpoint or supported teaching bridge in API v1. Never interpret ID as ScheduleReminder/assignment or claim calendar contains actual assignments. |
| all `material`, staff `rpp` | `/materi/{id}` MateriDetailScreen | Already takes id for `/materi/{id}`. RPP ID is Materi, not journal; show current RPP context when available. |
| family `achievement` | `/pencapaian/pkg` PencapaianPkgScreen | Match `/pencapaian-pkg` data.karakter_luhur.items[].id, not nomor. |
| student `streak` | `/poin` PoinScreen | Gamification summary `/gamifikasi/ringkasan` only. |
| all `announcement` | `/announcements/{id}` (no query) | Existing AnnouncementScreen(id) fetches detail. |
| student `chat_pamong`, staff `chat_siswa` | `/chat?thread=pamong%3A{id}` or `siswa%3A{id}` (no focus) | Existing ChatScreen(thread) via refreshed contacts then `/mobile/chat/messages?type=...&target_id=...`. Missing contacts get fallback; chat agent should surface any subsequent message-load failures. |
| student/staff `chat_group` | `/chat/group/{id}` (no query) | Implemented read-only paged `/mobile/chat/groups/{id}/messages`, newest first. No receipts, attachment paths or writes. |

## Final integration only

Run Flutter analysis, `flutter test test/notification_center_test.dart test/notification_navigation_test.dart test/notification_group_test.dart test/fcm_push_service_test.dart test/local_notifications_test.dart` and full suite after parallel work. Exercise foreground local, background and killed-app FCM launch, login restore, inbox unread/read beyond 100, logout/account switch mid-request, offline/404/403, deleted/expired or null target, group membership loss and Back from standalone vs shell. Use isolated QA data only.
