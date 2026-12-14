# Mobile timing cards and UX integration

See notification-navigation.md for route and inbox ownership. The existing router resolves a notification, not a URL supplied in a push. The focus hint is never an authorization decision.

## Optional authenticated detail

`GET /api/v1/notifications/context/{type}/{id}` with the existing Sanctum token. Accepts canonical positive IDs only. On success: `{"data":{"type":"attendance_schedule","id":17,"detail":"..."}}`. The detail is Indonesian display text using server schedule dates and times, not an action, link or machine-parsed instant. Do not convert these wall-clock strings to device-local timestamps. No marked-read update, event publication, attendance submission, assignment change or access to files from this endpoint.

An active mobile account needs a non-deleted matching inbox event. MobileDomainEvents checks current audience, category, revision and expiry. The lookup is by target, not notice ID; another eligible notice for the same target also qualifies. Unavailable targets return 404. The client verifies the exact returned type and integer ID, refreshes on resume and fails closed on transport/session errors. If the new endpoint is absent or the data is stale, the normal authorized page remains usable; retry or return to notifications. Never substitute the first list result.

- `attendance_record`: parent's own same-day present/late record selected by the domain event, even outside the monitoring preview.
- `attendance_schedule`: recurring schedule, not an occurrence, QR code, calendar event or authority to check in. Displays days and time window. Normal enrollment/scan/manager actions still require explicit interaction.
- `teaching_period`: first eligible session by date/time from today in the actual published period with the current teacher's pending/confirmed main/backup assignment. No roster, private notes, confirmation tokens or automatic calendar selection.
- `rpp`: material ID, not a journal ID. Shows first active assigned reminder from today; material fetch remains separately authorized. PDF and embedded video require explicit taps.

## Limits and final QA (not executed)

- Timing is a snapshot, not a live subscription. A session earlier today may be displayed. No automatic opening of a matching date; periods and RPP do not uniquely identify an occurrence. Test deleted, expired, declined, unpublished, wrong-role, switched-session, malformed body and offline cases; verify timing disappears and other authorized data remains accessible.
- Direct messages use existing 200-message window and explicit refresh; no presence or recipient receipt data invented. Verify active thread A → B, draft retention on send error, keyboard and back behavior. Check newest at bottom and earlier group pages, attachment masking and membership loss.
- Check narrow landscape, largest text, dark theme, scrolling and bottom insets, active filters and load-more failures. Review announcement draft/preview/confirmation, user read status, attachment viewing and admin operations on authorized test fixtures. External PDF sharing falls back to a link rather than sending app credentials off-origin.
- At final integration only: analyze Flutter, run schedule_focus_test, notification_center_test, notification_navigation_test, notification_group_test, fcm_push_service_test, local_notifications_test and full suite. Separately review PHP syntax and run MobileScheduleContextTest and MobileDomainEventsTest only in approved isolated test infrastructure. Teaching/RPP endpoint coverage and full signed-in device QA still needed. No database, deployment or build required to review the patch.
