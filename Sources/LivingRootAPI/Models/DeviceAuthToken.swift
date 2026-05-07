import Fluent
import Foundation
import Vapor

final class DeviceAuthToken: Model, Authenticatable, @unchecked Sendable {
    static let schema = "device_auth_tokens"

    @ID(key: .id)
    var id: UUID?

    @Parent(key: "device_id")
    var device: IoTDevice

    @Field(key: "access_token_hash")
    var accessTokenHash: String

    @Field(key: "refresh_token_hash")
    var refreshTokenHash: String

    @Field(key: "refreshed")
    var refreshed: Bool

    @Field(key: "revoked")
    var revoked: Bool

    @Field(key: "access_expires_at")
    var accessExpiresAt: Date

    @Field(key: "refresh_expires_at")
    var refreshExpiresAt: Date

    @OptionalField(key: "device_session_key")
    var deviceSessionKey: String?

    @OptionalField(key: "user_agent")
    var userAgent: String?

    @OptionalField(key: "ip_address")
    var ipAddress: String?

    @OptionalField(key: "refreshed_at")
    var refreshedAt: Date?

    @OptionalField(key: "revoked_at")
    var revokedAt: Date?

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        deviceID: UUID,
        accessTokenHash: String,
        refreshTokenHash: String,
        refreshed: Bool = false,
        revoked: Bool = false,
        accessExpiresAt: Date,
        refreshExpiresAt: Date,
        deviceSessionKey: String?,
        userAgent: String?,
        ipAddress: String?
    ) {
        self.id = id
        self.$device.id = deviceID
        self.accessTokenHash = accessTokenHash
        self.refreshTokenHash = refreshTokenHash
        self.refreshed = refreshed
        self.revoked = revoked
        self.accessExpiresAt = accessExpiresAt
        self.refreshExpiresAt = refreshExpiresAt
        self.deviceSessionKey = deviceSessionKey
        self.userAgent = userAgent
        self.ipAddress = ipAddress
    }
}
