import Fluent
import Vapor

func routes(_ app: Application) throws {
    app.get { req async throws in
        req.redirect(to: "/admin/dashboard")
    }

    app.get("favicon.ico") { _ in
        Response(status: .noContent)
    }

    try app.register(collection: AdminConsoleController())
    try app.register(collection: AuthController())
    try app.register(collection: TelemetryAPIController())
}
