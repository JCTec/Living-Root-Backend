import Fluent

struct CreateRolePermission: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(RolePermission.schema)
            .id()
            .field("role", .string, .required)
            .field("permission_key", .string, .required)
            .field("is_allowed", .bool, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "role", "permission_key")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RolePermission.schema).delete()
    }
}
