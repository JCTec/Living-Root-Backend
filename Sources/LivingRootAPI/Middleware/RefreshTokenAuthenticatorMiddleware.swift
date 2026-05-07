import Foundation
import Vapor

struct RefreshTokenAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let payload: AuthRefreshRequest
        do {
            payload = try req.content.decode(AuthRefreshRequest.self)
        } catch {
            throw Abort(.badRequest, reason: "refreshToken is required.")
        }

        let refreshToken = payload.refreshToken.trimmed
        guard refreshToken.isEmpty == false else {
            throw Abort(.badRequest, reason: "refreshToken is required.")
        }

        let tokenHash = AuthTokenService.hashToken(refreshToken)
        guard let authToken = try await AppAuthToken.query(on: req.db)
            .filter(\.$refreshTokenHash, .equal, tokenHash)
            .with(\.$user)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid refresh token.")
        }

        guard authToken.refreshed == false, authToken.revoked == false else {
            throw Abort(.unauthorized, reason: "Token has already been rotated or revoked.")
        }

        guard authToken.refreshExpiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Refresh token expired.")
        }

        guard authToken.user.isActive else {
            throw Abort(.unauthorized, reason: "User is inactive.")
        }

        req.auth.login(authToken.user)
        req.auth.login(authToken)
        return try await next.respond(to: req)
    }
}
