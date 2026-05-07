import Foundation
import Vapor

struct SessionAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(AppUser.self) == nil else {
            return try await next.respond(to: req)
        }

        guard let userID = AuthSessionService.currentUserID(from: req) else {
            return try await next.respond(to: req)
        }

        guard let user = try await AppUser.query(on: req.db)
            .filter(\.$id, .equal, userID)
            .filter(\.$isActive, .equal, true)
            .first()
        else {
            AuthSessionService.clearAuthenticatedSession(req: req)
            return try await next.respond(to: req)
        }

        req.auth.login(user)
        return try await next.respond(to: req)
    }
}
