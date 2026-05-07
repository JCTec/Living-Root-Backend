import Foundation
import Vapor

struct DeviceRefreshTokenAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        let payload: DeviceRefreshRequest
        do {
            payload = try req.content.decode(DeviceRefreshRequest.self)
        } catch {
            throw Abort(.badRequest, reason: "refreshToken is required.")
        }

        let refreshToken = payload.refreshToken.trimmed
        guard refreshToken.isEmpty == false else {
            throw Abort(.badRequest, reason: "refreshToken is required.")
        }

        let tokenHash = AuthTokenService.hashToken(refreshToken)
        guard let authToken = try await DeviceAuthToken.query(on: req.db)
            .filter(\.$refreshTokenHash, .equal, tokenHash)
            .with(\.$device)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid device refresh token.")
        }

        guard authToken.refreshed == false, authToken.revoked == false else {
            throw Abort(.unauthorized, reason: "Device token has already been rotated or revoked.")
        }

        guard authToken.refreshExpiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Device refresh token expired.")
        }

        guard authToken.device.isActive else {
            throw Abort(.forbidden, reason: "Device is inactive.")
        }

        req.auth.login(authToken.device)
        req.auth.login(authToken)
        return try await next.respond(to: req)
    }
}
