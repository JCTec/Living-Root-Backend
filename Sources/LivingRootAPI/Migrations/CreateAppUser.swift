import Fluent

struct CreateAppUser: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(AppUser.schema)
            .id()
            .field("name", .string, .required)
            .field("username", .string, .required)
            .field("email", .string, .required)
            .field("password_hash", .string, .required)
            .field("role", .string, .required)
            .field("is_active", .bool, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "username")
            .unique(on: "email")
            .create()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(AppUser.schema).delete()
    }
}
