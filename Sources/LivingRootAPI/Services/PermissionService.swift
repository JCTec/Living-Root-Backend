import Fluent

enum PermissionService {
    static func hasPermission(
        user: AppUser,
        permission: PermissionKey,
        on database: any Database
    ) async throws -> Bool {
        try await RolePermission.query(on: database)
            .filter(\.$role, .equal, user.role)
            .filter(\.$permissionKey, .equal, permission.rawValue)
            .filter(\.$isAllowed, .equal, true)
            .first() != nil
    }
}
