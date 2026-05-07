import Foundation
import Vapor

struct AccessTokenAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(AppUser.self) == nil else {
            return try await next.respond(to: req)
        }

        guard let accessToken = req.headers.bearerAuthorization?.token else {
            return try await next.respond(to: req)
        }

        let tokenHash = AuthTokenService.hashToken(accessToken)
        guard let authToken = try await AppAuthToken.query(on: req.db)
            .filter(\.$accessTokenHash, .equal, tokenHash)
            .with(\.$user)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid access token.")
        }

        guard authToken.revoked == false, authToken.refreshed == false else {
            throw Abort(.unauthorized, reason: "Access token has been revoked.")
        }

        guard authToken.accessExpiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Access token expired.")
        }

        guard authToken.user.isActive else {
            throw Abort(.unauthorized, reason: "User is inactive.")
        }

        req.auth.login(authToken.user)
        req.auth.login(authToken)
        return try await next.respond(to: req)
    }
}
