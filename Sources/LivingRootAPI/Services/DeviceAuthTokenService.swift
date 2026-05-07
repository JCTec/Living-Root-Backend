import Fluent
import Foundation
import Vapor

enum DeviceAuthTokenService {
    private static let defaultAccessTTL: TimeInterval = 15 * 60
    private static let defaultRefreshTTL: TimeInterval = 7 * 24 * 60 * 60
    private static let rememberedRefreshTTL: TimeInterval = 30 * 24 * 60 * 60

    static func issueTokenPair(
        deviceID: UUID,
        rememberMe: Bool,
        deviceSessionKey: String?,
        userAgent: String?,
        ipAddress: String?,
        on database: any Database
    ) async throws -> AuthTokenPairResponse {
        let now = Date()
        let accessToken = AuthTokenService.randomToken(byteCount: 32)
        let refreshToken = AuthTokenService.randomToken(byteCount: 48)
        let accessExpiresAt = now.addingTimeInterval(defaultAccessTTL)
        let refreshExpiresAt = now.addingTimeInterval(rememberMe ? rememberedRefreshTTL : defaultRefreshTTL)

        try await DeviceAuthToken(
            deviceID: deviceID,
            accessTokenHash: AuthTokenService.hashToken(accessToken),
            refreshTokenHash: AuthTokenService.hashToken(refreshToken),
            accessExpiresAt: accessExpiresAt,
            refreshExpiresAt: refreshExpiresAt,
            deviceSessionKey: deviceSessionKey,
            userAgent: userAgent?.prefix(255).description,
            ipAddress: ipAddress?.prefix(120).description
        ).create(on: database)

        return AuthTokenPairResponse(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expires: accessExpiresAt,
            refreshExpires: refreshExpiresAt
        )
    }
}
