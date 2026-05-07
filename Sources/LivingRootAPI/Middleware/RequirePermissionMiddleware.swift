import Vapor

struct RequirePermissionMiddleware: AsyncMiddleware {
    let permission: PermissionKey

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let user = try req.requireCurrentUser()
        let hasPermission = try await PermissionService.hasPermission(user: user, permission: permission, on: req.db)

        guard hasPermission else {
            throw Abort(.forbidden, reason: "Permission '\(permission.rawValue)' is required for this action.")
        }

        return try await next.respond(to: req)
    }
}
