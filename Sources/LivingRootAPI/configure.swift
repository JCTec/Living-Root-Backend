import NIOSSL
import Fluent
import FluentPostgresDriver
import FluentSQLiteDriver
import Leaf
import Vapor

// configures your application
public func configure(_ app: Application) async throws {
    app.sessions.use(.fluent)
    app.sessions.configuration.cookieName = "living_root_session"
    app.sessions.configuration.cookieFactory = { sessionID in
        .init(
            string: sessionID.string,
            isSecure: Environment.get("SESSION_COOKIE_SECURE")?.lowercased() == "true",
            isHTTPOnly: true,
            sameSite: .lax
        )
    }
    app.middleware.use(app.sessions.middleware)
    app.middleware.use(FileMiddleware(publicDirectory: app.directory.publicDirectory))

    if app.environment == .testing {
        app.databases.use(.sqlite(.memory), as: .sqlite)
    } else if Environment.get("DATABASE_DRIVER") == "sqlite" {
        app.databases.use(.sqlite(.file("living-root-dev.sqlite")), as: .sqlite)
    } else {
        app.databases.use(DatabaseConfigurationFactory.postgres(configuration: .init(
            hostname: Environment.get("DATABASE_HOST") ?? "localhost",
            port: Environment.get("DATABASE_PORT").flatMap(Int.init(_:)) ?? SQLPostgresConfiguration.ianaPortNumber,
            username: Environment.get("DATABASE_USERNAME") ?? "vapor_username",
            password: Environment.get("DATABASE_PASSWORD") ?? "vapor_password",
            database: Environment.get("DATABASE_NAME") ?? "vapor_database",
            tls: .prefer(try .init(configuration: .clientDefault)))
        ), as: .psql)
    }

    app.migrations.add(SessionRecord.migration)
    app.migrations.add(CreateAppUser())
    app.migrations.add(CreateRolePermission())
    app.migrations.add(CreateAppAuthToken())
    app.migrations.add(CreateIoTDevice())
    app.migrations.add(CreateDeviceAuthToken())
    app.migrations.add(CreateTelemetryReading())
    app.migrations.add(AddUniqueHardwareIdentifierToIoTDevice())

    app.asyncCommands.use(SeedDevelopmentDataCommand(), as: "seed:dev")

    app.views.use(.leaf)
    app.leaf.tags["adminNavigation"] = AdminNavigationTag()

    // register routes
    try routes(app)
}
