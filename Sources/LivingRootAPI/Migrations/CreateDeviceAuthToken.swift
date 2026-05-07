import Fluent

struct CreateDeviceAuthToken: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(DeviceAuthToken.schema)
            .id()
            .field("device_id", .uuid, .required, .references(IoTDevice.schema, "id", onDelete: .cascade))
            .field("access_token_hash", .string, .required)
            .field("refresh_token_hash", .string, .required)
            .field("refreshed", .bool, .required)
            .field("revoked", .bool, .required)
            .field("access_expires_at", .datetime, .required)
            .field("refresh_expires_at", .datetime, .required)
            .field("device_session_key", .string)
            .field("user_agent", .string)
            .field("ip_address", .string)
            .field("refreshed_at", .datetime)
            .field("revoked_at", .datetime)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "access_token_hash")
            .unique(on: "refresh_token_hash")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(DeviceAuthToken.schema).delete()
    }
}
