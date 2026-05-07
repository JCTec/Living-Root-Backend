import Fluent

struct CreateIoTDevice: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(IoTDevice.schema)
            .id()
            .field("name", .string, .required)
            .field("hardware_identifier", .string)
            .field("location_label", .string)
            .field("credential_hash", .string, .required)
            .field("credential_prefix", .string, .required)
            .field("is_active", .bool, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(IoTDevice.schema).delete()
    }
}
