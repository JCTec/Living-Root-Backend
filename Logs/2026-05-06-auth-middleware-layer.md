# Auth Middleware Layer Notes

Date: 2026-05-06

## Reference Inspected

Reference middleware was inspected from a local Vapor reference project covering
middleware, models, services, migrations, and auth controller behavior.

The Living Root implementation adapts the behavior while avoiding reference
project product naming.

## Dependencies Added

- Principal model: `AppUser`
- Token model: `AppAuthToken`
- Role permission model: `RolePermission`
- DB session storage: Vapor `SessionRecord.migration`
- Domain types: `UserRole`, `PermissionKey`
- Services: `AuthSessionService`, `AuthTokenService`, `PermissionService`
- Request helpers: current user/auth token helpers
- Token utilities: SHA-256 hashing and base64-url random token generation

## Middleware Added

- `SessionAuthenticatorMiddleware`
- `AccessTokenAuthenticatorMiddleware`
- `RefreshTokenAuthenticatorMiddleware`
- `PrincipalGuardMiddleware`
- `RedirectIfAuthenticatedMiddleware`
- `RedirectIfUnauthenticatedMiddleware`
- `RequirePermissionMiddleware`
- `InsecureHeaderUserAuthenticatorMiddleware`
- `WebSocketAccessGate`
- `CSRFMiddleware`

## Route Wiring

Web admin routes use DB-backed sessions:

1. `SessionAuthenticatorMiddleware`
2. `RedirectIfUnauthenticatedMiddleware`
3. `PrincipalGuardMiddleware<AppUser>`
4. `RequirePermissionMiddleware(.adminConsoleAccess)`

Login page routes use:

1. `SessionAuthenticatorMiddleware`
2. `RedirectIfAuthenticatedMiddleware`

State-changing web form routes also use `CSRFMiddleware` with a server-session
backed hidden form token.

API auth routes use access/refresh token middleware and return status codes, never
redirects.

## Production Safety

The local admin user and permissions are created by `seed:dev`, not by production
migrations. Production must configure real operators intentionally.

The development header authenticator is disabled by default outside tests unless
`ALLOW_INSECURE_HEADER_AUTH=true` is explicitly set.

## Verification

Automated verification:

- `swift build`
- `swift test`
- outside-in `curl` smoke tests against `http://127.0.0.1:8080`

The final test run passed 14 tests covering:

- protected admin redirect
- login/logout
- CSRF rejection for web form POST without a valid session token
- login page redirect for authenticated users
- role/permission denial
- API login
- access token guard
- refresh token rotation
- refresh replay rejection
- logout token revocation
- development header auth
- IoT telemetry push
- mobile telemetry pull

Curl verification covered:

- unauthenticated admin redirect to login
- failed and successful admin login
- authenticated dashboard and telemetry pages
- admin logout and post-logout redirect
- API auth missing-token `401`
- API login, me, refresh, refresh replay failure, logout, and post-logout `401`
- IoT telemetry push with seeded device credential
- mobile latest telemetry pull with seeded mobile token

## PostgreSQL Verification

After the initial SQLite debug verification, the same runtime flow was verified
against local PostgreSQL 18.

Steps completed:

- Started local PostgreSQL service.
- Created/confirmed `vapor_username` and `vapor_database`.
- Ran `swift run LivingRootAPI migrate --yes`.
- Ran `swift run LivingRootAPI seed:dev --reset`.
- Started `swift run LivingRootAPI serve --hostname 127.0.0.1 --port 8080` without
  `DATABASE_DRIVER=sqlite`, so the app used PostgreSQL.

PostgreSQL curl checks passed:

- unauthenticated admin redirect to login
- login page renders CSRF token
- login without CSRF returns `403`
- authenticated dashboard renders
- device POST without CSRF returns `403`
- admin logout works with CSRF token
- API missing-token `401`
- API login returns access and refresh tokens
- old access token fails after refresh
- refresh replay fails
- API logout revokes active token
- IoT telemetry push returns `200`
- mobile latest telemetry pull returns `200`

## 2026-05-06 Mobile JSON Contract Correction

The mobile/API JSON contract was realigned with the authentication policy:

- Login and refresh responses now return `accessToken` and `refreshToken`.
- Legacy short response fields `token` and `refresh` were removed from the JSON
  contract.
- Refresh and logout now authenticate using the `refreshToken` request body only.
- Session listing and explicit session revocation remain access-token protected.
- Mobile telemetry range validation is strict; unsupported values now return
  `400` instead of falling back to `24h`.

Verification completed:

- `swift test` passed 14 tests.
- Outside-in curl confirmed missing mobile token returns `401`.
- Outside-in curl confirmed invalid mobile telemetry range returns `400`.
- Outside-in curl confirmed `24h`, `7d`, and `30d` mobile pulls return JSON
  readings.
- Outside-in curl confirmed IoT push stores readings and mobile latest returns
  the new values immediately.
- Outside-in curl confirmed login returns `accessToken` and `refreshToken` only.
- Outside-in curl confirmed refresh works without an access-token header.
- Outside-in curl confirmed old access tokens and old refresh tokens fail after
  rotation.
- Outside-in curl confirmed logout with refresh token revokes the active access
  token.

## 2026-05-06 Unified Device Access Token Correction

Device and mobile access were aligned around the same default token shape:

- IoT device credentials are no longer accepted directly by telemetry ingestion.
- IoT devices exchange their installed credential at `/api/iot/auth/token` for
  `accessToken` and `refreshToken`.
- IoT telemetry ingestion requires `Authorization: Bearer <device-access-token>`.
- IoT refresh and logout use the device `refreshToken` request body.
- Mobile telemetry no longer accepts `X-Mobile-Token`.
- Mobile telemetry requires a user `accessToken` and `telemetry.read` permission.
- Added `device_auth_tokens` with hashed access and refresh token persistence,
  rotation flags, expiry timestamps, device session key, and revocation metadata.

Verification completed:

- `swift build` passed.
- `swift test` passed 14 tests.
- Tests cover IoT token issuance, telemetry with device access token, device
  refresh rotation, old device access rejection, device logout revocation, invalid
  device credential rejection, mobile access-token protection, and invalid range
  rejection.
