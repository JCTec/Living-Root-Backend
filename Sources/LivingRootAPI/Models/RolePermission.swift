import Fluent
import Foundation

final class RolePermission: Model, @unchecked Sendable {
    static let schema = "role_permissions"

    @ID(key: .id)
    var id: UUID?

    @Field(key: "role")
    var role: String

    @Field(key: "permission_key")
    var permissionKey: String

    @Field(key: "is_allowed")
    var isAllowed: Bool

    @Timestamp(key: "created_at", on: .create)
    var createdAt: Date?

    @Timestamp(key: "updated_at", on: .update)
    var updatedAt: Date?

    init() {}

    init(id: UUID? = nil, role: UserRole, permission: PermissionKey, isAllowed: Bool) {
        self.id = id
        self.role = role.rawValue
        self.permissionKey = permission.rawValue
        self.isAllowed = isAllowed
    }
}
