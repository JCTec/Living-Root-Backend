import Foundation

enum UserRole: String, Codable, CaseIterable, Sendable {
    case admin = "ADMIN"
    case operatorUser = "OPERATOR"
}
