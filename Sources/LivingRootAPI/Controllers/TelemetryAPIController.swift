import Fluent
import Foundation
import Vapor

struct TelemetryAPIController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let api = routes.grouped("api")

        api.group("iot") { iot in
            iot.group("auth") { auth in
                auth.post("token", use: self.issueDeviceToken)

                let refreshProtected = auth.grouped(
                    DeviceRefreshTokenAuthenticatorMiddleware()
                )
                refreshProtected.post("refresh", use: self.refreshDeviceToken)
                refreshProtected.post("logout", use: self.logoutDevice)
            }

            let tokenProtected = iot.grouped(DeviceAccessTokenAuthenticatorMiddleware())
            tokenProtected.post("telemetry", use: self.ingestTelemetry)
        }

        let mobile = api.grouped("mobile").grouped(
            AccessTokenAuthenticatorMiddleware(),
            PrincipalGuardMiddleware<AppUser>(reason: "Access token authentication required."),
            RequirePermissionMiddleware(permission: .telemetryRead)
        )
        mobile.get("telemetry", use: self.telemetryRange)
        mobile.get("telemetry", "latest", use: self.latestTelemetry)
    }

    @Sendable
    private func ingestTelemetry(req: Request) async throws -> IoTTelemetryIngestResponse {
        let payload = try req.content.decode(IoTTelemetryPayload.self)
        let device = try req.requireCurrentIoTDevice()
        if let hardwareIdentifier = payload.hardwareIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines),
           hardwareIdentifier.isEmpty == false,
           hardwareIdentifier != device.hardwareIdentifier
        {
            throw Abort(.forbidden, reason: "Telemetry token does not belong to the supplied hardwareIdentifier.")
        }

        let deviceID = try device.requireID()
        let recordedAt = payload.recordedAt ?? Date()
        let metrics = payload.metrics
        guard !metrics.isEmpty else {
            throw Abort(.badRequest, reason: "At least one telemetry metric is required.")
        }

        for metric in metrics {
            try await TelemetryReading(
                deviceID: deviceID,
                metricKind: metric.kind,
                value: metric.value,
                recordedAt: recordedAt
            ).save(on: req.db)
        }

        return IoTTelemetryIngestResponse(
            status: "accepted",
            device: DeviceAPISummary(device: device),
            storedReadings: metrics.count,
            recordedAt: recordedAt
        )
    }

    @Sendable
    private func latestTelemetry(req: Request) async throws -> MobileLatestTelemetryResponse {
        let devices = try await IoTDevice.query(on: req.db)
            .filter(\.$isActive == true)
            .all()

        var deviceSummaries: [MobileDeviceTelemetrySummary] = []
        for device in devices {
            let readings = try await TelemetryReading.query(on: req.db)
                .filter(\.$device.$id == device.requireID())
                .sort(\.$recordedAt, .descending)
                .limit(40)
                .all()

            deviceSummaries.append(
                MobileDeviceTelemetrySummary(
                    device: DeviceAPISummary(device: device),
                    latest: latestValues(from: readings)
                )
            )
        }

        return MobileLatestTelemetryResponse(devices: deviceSummaries)
    }

    @Sendable
    private func telemetryRange(req: Request) async throws -> MobileTelemetryRangeResponse {
        let range = try APITelemetryRange.fromQuery(req.query[String.self, at: "range"])
        let cutoff = Date().addingTimeInterval(-range.interval)

        var query = TelemetryReading.query(on: req.db)
            .filter(\.$recordedAt >= cutoff)
            .sort(\.$recordedAt, .ascending)

        if let hardwareIdentifier = req.query[String.self, at: "hardwareIdentifier"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hardwareIdentifier.isEmpty
        {
            guard let device = try await IoTDevice.query(on: req.db)
                .filter(\.$hardwareIdentifier == hardwareIdentifier)
                .first()
            else {
                throw Abort(.notFound, reason: "Device is not configured.")
            }
            query = query.filter(\.$device.$id == (try device.requireID()))
        }

        let readings = try await query.limit(1_000).all()
        var readingRows: [MobileTelemetryReading] = []
        readingRows.reserveCapacity(readings.count)
        for reading in readings {
            let device = try await reading.$device.get(on: req.db)
            readingRows.append(MobileTelemetryReading(reading: reading, device: device))
        }

        return MobileTelemetryRangeResponse(
            range: range.rawValue,
            readings: readingRows
        )
    }

    @Sendable
    private func issueDeviceToken(req: Request) async throws -> IoTDeviceAuthResponse {
        let payload = try req.content.decode(DeviceTokenRequest.self)
        let hardwareIdentifier = payload.hardwareIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hardwareIdentifier.isEmpty == false else {
            throw Abort(.badRequest, reason: "hardwareIdentifier is required.")
        }

        guard let device = try await IoTDevice.query(on: req.db)
            .filter(\.$hardwareIdentifier == hardwareIdentifier)
            .first()
        else {
            throw Abort(.notFound, reason: "Device is not configured.")
        }

        guard device.isActive else {
            throw Abort(.forbidden, reason: "Device is inactive.")
        }

        guard try Bcrypt.verify(payload.credential, created: device.credentialHash) else {
            throw Abort(.unauthorized, reason: "Invalid device credential.")
        }

        let pair = try await DeviceAuthTokenService.issueTokenPair(
            deviceID: try device.requireID(),
            rememberMe: payload.rememberMe ?? false,
            deviceSessionKey: payload.deviceSessionKey?.nilIfBlank ?? UUID().uuidString.lowercased(),
            userAgent: req.headers.first(name: .userAgent),
            ipAddress: req.remoteAddress?.description,
            on: req.db
        )

        return IoTDeviceAuthResponse(
            accessToken: pair.accessToken,
            refreshToken: pair.refreshToken,
            expires: pair.expires,
            refreshExpires: pair.refreshExpires,
            device: DeviceAPISummary(device: device)
        )
    }

    @Sendable
    private func refreshDeviceToken(req: Request) async throws -> AuthTokenPairResponse {
        let currentToken = try req.requireCurrentDeviceAuthToken()
        let device = try req.requireCurrentIoTDevice()
        let deviceID = try device.requireID()
        let rememberMe = currentToken.refreshExpiresAt.timeIntervalSince(Date()) > (7 * 24 * 60 * 60)

        return try await req.db.transaction { database in
            currentToken.refreshed = true
            currentToken.refreshedAt = Date()
            try await currentToken.update(on: database)

            return try await DeviceAuthTokenService.issueTokenPair(
                deviceID: deviceID,
                rememberMe: rememberMe,
                deviceSessionKey: currentToken.deviceSessionKey,
                userAgent: req.headers.first(name: .userAgent),
                ipAddress: req.remoteAddress?.description,
                on: database
            )
        }
    }

    @Sendable
    private func logoutDevice(req: Request) async throws -> AuthLogoutResponse {
        let currentToken = try req.requireCurrentDeviceAuthToken()
        let device = try req.requireCurrentIoTDevice()
        let deviceID = try device.requireID()
        var tokenIDs: Set<UUID> = []
        if let tokenID = currentToken.id {
            tokenIDs.insert(tokenID)
        }

        if let deviceSessionKey = currentToken.deviceSessionKey, deviceSessionKey.isEmpty == false {
            let tokens = try await DeviceAuthToken.query(on: req.db)
                .filter(\.$device.$id, .equal, deviceID)
                .filter(\.$deviceSessionKey, .equal, deviceSessionKey)
                .all()
                .compactMap(\.id)
            tokenIDs.formUnion(tokens)
        }

        let now = Date()
        for tokenID in tokenIDs {
            guard let token = try await DeviceAuthToken.find(tokenID, on: req.db) else { continue }
            token.revoked = true
            token.refreshed = true
            token.revokedAt = now
            token.refreshedAt = token.refreshedAt ?? now
            try await token.update(on: req.db)
        }

        return AuthLogoutResponse(success: true)
    }

    private func latestValues(from readings: [TelemetryReading]) -> [String: MobileMetricValue] {
        var values: [String: MobileMetricValue] = [:]
        for reading in readings where values[reading.metricKind] == nil {
            values[reading.metricKind] = MobileMetricValue(
                value: reading.value,
                recordedAt: reading.recordedAt ?? .distantPast
            )
        }
        return values
    }
}

private struct IoTTelemetryPayload: Content {
    let hardwareIdentifier: String?
    let ph: Double?
    let ec: Double?
    let waterTemperature: Double?
    let waterLevel: Double?
    let recordedAt: Date?

    var metrics: [(kind: String, value: Double)] {
        [
            ("ph", ph),
            ("ec", ec),
            ("waterTemperature", waterTemperature),
            ("waterLevel", waterLevel)
        ].compactMap { kind, value in
            value.map { (kind, $0) }
        }
    }
}

private struct DeviceTokenRequest: Content {
    let hardwareIdentifier: String
    let credential: String
    let rememberMe: Bool?
    let deviceSessionKey: String?
}

struct DeviceRefreshRequest: Content {
    let refreshToken: String
}

private struct IoTDeviceAuthResponse: Content {
    let accessToken: String
    let refreshToken: String
    let expires: Date
    let refreshExpires: Date
    let device: DeviceAPISummary
}

private struct IoTTelemetryIngestResponse: Content {
    let status: String
    let device: DeviceAPISummary
    let storedReadings: Int
    let recordedAt: Date
}

private struct DeviceAPISummary: Content {
    let id: UUID?
    let name: String
    let hardwareIdentifier: String?
    let locationLabel: String?

    init(device: IoTDevice) {
        self.id = device.id
        self.name = device.name
        self.hardwareIdentifier = device.hardwareIdentifier
        self.locationLabel = device.locationLabel
    }
}

private struct MobileLatestTelemetryResponse: Content {
    let devices: [MobileDeviceTelemetrySummary]
}

private struct MobileDeviceTelemetrySummary: Content {
    let device: DeviceAPISummary
    let latest: [String: MobileMetricValue]
}

private struct MobileMetricValue: Content {
    let value: Double
    let recordedAt: Date
}

private struct MobileTelemetryRangeResponse: Content {
    let range: String
    let readings: [MobileTelemetryReading]
}

private struct MobileTelemetryReading: Content {
    let device: DeviceAPISummary
    let metricKind: String
    let value: Double
    let recordedAt: Date

    init(reading: TelemetryReading, device: IoTDevice) {
        self.device = DeviceAPISummary(device: device)
        self.metricKind = reading.metricKind
        self.value = reading.value
        self.recordedAt = reading.recordedAt ?? .distantPast
    }
}

private enum APITelemetryRange: String {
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

    static func fromQuery(_ rawValue: String?) throws -> Self {
        guard let rawValue = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              rawValue.isEmpty == false
        else {
            return .twentyFourHours
        }

        guard let range = Self(rawValue: rawValue) else {
            throw Abort(.badRequest, reason: "range must be one of: 24h, 7d, 30d.")
        }
        return range
    }
}
