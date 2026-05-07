import Fluent

struct CreateTelemetryReading: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(TelemetryReading.schema)
            .id()
            .field("device_id", .uuid, .required, .references(IoTDevice.schema, "id", onDelete: .cascade))
            .field("metric_kind", .string, .required)
            .field("value", .double, .required)
            .field("recorded_at", .datetime, .required)
            .field("created_at", .datetime)
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(TelemetryReading.schema).delete()
    }
}
