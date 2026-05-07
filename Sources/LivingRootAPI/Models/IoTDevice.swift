import Fluent
import Foundation
import Vapor

final class IoTDevice: Model, Authenticatable, @unchecked Sendable {
    static let schema = "iot_devices"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "name")
    var name: String

    @OptionalField(key: "hardware_identifier")
    var hardwareIdentifier: String?

    @OptionalField(key: "location_label")
    var locationLabel: String?

    @Field(key: "credential_hash")
    var credentialHash: String

    @Field(key: "credential_prefix")
    var credentialPrefix: String

    @Field(key: "is_active")
    var isActive: Bool

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    init() {}

    init(
        id: UUID? = nil,
        name: String,
        hardwareIdentifier: String?,
        locationLabel: String?,
        credentialHash: String,
        credentialPrefix: String,
        isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.hardwareIdentifier = hardwareIdentifier
        self.locationLabel = locationLabel
        self.credentialHash = credentialHash
        self.credentialPrefix = credentialPrefix
        self.isActive = isActive
    }
}
