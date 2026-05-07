import Foundation

enum PermissionKey: String, Codable, CaseIterable, Sendable {
    case adminConsoleAccess = "admin.console.access"
    case devicesManage = "devices.manage"
    case telemetryRead = "telemetry.read"
    case alertsRead = "alerts.read"
}
