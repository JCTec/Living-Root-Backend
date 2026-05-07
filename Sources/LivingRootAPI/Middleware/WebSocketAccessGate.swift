import Foundation
import Vapor

enum WebSocketAccessGate {
    static func requireAuthenticatedUser(req: Request) async throws -> AppUser {
        guard let accessToken = req.headers.bearerAuthorization?.token else {
            throw Abort(.unauthorized, reason: "Bearer access token is required for websocket access.")
        }

        let tokenHash = AuthTokenService.hashToken(accessToken)
        guard let authToken = try await AppAuthToken.query(on: req.db)
            .filter(\.$accessTokenHash, .equal, tokenHash)
            .with(\.$user)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid websocket access token.")
        }

        guard authToken.revoked == false, authToken.refreshed == false else {
            throw Abort(.unauthorized, reason: "Websocket access token has been revoked.")
        }

        guard authToken.accessExpiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Websocket access token expired.")
        }

        guard authToken.user.isActive else {
            throw Abort(.unauthorized, reason: "User is inactive.")
        }

        return authToken.user
    }
}
