import Fluent
import Foundation
import Vapor

final class AppUser: Model, Authenticatable, @unchecked Sendable {
    static let schema = "app_users"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "name")
    var name: String

    @Field(key: "username")
    var username: String

    @Field(key: "email")
    var email: String

    @Field(key: "password_hash")
    var passwordHash: String

    @Field(key: "role")
    var role: String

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
        username: String,
        email: String,
        passwordHash: String,
        role: UserRole,
        isActive: Bool = true
    ) {
        self.id = id
        self.name = name
        self.username = username
        self.email = email
        self.passwordHash = passwordHash
        self.role = role.rawValue
        self.isActive = isActive
    }

    var roleValue: UserRole {
        UserRole(rawValue: role) ?? .operatorUser
    }
}
