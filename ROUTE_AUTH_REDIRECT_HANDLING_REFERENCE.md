# Route Auth and Redirect Handling Reference (Framework- and App-Agnostic)

## Purpose

Define a portable model for:

- assigning auth middleware to every route class
- handling unauthenticated requests consistently
- separating API auth failures from web-login redirects

This document is intentionally product-agnostic and can be used to implement the same behavior in any backend stack.

---

## 1. Security Actors

Use generic principal types:

- `Anonymous`: no authenticated identity
- `User`: standard authenticated principal
- `PrivilegedUser`: elevated principal (role/claim/policy based)
- `ConsoleOperator`: session-authenticated web console principal

You may implement `PrivilegedUser` as:

- a role on `User`, or
- a separate profile mapped to `User`.

---

## 2. Middleware Primitives

Define these middleware units (names can vary by framework):

1. `AccessTokenAuthenticator`
   - validates bearer access token
   - resolves principal

2. `RefreshTokenAuthenticator`
   - validates bearer token for refresh/logout lifecycle operations

3. `PrincipalGuard<T>`
   - enforces the expected principal type exists in request context

4. `PermissionGate`
   - enforces role/permission/scope beyond identity

5. `SessionAuthenticator`
   - restores principal from server-side session

6. `RedirectIfUnauthenticated`
   - for browser routes only
   - redirects to login and stores intended destination

7. `RedirectIfAuthenticated`
   - for login page only
   - redirects already-authenticated users to post-login home

8. `WebSocketAccessGate`
   - enforces auth at WS handshake

---

## 3. Route Classes and Required Chains

Every route must belong to exactly one route class.

## Class A: Public Routes

Examples:

- health checks
- landing pages
- registration
- login start points

Middleware chain:

- none (or only non-auth concerns)

Anonymous behavior:

- route executes normally

## Class B: User Protected API Routes

Examples:

- profile
- account data
- user-owned resources

Middleware chain:

1. `AccessTokenAuthenticator`
2. `PrincipalGuard<User>`

Anonymous behavior:

- return auth error (401), no redirect

## Class C: Privileged API Routes

Examples:

- moderation/admin business operations
- elevated resource controls

Middleware chain:

1. `AccessTokenAuthenticator`
2. `PrincipalGuard<User>` (or privileged principal type)
3. `PermissionGate`

Anonymous behavior:

- return auth error (401), no redirect

Insufficient permission behavior:

- return authorization error (403), no redirect

## Class D: Token Lifecycle Routes

Examples:

- refresh
- logout
- revoke current session

Middleware chain:

1. `RefreshTokenAuthenticator`
2. `PrincipalGuard<User or Admin principal>`

Anonymous behavior:

- return auth error (401), no redirect

## Class E: Web Console Protected Routes

Examples:

- server-rendered operator/admin pages

Middleware chain:

1. `SessionAuthenticator`
2. `RedirectIfUnauthenticated`
3. `PrincipalGuard<ConsoleOperator>`

Anonymous behavior:

- redirect to login page
- persist intended destination

## Class F: Login Page Routes (Web)

Examples:

- GET login page

Middleware chain:

1. `SessionAuthenticator`
2. `RedirectIfAuthenticated`

Authenticated behavior:

- redirect to console home

## Class G: WebSocket Protected Routes

Examples:

- user realtime channels

Middleware chain:

1. `WebSocketAccessGate` (token-based)
2. optional domain gate (membership/ownership)

Anonymous behavior:

- reject handshake or close socket (no redirect)

---

## 4. Non-Authenticated Handling Policy

Use this invariant:

- API + WebSocket routes: never redirect for auth failure
- Browser console routes: redirect for auth failure

Reason:

- API clients expect status codes, not HTML redirects
- Browser users expect login redirect UX

---

## 5. Redirect Contract (Web Console)

For protected browser routes:

1. If session resolves principal, continue.
2. If no principal:
   - save intended route in session
   - redirect to login route

After successful login:

1. Persist principal to session.
2. Redirect to intended route if present and safe.
3. Fallback to console home.

Logout:

1. remove session-auth principal
2. destroy session
3. redirect to login

Safety rule:

- Only redirect to internal allowlisted routes.

---

## 6. Registration Rules (No Route Left Unclassified)

Enforce these rules in any implementation:

1. Every route is declared under a route class group.
2. No protected handler is mounted outside a protected group.
3. All privileged routes must include permission gate.
4. No API route uses redirect middleware.
5. No console-protected route omits redirect middleware.

---

## 7. Route Coverage Matrix Template

Use this table in any project to guarantee full coverage:

| Route | Method | Class | Middleware Chain | Anonymous Behavior | Notes |
|---|---|---|---|---|---|
| `/...` | `GET/POST/...` | `A-G` | `...` | `401/403/redirect/allow` | `...` |

Quality gate:

- build fails or review fails if any route is missing from matrix.

---

## 8. Minimal Pseudocode Blueprint

```swift
let publicRoutes = router.grouped(...)

let userApi = router
  .grouped(accessTokenAuth)
  .grouped(principalGuardUser)

let privilegedApi = router
  .grouped(accessTokenAuth)
  .grouped(principalGuardUser)
  .grouped(permissionGate)

let lifecycleApi = router
  .grouped(refreshTokenAuth)
  .grouped(principalGuardUser)

let consoleProtected = router
  .grouped(sessionAuth)
  .grouped(redirectIfUnauthenticated(to: "/login"))
  .grouped(principalGuardConsole)

let loginPage = router
  .grouped(sessionAuth)
  .grouped(redirectIfAuthenticated(to: "/console"))

let wsProtected = router
  .grouped(webSocketAccessGate)
```

---

## 9. Common Failure Modes to Avoid

1. Using redirect middleware on API routes.
2. Missing `PrincipalGuard` after token/session auth.
3. Checking revocation but not expiration (or vice versa).
4. Having privileged routes with only authentication, no authorization.
5. Mutating session/token endpoints exposed as `GET`.
6. Inconsistent middleware between similar route groups.

---

## 10. Portable Implementation Checklist

1. Define route classes A-G.
2. Implement middleware primitives.
3. Mount route groups by class, not ad hoc per route.
4. Adopt API-vs-browser unauthenticated behavior split.
5. Add full route coverage matrix.
6. Add tests for:
   - anonymous API request => 401
   - anonymous console request => redirect
   - authenticated login-page request => redirect home
   - insufficient permission => 403
   - ws anonymous handshake => reject/close

This yields a reusable and consistent auth/redirect architecture independent of any specific product domain.

