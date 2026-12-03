import '../../../core/storage/session_store.dart';
import '../../auth/application/auth_controller.dart';

/// Server-computed capabilities carried by the existing staff `permissions`
/// array. They are not implied by legacy grants, including `*`.
const manualAttendanceBinaan = 'mobile:manual_attendance:create:binaan';
const manualAttendanceAllStudents =
    'mobile:manual_attendance:create:all_students';

extension PresensiAccess on AuthState {
  bool get isPresensiStaff =>
      isAuthenticated && session?.actor == AuthActor.staff;

  bool get canCreateManualAttendance =>
      isPresensiStaff &&
      (can(manualAttendanceBinaan) || can(manualAttendanceAllStudents));

  bool get canEditAttendance =>
      isPresensiStaff && (can('manage_attendance') || can('*'));

  bool get canReadAttendance =>
      isPresensiStaff && (can('view_attendance') || canEditAttendance);
}
