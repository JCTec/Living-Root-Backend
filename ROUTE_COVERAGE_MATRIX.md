# Living Root Route Coverage Matrix

Every route must belong to one explicit route class. This matrix tracks the current
runtime surface and must be updated whenever routes are added, removed, or reclassed.

| Route | Method | Class | Middleware Chain | Anonymous Behavior | Notes |
|---|---|---|---|---|---|
| `/` | `GET` | A: Public Route | none | redirect to `/admin/dashboard` | Development landing redirect only. |
| `/admin` | `GET` | F/E: Session-aware Web Redirect | `SessionAuthenticator` | redirect to `/admin/login` or `/admin/dashboard` | Production still requires explicit admin-console enablement. |
| `/admin/login` | `GET` | F: Login Page Route | `SessionAuthenticator`, `RedirectIfAuthenticated` | render login page | Authenticated users redirect to `/admin/dashboard`. |
| `/admin/login` | `POST` | A: Public Login Submission | `CSRFMiddleware`, environment gate, credential validation | `403` for missing/invalid CSRF; redirect to `/admin/login` on credential failure | Creates DB-backed server session on success. |
| `/admin/logout` | `POST` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)`, `CSRFMiddleware` | redirect to `/admin/login?next=/admin/logout` or `403` for invalid CSRF | Clears DB-backed session data. |
| `/admin/dashboard` | `GET` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)` | redirect to `/admin/login?next=/admin/dashboard` | Main web admin monitoring view. |
| `/admin/devices` | `GET` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)` | redirect to `/admin/login?next=/admin/devices` | Lists configured devices and recent telemetry for device setup. |
| `/admin/devices` | `POST` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)`, `CSRFMiddleware` | redirect to `/admin/login?next=/admin/devices` or `403` for invalid CSRF | Generates IoT device credentials and stores only hashed credential data. |
| `/admin/telemetry` | `GET` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)` | redirect to `/admin/login?next=/admin/telemetry` | Server-rendered telemetry table. |
| `/admin/alerts` | `GET` | E: Web Console Protected Route | `SessionAuthenticator`, `RedirectIfUnauthenticated`, `PrincipalGuard<AppUser>`, `RequirePermission(.adminConsoleAccess)` | redirect to `/admin/login?next=/admin/alerts` | Server-rendered alert summary. |
| `/api/auth/login` | `POST` | A: Public API Route | credential validation | `401` for invalid credentials | Issues DB-backed access and refresh token pair. |
| `/api/auth/me` | `GET` | B: User Protected API Route | `AccessTokenAuthenticator`, `InsecureHeaderUserAuthenticator` when explicitly enabled, `PrincipalGuard<AppUser>` | `401` | Returns current principal context. |
| `/api/auth/refresh` | `POST` | D: Token Lifecycle Route | `RefreshTokenAuthenticator`, `PrincipalGuard<AppUser>` | `401` | Rotates refresh token and revokes/refreshed old row. |
| `/api/auth/logout` | `POST` | D: Token Lifecycle Route | `RefreshTokenAuthenticator`, `PrincipalGuard<AppUser>` | `401` | Revokes current token/device session tokens. |
| `/api/auth/sessions` | `GET` | D: Token Lifecycle Route | `AccessTokenAuthenticator`, `PrincipalGuard<AppUser>` | `401` | Lists session token metadata only. |
| `/api/auth/sessions/:tokenID/revoke` | `POST` | D: Token Lifecycle Route | `AccessTokenAuthenticator`, `PrincipalGuard<AppUser>` | `401` | Revokes a token owned by the current principal. |
| `/api/iot/auth/token` | `POST` | Device Credential Exchange Route | stored hashed device credential validation | `401` | Issues DB-backed device access and refresh token pair. |
| `/api/iot/auth/refresh` | `POST` | Device Token Lifecycle Route | `DeviceRefreshTokenAuthenticator` | `401` | Rotates device refresh token and revokes/refreshed old row. |
| `/api/iot/auth/logout` | `POST` | Device Token Lifecycle Route | `DeviceRefreshTokenAuthenticator` | `401` | Revokes current device token/session tokens. |
| `/api/iot/telemetry` | `POST` | Device Protected API Route | `DeviceAccessTokenAuthenticator` | `401` | Device telemetry requires a short-lived access token. |
| `/api/mobile/telemetry/latest` | `GET` | Mobile Protected API Route | `AccessTokenAuthenticator`, `PrincipalGuard<AppUser>`, `RequirePermission(.telemetryRead)` | `401/403` | Mobile pull requires a user access token. |
| `/api/mobile/telemetry` | `GET` | Mobile Protected API Route | `AccessTokenAuthenticator`, `PrincipalGuard<AppUser>`, `RequirePermission(.telemetryRead)` | `401/403` | Mobile ranged pull requires a user access token. |

## Required Follow-Up

API routes must remain status-code based and must not use web redirect middleware.
Before production launch, replace seeded development credentials with intentionally
configured production operators and device credentials.
