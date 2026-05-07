import Fluent
import Foundation
import Vapor

struct SeedDevelopmentDataCommand: AsyncCommand {
    struct Signature: CommandSignature {
        @Flag(name: "reset", help: "Delete existing seed telemetry for the development device before inserting samples.")
        var reset: Bool
    }

    let help = "Seeds deterministic Living Root development data."

    func run(using context: CommandContext, signature: Signature) async throws {
        guard context.application.environment != .production else {
            throw Abort(.forbidden, reason: "Development seed data cannot be created in production.")
        }

        try await context.application.autoMigrate()

        let admin = try await seedAdminUser(on: context.application.db)
        try await seedPermissions(on: context.application.db)
        let device = try await seedDevice(on: context.application.db)
        if signature.reset {
            try await TelemetryReading.query(on: context.application.db)
                .filter(\.$device.$id == device.requireID())
                .delete()
        }

        try await seedReadings(for: device, on: context.application.db)

        context.console.info("Living Root development seed data is ready.")
        context.console.info("Admin username: \(admin.username)")
        context.console.info("Admin password: \(Self.seedAdminPassword)")
        context.console.info("Device: \(device.name)")
        context.console.info("Hardware identifier: \(device.hardwareIdentifier ?? "living-root-dev-001")")
        context.console.info("Development credential: \(Self.seedCredential)")
        context.console.warning("Use this credential for local development only.")
    }

    private func seedAdminUser(on database: any Database) async throws -> AppUser {
        let passwordHash = try Bcrypt.hash(Self.seedAdminPassword)
        if let existing = try await AppUser.query(on: database)
            .filter(\.$username == Self.seedAdminUsername)
            .first()
        {
            existing.name = "Living Root Admin"
            existing.email = Self.seedAdminEmail
            existing.passwordHash = passwordHash
            existing.role = UserRole.admin.rawValue
            existing.isActive = true
            try await existing.save(on: database)
            return existing
        }

        let user = AppUser(
            name: "Living Root Admin",
            username: Self.seedAdminUsername,
            email: Self.seedAdminEmail,
            passwordHash: passwordHash,
            role: .admin,
            isActive: true
        )
        try await user.save(on: database)
        return user
    }

    private func seedPermissions(on database: any Database) async throws {
        for permission in PermissionKey.allCases {
            try await upsertPermission(role: .admin, permission: permission, isAllowed: true, on: database)
            try await upsertPermission(
                role: .operatorUser,
                permission: permission,
                isAllowed: permission == .telemetryRead || permission == .alertsRead,
                on: database
            )
        }
    }

    private func upsertPermission(
        role: UserRole,
        permission: PermissionKey,
        isAllowed: Bool,
        on database: any Database
    ) async throws {
        if let existing = try await RolePermission.query(on: database)
            .filter(\.$role == role.rawValue)
            .filter(\.$permissionKey == permission.rawValue)
            .first()
        {
            existing.isAllowed = isAllowed
            try await existing.save(on: database)
            return
        }

        try await RolePermission(role: role, permission: permission, isAllowed: isAllowed).save(on: database)
    }

    private func seedDevice(on database: any Database) async throws -> IoTDevice {
        if let existing = try await IoTDevice.query(on: database)
            .filter(\.$hardwareIdentifier == Self.seedHardwareIdentifier)
            .first()
        {
            existing.name = "Development Reservoir Controller"
            existing.locationLabel = "Local Reservoir"
            existing.credentialHash = try Bcrypt.hash(Self.seedCredential)
            existing.credentialPrefix = String(Self.seedCredential.prefix(12))
            existing.isActive = true
            try await existing.save(on: database)
            return existing
        }

        let device = try IoTDevice(
            name: "Development Reservoir Controller",
            hardwareIdentifier: Self.seedHardwareIdentifier,
            locationLabel: "Local Reservoir",
            credentialHash: Bcrypt.hash(Self.seedCredential),
            credentialPrefix: String(Self.seedCredential.prefix(12)),
            isActive: true
        )
        try await device.save(on: database)
        return device
    }

    private func seedReadings(for device: IoTDevice, on database: any Database) async throws {
        let deviceID = try device.requireID()
        let now = Date()
        var samples: [(String, Double, TimeInterval)] = []
        let hoursPerDay = [0.25, 6.0, 12.0, 18.0]

        for day in 0..<30 {
            for hour in hoursPerDay {
                let ageInHours = Double(day * 24) + hour
                let dailyWave = sin((Double(day) / 30.0) * .pi * 2.0)
                let hourlyWave = cos((hour / 24.0) * .pi * 2.0)
                let offset = -60 * 60 * ageInHours

                samples.append(("ph", 6.22 + dailyWave * 0.12 + hourlyWave * 0.06, offset))
                samples.append(("ec", 1.46 + dailyWave * 0.16 - hourlyWave * 0.05, offset + 60))
                samples.append(("waterTemperature", 21.4 + dailyWave * 0.8 + hourlyWave * 0.35, offset + 120))
                samples.append(("waterLevel", 86.0 - Double(day) * 0.18 + hourlyWave * 1.2, offset + 180))
            }
        }

        samples.append(("ph", 6.12, -60 * 10))
        samples.append(("ec", 1.42, -60 * 9))
        samples.append(("waterTemperature", 21.8, -60 * 8))
        samples.append(("waterLevel", 82.0, -60 * 7))

        for sample in samples {
            let reading = TelemetryReading(
                deviceID: deviceID,
                metricKind: sample.0,
                value: sample.1,
                recordedAt: now.addingTimeInterval(sample.2)
            )
            try await reading.save(on: database)
        }
    }

    private static let seedHardwareIdentifier = "living-root-dev-001"
    private static let seedCredential = "lrdev_seed_reservoir_local"
    private static let seedAdminUsername = "admin"
    private static let seedAdminEmail = "admin@livingroot.local"
    private static let seedAdminPassword = "living-root-admin"
}
