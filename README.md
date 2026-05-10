# LivingRootAPI

Living Root backend built with Vapor, Fluent, PostgreSQL, and Leaf.

The first milestone includes a local Bootstrap-backed admin console with a
Living Root monitoring dashboard, IoT device configuration, and basic telemetry
display.

## Getting Started

To build the project using the Swift Package Manager, run the following command in the terminal from the root of the project:
```bash
swift build
```

To run the project and start the server, use the following command:
```bash
swift run
```

To execute tests, use the following command:
```bash
swift test
```

Tests use an isolated in-memory SQLite database. They should not prepare,
revert, or mutate the local PostgreSQL development database.

## Admin Console

The admin console is available at:

```text
http://127.0.0.1:8080/admin/dashboard
```

Device configuration remains available at:

```text
http://127.0.0.1:8080/admin/devices
```

Telemetry and alerts are available at:

```text
http://127.0.0.1:8080/admin/telemetry
http://127.0.0.1:8080/admin/alerts
```

In the current milestone, the console is intended for development or explicitly
enabled environments only. In production, set `ADMIN_CONSOLE_ENABLED=true` only
after operator access has been intentionally configured.

Admin web routes are protected by DB-backed server sessions and middleware:

- unauthenticated browser requests redirect to `/admin/login`
- already-authenticated users are redirected away from `/admin/login`
- role/permission checks protect the admin console
- state-changing web forms require session-backed CSRF tokens
- logout is handled with `POST /admin/logout`

Local development seed data creates an admin user:

```text
username: admin
password: living-root-admin
```

These credentials are created by the debug seed command only and must not be
treated as production credentials.

Bootstrap 5.2.3 is served locally from:

```text
Public/bootstrap-5.2.3-dist/
```

Current admin routes are tracked in:

```text
ROUTE_COVERAGE_MATRIX.md
```

Admin UI/UX guidance lives in the backend sub-agent policy bundle outside this
repository.

## Database

Persistent models must have matching migrations before runtime use. Current
domain migrations:

- `CreateIoTDevice`
- `CreateTelemetryReading`
- `AddUniqueHardwareIdentifierToIoTDevice`
- `SessionRecord.migration`
- `CreateAppUser`
- `CreateRolePermission`
- `CreateAppAuthToken`

Auth uses DB-backed web sessions plus DB-backed API access/refresh tokens. Raw
tokens are returned only at issue/refresh time; stored token values are hashed.

## Development Seed Data

PostgreSQL remains the default runtime database. For local debug without Docker
or PostgreSQL, use SQLite explicitly:

```bash
DATABASE_DRIVER=sqlite swift run LivingRootAPI migrate --yes
DATABASE_DRIVER=sqlite swift run LivingRootAPI seed:dev --reset
DATABASE_DRIVER=sqlite swift run LivingRootAPI serve --hostname 127.0.0.1 --port 8080
```

After PostgreSQL is running, seed deterministic local data with:

```bash
swift run LivingRootAPI seed:dev --reset
```

This command creates or updates a local development IoT device, stores a hashed
development credential, creates or updates a local admin user and role
permissions, and inserts sample telemetry readings across 24h, 7d, and 30d
ranges for admin-console debugging.

The printed credential is local-development only and must not be used for
production devices.

## Auth API

API auth is token based and never redirects.

```bash
curl -X POST http://127.0.0.1:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"living-root-admin"}'

curl http://127.0.0.1:8080/api/auth/me \
  -H 'Authorization: Bearer <access-token>'

curl -X POST http://127.0.0.1:8080/api/auth/refresh \
  -H 'Content-Type: application/json' \
  -d '{"refreshToken":"<refresh-token>"}'

curl -X POST http://127.0.0.1:8080/api/auth/logout \
  -H 'Content-Type: application/json' \
  -d '{"refreshToken":"<refresh-token>"}'
```

## Telemetry API

Fake an IoT device push with curl:

```bash
curl -X POST http://127.0.0.1:8080/api/iot/auth/token \
  -H 'Content-Type: application/json' \
  -d '{"hardwareIdentifier":"living-root-dev-001","credential":"lrdev_seed_reservoir_local"}'

curl -X POST http://127.0.0.1:8080/api/iot/telemetry \
  -H 'Authorization: Bearer <device-access-token>' \
  -H 'Content-Type: application/json' \
  -d '{"hardwareIdentifier":"living-root-dev-001","ph":6.47,"ec":1.73,"waterTemperature":22.6,"waterLevel":80.5}'

curl -X POST http://127.0.0.1:8080/api/iot/auth/refresh \
  -H 'Content-Type: application/json' \
  -d '{"refreshToken":"<device-refresh-token>"}'
```

Fake mobile pull requests with curl:

```bash
curl -X POST http://127.0.0.1:8080/api/auth/login \
  -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"living-root-admin"}'

curl http://127.0.0.1:8080/api/mobile/telemetry/latest \
  -H 'Authorization: Bearer <user-access-token>'

curl 'http://127.0.0.1:8080/api/mobile/telemetry?range=30d&hardwareIdentifier=living-root-dev-001' \
  -H 'Authorization: Bearer <user-access-token>'
```

### See more

- [Vapor Website](https://vapor.codes)
- [Vapor Documentation](https://docs.vapor.codes)
- [Vapor GitHub](https://github.com/vapor)
- [Vapor Community](https://github.com/vapor-community)
