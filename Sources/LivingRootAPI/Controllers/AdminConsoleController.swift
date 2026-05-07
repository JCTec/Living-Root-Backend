import Fluent
import Foundation
import Vapor

struct AdminConsoleController: RouteCollection {
    private static let generatedCredentialSessionKey = "admin.generatedDeviceCredential"
    private static let loginErrorSessionKey = "admin.loginError"

    func boot(routes: any RoutesBuilder) throws {
        let admin = routes.grouped("admin")
        let sessionAwareAdmin = admin.grouped(SessionAuthenticatorMiddleware())
        let loginPageRoutes = admin.grouped(
            SessionAuthenticatorMiddleware(),
            RedirectIfAuthenticatedMiddleware(redirectPath: "/admin/dashboard")
        )
        let protectedAdmin = admin.grouped(
            SessionAuthenticatorMiddleware(),
            RedirectIfUnauthenticatedMiddleware(loginPath: "/admin/login"),
            PrincipalGuardMiddleware<AppUser>(reason: "Admin console session is required."),
            RequirePermissionMiddleware(permission: .adminConsoleAccess)
        )
        let csrfProtectedAdmin = protectedAdmin.grouped(CSRFMiddleware())

        sessionAwareAdmin.get(use: self.redirectToDashboard)
        loginPageRoutes.get("login", use: self.login)
        admin.grouped(CSRFMiddleware()).post("login", use: self.authenticate)
        csrfProtectedAdmin.post("logout", use: self.logout)
        protectedAdmin.get("dashboard", use: self.dashboard)
        protectedAdmin.get("devices", use: self.devices)
        csrfProtectedAdmin.post("devices", use: self.createDevice)
        protectedAdmin.get("telemetry", use: self.telemetry)
        protectedAdmin.get("alerts", use: self.alerts)
    }

    @Sendable
    func redirectToDashboard(req: Request) async throws -> Response {
        try ensureConsoleAllowed(req)
        guard req.auth.get(AppUser.self) != nil else {
            return req.redirect(to: "/admin/login")
        }
        return req.redirect(to: "/admin/dashboard")
    }

    @Sendable
    func login(req: Request) async throws -> View {
        try ensureConsoleAllowed(req)
        let loginError = req.session.data[Self.loginErrorSessionKey]
        req.session.data[Self.loginErrorSessionKey] = nil
        return try await req.view.render("admin_login", AdminLoginPage(
            title: "Living Root Login",
            csrfToken: CSRFTokenService.token(for: req),
            hasError: loginError != nil,
            errorMessage: loginError ?? ""
        ))
    }

    @Sendable
    func authenticate(req: Request) async throws -> Response {
        try ensureConsoleAllowed(req)
        let form = try req.content.decode(AdminLoginForm.self)
        let identifier = form.username.trimmed.lowercased()

        guard identifier.isEmpty == false, form.password.isEmpty == false else {
            req.session.data[Self.loginErrorSessionKey] = "Username and password are required."
            return req.redirect(to: "/admin/login")
        }

        var user = try await AppUser.query(on: req.db)
            .filter(\.$username == identifier)
            .first()
        if user == nil {
            user = try await AppUser.query(on: req.db)
                .filter(\.$email == identifier)
                .first()
        }

        guard let user,
              user.isActive,
              try Bcrypt.verify(form.password, created: user.passwordHash)
        else {
            req.session.data[Self.loginErrorSessionKey] = "Invalid admin username or password."
            return req.redirect(to: "/admin/login")
        }

        guard try await PermissionService.hasPermission(user: user, permission: .adminConsoleAccess, on: req.db) else {
            req.session.data[Self.loginErrorSessionKey] = "This account cannot access the admin console."
            return req.redirect(to: "/admin/login")
        }

        AuthSessionService.setAuthenticatedSession(
            req: req,
            userID: try user.requireID(),
            deviceSessionKey: AuthSessionService.currentDeviceSessionKey(from: req) ?? UUID().uuidString.lowercased()
        )
        let nextPath = sanitizeNextPath(AuthSessionService.consumeIntendedPath(req: req))
        return req.redirect(to: nextPath)
    }

    @Sendable
    func logout(req: Request) async throws -> Response {
        try ensureConsoleAllowed(req)
        AuthSessionService.clearAuthenticatedSession(req: req)
        req.session.data[Self.generatedCredentialSessionKey] = nil
        return req.redirect(to: "/admin/login")
    }

    @Sendable
    func dashboard(req: Request) async throws -> View {
        try ensureConsoleAllowed(req)
        let range = DashboardRange(rawValue: req.query[String.self, at: "range"] ?? "") ?? .twentyFourHours
        let cutoff = Date().addingTimeInterval(-range.interval)

        let devices = try await IoTDevice.query(on: req.db)
            .sort(\.$createdAt, .descending)
            .all()

        let readings = try await TelemetryReading.query(on: req.db)
            .filter(\.$recordedAt >= cutoff)
            .sort(\.$recordedAt, .descending)
            .limit(500)
            .all()

        let ph = latestMetric("ph", in: readings, fallback: 6.38)
        let ec = latestMetric("ec", in: readings, fallback: 1.89)
        let waterTemperature = latestMetric("waterTemperature", in: readings, fallback: 21.8)
        let waterLevel = latestMetric("waterLevel", in: readings, fallback: 82.0)
        let activeDevices = devices.filter(\.isActive).count
        let orderedReadings = readings.sorted { ($0.recordedAt ?? .distantPast) < ($1.recordedAt ?? .distantPast) }

        let context = AdminDashboardPage(
            title: "Living Root Dashboard",
            csrfToken: CSRFTokenService.token(for: req),
            isDashboardActive: true,
            isDevicesActive: false,
            isTelemetryActive: false,
            isAlertsActive: false,
            is24hRangeActive: range == .twentyFourHours,
            is7dRangeActive: range == .sevenDays,
            is30dRangeActive: range == .thirtyDays,
            selectedRangeLabel: range.label,
            status: devices.contains(where: \.isActive) ? "Stable" : "Needs setup",
            statusClass: devices.contains(where: \.isActive) ? "stable" : "setup",
            phValue: String(format: "%.2f", ph),
            ecValue: String(format: "%.2f", ec),
            waterTemperatureValue: String(format: "%.1f", waterTemperature),
            waterLevelValue: String(format: "%.0f", waterLevel),
            activeDeviceCount: activeDevices,
            telemetryCount: readings.count,
            phChartSVG: Self.metricChartSVG(
                title: "pH trend for \(range.label)",
                readings: orderedReadings,
                metricKind: "ph",
                fallback: ph,
                minimum: 5.5,
                maximum: 7.0,
                range: range
            ),
            ecChartSVG: Self.metricChartSVG(
                title: "EC trend for \(range.label)",
                readings: orderedReadings,
                metricKind: "ec",
                fallback: ec,
                minimum: 1.0,
                maximum: 2.2,
                range: range
            ),
            waterTemperatureChartSVG: Self.metricChartSVG(
                title: "Water temperature trend for \(range.label)",
                readings: orderedReadings,
                metricKind: "waterTemperature",
                fallback: waterTemperature,
                minimum: 18.0,
                maximum: 24.0,
                range: range
            ),
            waterLevelChartSVG: Self.metricChartSVG(
                title: "Water level trend for \(range.label)",
                readings: orderedReadings,
                metricKind: "waterLevel",
                fallback: waterLevel,
                minimum: 70.0,
                maximum: 95.0,
                range: range
            )
        )

        return try await req.view.render("admin_dashboard", context)
    }

    @Sendable
    func devices(req: Request) async throws -> View {
        try ensureConsoleAllowed(req)
        let generatedCredential = req.session.data[Self.generatedCredentialSessionKey]
        req.session.data[Self.generatedCredentialSessionKey] = nil
        return try await renderDevices(req: req, generatedCredential: generatedCredential)
    }

    @Sendable
    func createDevice(req: Request) async throws -> Response {
        try ensureConsoleAllowed(req)

        let form = try req.content.decode(DeviceForm.self)
        let credential = Self.generateDevelopmentCredential()
        let hardwareIdentifier = cleaned(form.hardwareIdentifier)
        let device: IoTDevice

        if let hardwareIdentifier,
           let existing = try await IoTDevice.query(on: req.db)
               .filter(\.$hardwareIdentifier == hardwareIdentifier)
               .first()
        {
            existing.name = cleaned(form.name) ?? existing.name
            existing.locationLabel = cleaned(form.locationLabel)
            existing.credentialHash = try Bcrypt.hash(credential)
            existing.credentialPrefix = String(credential.prefix(12))
            existing.isActive = true
            device = existing
        } else {
            device = try IoTDevice(
                name: cleaned(form.name) ?? "Living Root Device",
                hardwareIdentifier: hardwareIdentifier,
                locationLabel: cleaned(form.locationLabel),
                credentialHash: Bcrypt.hash(credential),
                credentialPrefix: String(credential.prefix(12)),
                isActive: true
            )
        }

        try await device.save(on: req.db)
        req.session.data[Self.generatedCredentialSessionKey] = credential
        return req.redirect(to: "/admin/devices")
    }

    private func renderDevices(req: Request, generatedCredential: String?) async throws -> View {
        let devices = try await IoTDevice.query(on: req.db)
            .sort(\.$createdAt, .descending)
            .all()

        let readings = try await TelemetryReading.query(on: req.db)
            .sort(\.$recordedAt, .descending)
            .limit(12)
            .all()

        var readingRows: [TelemetryReadingRow] = []
        readingRows.reserveCapacity(readings.count)

        for reading in readings {
            let device = try await reading.$device.get(on: req.db)
            readingRows.append(
                TelemetryReadingRow(
                    deviceName: device.name,
                    metricKind: reading.metricKind,
                    value: String(format: "%.2f", reading.value),
                    recordedAt: reading.recordedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown"
                )
            )
        }

        let context = AdminDevicesPage(
            title: "Living Root Admin",
            csrfToken: CSRFTokenService.token(for: req),
            isDashboardActive: false,
            isDevicesActive: true,
            isTelemetryActive: false,
            isAlertsActive: false,
            generatedCredential: generatedCredential ?? "",
            hasGeneratedCredential: generatedCredential != nil,
            deviceCount: devices.count,
            devices: devices.map(DeviceRow.init(device:)),
            readings: readingRows
        )

        return try await req.view.render("admin_devices", context)
    }

    @Sendable
    func telemetry(req: Request) async throws -> View {
        try ensureConsoleAllowed(req)
        let range = DashboardRange(rawValue: req.query[String.self, at: "range"] ?? "") ?? .twentyFourHours
        let cutoff = Date().addingTimeInterval(-range.interval)
        let readings = try await TelemetryReading.query(on: req.db)
            .filter(\.$recordedAt >= cutoff)
            .sort(\.$recordedAt, .descending)
            .limit(200)
            .all()

        var rows: [TelemetryReadingRow] = []
        rows.reserveCapacity(readings.count)
        for reading in readings {
            let device = try await reading.$device.get(on: req.db)
            rows.append(
                TelemetryReadingRow(
                    deviceName: device.name,
                    metricKind: reading.metricKind,
                    value: String(format: "%.2f", reading.value),
                    recordedAt: reading.recordedAt?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown"
                )
            )
        }

        return try await req.view.render("admin_telemetry", AdminTelemetryPage(
            title: "Living Root Telemetry",
            csrfToken: CSRFTokenService.token(for: req),
            isDashboardActive: false,
            isDevicesActive: false,
            isTelemetryActive: true,
            isAlertsActive: false,
            is24hRangeActive: range == .twentyFourHours,
            is7dRangeActive: range == .sevenDays,
            is30dRangeActive: range == .thirtyDays,
            selectedRangeLabel: range.label,
            readingCount: rows.count,
            readings: rows
        ))
    }

    @Sendable
    func alerts(req: Request) async throws -> View {
        try ensureConsoleAllowed(req)
        let readings = try await TelemetryReading.query(on: req.db)
            .sort(\.$recordedAt, .descending)
            .limit(40)
            .all()

        let ph = latestMetric("ph", in: readings, fallback: 6.38)
        let ec = latestMetric("ec", in: readings, fallback: 1.89)
        let waterLevel = latestMetric("waterLevel", in: readings, fallback: 82.0)
        var alerts: [AlertRow] = []

        if !(5.8...6.8).contains(ph) {
            alerts.append(AlertRow(severity: "Attention", message: "pH is outside the expected range.", detail: String(format: "%.2f", ph)))
        }
        if !(1.1...2.1).contains(ec) {
            alerts.append(AlertRow(severity: "Attention", message: "EC is outside the expected range.", detail: String(format: "%.2f mS/cm", ec)))
        }
        if waterLevel < 75 {
            alerts.append(AlertRow(severity: "Attention", message: "Water level is below target.", detail: String(format: "%.0f%%", waterLevel)))
        }

        return try await req.view.render("admin_alerts", AdminAlertsPage(
            title: "Living Root Alerts",
            csrfToken: CSRFTokenService.token(for: req),
            isDashboardActive: false,
            isDevicesActive: false,
            isTelemetryActive: false,
            isAlertsActive: true,
            hasAlerts: !alerts.isEmpty,
            alertCount: alerts.count,
            alerts: alerts
        ))
    }

    private func latestMetric(_ metricKind: String, in readings: [TelemetryReading], fallback: Double) -> Double {
        readings.first(where: { $0.metricKind == metricKind })?.value ?? fallback
    }

    private static func metricChartSVG(
        title: String,
        readings: [TelemetryReading],
        metricKind: String,
        fallback: Double,
        minimum: Double,
        maximum: Double,
        range: DashboardRange
    ) -> String {
        let values = readings
            .filter { $0.metricKind == metricKind }
            .compactMap { reading -> (Date, Double)? in
                guard let recordedAt = reading.recordedAt else {
                    return nil
                }
                return (recordedAt, reading.value)
            }

        let chartValues: [(Date, Double)]
        if values.isEmpty {
            chartValues = [(Date().addingTimeInterval(-range.interval), fallback), (Date(), fallback)]
        } else if values.count == 1, let only = values.first {
            chartValues = [(only.0.addingTimeInterval(-range.interval), only.1), only]
        } else {
            chartValues = values
        }

        let left = 42.0
        let top = 18.0
        let width = 560.0
        let height = 198.0
        let bottom = top + height
        let start = chartValues.map(\.0).min() ?? Date().addingTimeInterval(-range.interval)
        let end = chartValues.map(\.0).max() ?? Date()
        let duration = max(end.timeIntervalSince(start), 1)
        let valueRange = max(maximum - minimum, 1)

        let points = chartValues.map { date, value in
            let x = left + (date.timeIntervalSince(start) / duration) * width
            let clamped = min(max(value, minimum), maximum)
            let y = bottom - ((clamped - minimum) / valueRange) * height
            return (x, y)
        }

        let pointString = points
            .map { String(format: "%.1f,%.1f", $0.0, $0.1) }
            .joined(separator: " ")
        let areaString = "\(String(format: "%.1f,%.1f", left, bottom)) \(pointString) \(String(format: "%.1f,%.1f", left + width, bottom))"

        return """
        <svg class="chart-svg" viewBox="0 0 640 270" role="img" aria-label="\(title)">
          <defs>
            <linearGradient id="\(metricKind)Fill" x1="0" x2="0" y1="0" y2="1">
              <stop offset="0%" stop-color="#cfe4f7" stop-opacity="0.88"/>
              <stop offset="100%" stop-color="#e9f4fb" stop-opacity="0.72"/>
            </linearGradient>
          </defs>
          <path d="M42 18 H602 M42 84 H602 M42 150 H602 M42 216 H602" stroke="#d4dce2" stroke-width="1"/>
          <path d="M182 18 V232 M322 18 V232 M462 18 V232" stroke="#d3dbe2" stroke-width="1.5" stroke-dasharray="5 5"/>
          <polygon points="\(areaString)" fill="url(#\(metricKind)Fill)"/>
          <polyline points="\(pointString)" fill="none" stroke="#238be4" stroke-width="4" stroke-linecap="round" stroke-linejoin="round"/>
          <text x="610" y="25" fill="#92979d" font-size="18">\(String(format: "%.1f", maximum))</text>
          <text x="610" y="219" fill="#92979d" font-size="18">\(String(format: "%.1f", minimum))</text>
          <text x="42" y="258" fill="#92979d" font-size="18">\(range.startLabel)</text>
          <text x="530" y="258" fill="#92979d" font-size="18">now</text>
        </svg>
        """
    }

    private func ensureConsoleAllowed(_ req: Request) throws {
        let explicitlyEnabled = Environment.get("ADMIN_CONSOLE_ENABLED") == "true"
        guard req.application.environment != .production || explicitlyEnabled else {
            throw Abort(.forbidden, reason: "Admin console is not enabled in this environment.")
        }
    }

    private func sanitizeNextPath(_ value: String?) -> String {
        guard let raw = value?.trimmed, raw.isEmpty == false else {
            return "/admin/dashboard"
        }
        guard raw.hasPrefix("/"), raw.hasPrefix("//") == false else {
            return "/admin/dashboard"
        }
        return raw
    }

    private func cleaned(_ value: String?, fallback: String? = nil) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else {
            return fallback
        }
        return trimmed
    }

    private static func generateDevelopmentCredential() -> String {
        var generator = SystemRandomNumberGenerator()
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        let body = String((0..<48).map { _ in
            alphabet[Int.random(in: 0..<alphabet.count, using: &generator)]
        })
        return "lrdev_\(body)"
    }
}

private struct DeviceForm: Content {
    var name: String?
    var hardwareIdentifier: String?
    var locationLabel: String?
}

private struct AdminLoginForm: Content {
    let username: String
    let password: String
}

private struct AdminLoginPage: Encodable {
    let title: String
    let csrfToken: String
    let hasError: Bool
    let errorMessage: String
}

private struct AdminDevicesPage: Encodable {
    let title: String
    let csrfToken: String
    let isDashboardActive: Bool
    let isDevicesActive: Bool
    let isTelemetryActive: Bool
    let isAlertsActive: Bool
    let generatedCredential: String
    let hasGeneratedCredential: Bool
    let deviceCount: Int
    let devices: [DeviceRow]
    let readings: [TelemetryReadingRow]
}

private struct AdminDashboardPage: Encodable {
    let title: String
    let csrfToken: String
    let isDashboardActive: Bool
    let isDevicesActive: Bool
    let isTelemetryActive: Bool
    let isAlertsActive: Bool
    let is24hRangeActive: Bool
    let is7dRangeActive: Bool
    let is30dRangeActive: Bool
    let selectedRangeLabel: String
    let status: String
    let statusClass: String
    let phValue: String
    let ecValue: String
    let waterTemperatureValue: String
    let waterLevelValue: String
    let activeDeviceCount: Int
    let telemetryCount: Int
    let phChartSVG: String
    let ecChartSVG: String
    let waterTemperatureChartSVG: String
    let waterLevelChartSVG: String
}

private enum DashboardRange: String {
    case twentyFourHours = "24h"
    case sevenDays = "7d"
    case thirtyDays = "30d"

    var interval: TimeInterval {
        switch self {
        case .twentyFourHours:
            60 * 60 * 24
        case .sevenDays:
            60 * 60 * 24 * 7
        case .thirtyDays:
            60 * 60 * 24 * 30
        }
    }

    var label: String {
        switch self {
        case .twentyFourHours:
            "24 hours"
        case .sevenDays:
            "7 days"
        case .thirtyDays:
            "30 days"
        }
    }

    var startLabel: String {
        switch self {
        case .twentyFourHours:
            "24h ago"
        case .sevenDays:
            "7d ago"
        case .thirtyDays:
            "30d ago"
        }
    }
}

private struct DeviceRow: Encodable {
    let id: String
    let name: String
    let hardwareIdentifier: String
    let locationLabel: String
    let credentialPrefix: String
    let isActive: Bool
    let createdAt: String

    init(device: IoTDevice) {
        self.id = device.id?.uuidString ?? ""
        self.name = device.name
        self.hardwareIdentifier = device.hardwareIdentifier ?? "Not set"
        self.locationLabel = device.locationLabel ?? "Not set"
        self.credentialPrefix = device.credentialPrefix
        self.isActive = device.isActive
        self.createdAt = device.createdAt?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown"
    }
}

private struct TelemetryReadingRow: Encodable {
    let deviceName: String
    let metricKind: String
    let value: String
    let recordedAt: String
}

private struct AdminTelemetryPage: Encodable {
    let title: String
    let csrfToken: String
    let isDashboardActive: Bool
    let isDevicesActive: Bool
    let isTelemetryActive: Bool
    let isAlertsActive: Bool
    let is24hRangeActive: Bool
    let is7dRangeActive: Bool
    let is30dRangeActive: Bool
    let selectedRangeLabel: String
    let readingCount: Int
    let readings: [TelemetryReadingRow]
}

private struct AdminAlertsPage: Encodable {
    let title: String
    let csrfToken: String
    let isDashboardActive: Bool
    let isDevicesActive: Bool
    let isTelemetryActive: Bool
    let isAlertsActive: Bool
    let hasAlerts: Bool
    let alertCount: Int
    let alerts: [AlertRow]
}

private struct AlertRow: Encodable {
    let severity: String
    let message: String
    let detail: String
}
