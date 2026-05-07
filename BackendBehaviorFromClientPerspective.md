# Backend Behavior From Client Perspective

## Goal

From the mobile client perspective, the backend should provide a reliable, low-friction data contract that keeps the UI fast, stable, and easy to interpret under both good and degraded network conditions.

## Contract Shape the Client Expects

The client is built around one coherent snapshot model. The backend should support this as a first-class payload.

Preferred primary response shape:

- `generatedAt`
- `systemState` (`stable`, `warning`, `critical`)
- `metrics` (pH, EC, water temperature, water level)
- `insights`
- `alerts`

For each metric:

- Include current `value`.
- Include historical points grouped by range:
  - `day24`
  - `day7`
  - `day30`

## Mobile-First Response Requirements

- Keep payload small enough for frequent refresh on mobile networks.
- Return data already ordered for direct rendering when possible.
- Use stable identifiers for alerts/insights to support UI state transitions.
- Keep timestamp formats consistent and parseable.
- Avoid requiring heavy client-side joins across endpoints for core screen rendering.

## Freshness and Refresh Behavior

Client behavior today:

- Load on app start.
- Manual pull-to-refresh.

Backend expectations:

- Fast snapshot retrieval for interactive refresh.
- Predictable response times for "tap to refresh" UX.
- `generatedAt` must represent backend generation time, not client receive time.

## State Semantics

System health state is user-facing and must remain explicit:

- `stable`
- `warning`
- `critical`

Do not rename these values without versioning, because UI logic and badges depend on them.

## Alerts and Unread Behavior

Client currently manages unread transitions locally (`mark read`, `mark all read`).

Backend options:

- Short term: backend sends `isUnread` in snapshot and client manages updates locally.
- Long term: add explicit read-sync endpoints if cross-device consistency is required.

If read-sync is added, it should be idempotent and safe to retry.

## Failure and Offline Expectations

Client fallback behavior:

- On remote failure, it attempts local cached snapshot.
- If cache exists, UI stays usable with stale-data messaging.

Backend should:

- Return clear error categories (network/auth/server/validation) with actionable messages.
- Avoid ambiguous "200 with partial unknown state" responses.
- Provide deterministic error bodies for client mapping.

## Unit and Formatting Notes

Unit preference is currently client-side:

- Temperature: Celsius/Fahrenheit conversion in app.
- Conductivity: mS/cm vs uS/cm conversion in app.

Backend should provide canonical raw values and avoid mixing unit systems inside one response.

## Debug and Demo Notes

- Demo mode is debug-only on client and currently uses mock/randomized behavior.
- Production backend should not depend on demo flags for normal operation.
- If needed, expose separate non-production fixtures behind explicit environment controls.

## Versioning and Compatibility

- Version APIs (`/v1/...`) before introducing breaking schema changes.
- Additive changes are preferred over renaming/removing existing fields.
- Keep deprecated fields during migration windows to avoid client regressions.

## Recommended Initial Vapor API Surface

1. `GET /v1/monitoring/snapshot`
2. Optional future:
   - `POST /v1/alerts/{id}/read`
   - `POST /v1/alerts/read-all`

This keeps the first backend milestone aligned with the current app architecture and enables iterative expansion without blocking mobile delivery.
