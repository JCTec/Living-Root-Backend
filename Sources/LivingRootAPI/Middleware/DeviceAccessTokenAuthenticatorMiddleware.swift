import Foundation
import Vapor

struct DeviceAccessTokenAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(IoTDevice.self) == nil else {
            return try await next.respond(to: req)
        }

        guard let accessToken = req.headers.bearerAuthorization?.token else {
            return try await next.respond(to: req)
        }

        let tokenHash = AuthTokenService.hashToken(accessToken)
        guard let authToken = try await DeviceAuthToken.query(on: req.db)
            .filter(\.$accessTokenHash, .equal, tokenHash)
            .with(\.$device)
            .first()
        else {
            throw Abort(.unauthorized, reason: "Invalid device access token.")
        }

        guard authToken.revoked == false, authToken.refreshed == false else {
            throw Abort(.unauthorized, reason: "Device access token has been revoked.")
        }

        guard authToken.accessExpiresAt > Date() else {
            throw Abort(.unauthorized, reason: "Device access token expired.")
        }

        guard authToken.device.isActive else {
            throw Abort(.forbidden, reason: "Device is inactive.")
        }

        req.auth.login(authToken.device)
        req.auth.login(authToken)
        return try await next.respond(to: req)
    }
}
