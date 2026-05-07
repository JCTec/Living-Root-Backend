import Crypto
import Fluent
import Foundation
import Vapor

enum AuthTokenService {
    private static let defaultAccessTTL: TimeInterval = 15 * 60
    private static let defaultRefreshTTL: TimeInterval = 7 * 24 * 60 * 60
    private static let rememberedRefreshTTL: TimeInterval = 30 * 24 * 60 * 60

    static func issueTokenPair(
        userID: UUID,
        rememberMe: Bool,
        deviceSessionKey: String?,
        userAgent: String?,
        ipAddress: String?,
        on database: any Database
    ) async throws -> AuthTokenPairResponse {
        let now = Date()
        let accessToken = randomToken(byteCount: 32)
        let refreshToken = randomToken(byteCount: 48)
        let accessExpiresAt = now.addingTimeInterval(defaultAccessTTL)
        let refreshExpiresAt = now.addingTimeInterval(rememberMe ? rememberedRefreshTTL : defaultRefreshTTL)

        try await AppAuthToken(
            userID: userID,
            accessTokenHash: hashToken(accessToken),
            refreshTokenHash: hashToken(refreshToken),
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

    static func hashToken(_ raw: String) -> String {
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func randomToken(byteCount: Int) -> String {
        precondition(byteCount > 0)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for _ in 0..<byteCount {
            bytes.append(.random(in: .min ... .max))
        }
        return Data(bytes).base64URLEncodedString()
    }
}
