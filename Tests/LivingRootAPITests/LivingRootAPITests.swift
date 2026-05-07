@testable import LivingRootAPI
import Fluent
import Testing
import Vapor
import VaporTesting

@Suite("Living Root API tests", .serialized)
struct LivingRootAPITests {
    private struct WebSession {
        let cookie: HTTPCookies.Value
        let csrfToken: String
    }

    private func withApp(_ test: (Application) async throws -> Void) async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await app.autoMigrate()
            try await test(app)
            try await app.autoRevert()
        } catch {
            try? await app.autoRevert()
            try await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }

    private func seedPermissions(on database: any Database) async throws {
        for permission in PermissionKey.allCases {
            try await RolePermission(role: .admin, permission: permission, isAllowed: true).save(on: database)
            try await RolePermission(
                role: .operatorUser,
                permission: permission,
                isAllowed: permission == .telemetryRead || permission == .alertsRead
            ).save(on: database)
        }
    }

    @discardableResult
    private func seedUser(
        username: String = "admin",
        email: String = "admin@livingroot.local",
        password: String = "living-root-admin",
        role: UserRole = .admin,
        isActive: Bool = true,
        on database: any Database
    ) async throws -> AppUser {
        let user = try AppUser(
            name: "Living Root Admin",
            username: username,
            email: email,
            passwordHash: Bcrypt.hash(password),
            role: role,
            isActive: isActive
        )
        try await user.save(on: database)
        return user
    }

    private func seedAdminAccess(on database: any Database) async throws {
        try await seedPermissions(on: database)
        try await seedUser(on: database)
    }

    private func extractCSRFToken(from body: String) throws -> String {
        let marker = #"name="csrfToken" value=""#
        guard let markerRange = body.range(of: marker) else {
            throw Abort(.internalServerError, reason: "Expected CSRF token field.")
        }
        let remainder = body[markerRange.upperBound...]
        guard let end = remainder.firstIndex(of: "\"") else {
            throw Abort(.internalServerError, reason: "Expected CSRF token value.")
        }
        return String(remainder[..<end])
    }

    private func loginCookie(app: Application, username: String = "admin", password: String = "living-root-admin") async throws -> WebSession {
        var cookie: HTTPCookies.Value?
        var csrfToken = ""

        try await app.testing().test(.GET, "admin/login", afterResponse: { res async throws in
            #expect(res.status == .ok)
            cookie = res.headers.setCookie?["living_root_session"]
            csrfToken = try extractCSRFToken(from: res.body.string)
        })

        guard let loginCookie = cookie else {
            throw Abort(.internalServerError, reason: "Expected login session cookie.")
        }

        try await app.testing().test(.POST, "admin/login", beforeRequest: { req in
            req.headers.cookie = ["living_root_session": loginCookie]
            try req.content.encode([
                "username": username,
                "password": password,
                "csrfToken": csrfToken
            ], as: .urlEncodedForm)
        }, afterResponse: { res async in
            #expect(res.status == .seeOther)
            #expect(res.headers.first(name: .location) == "/admin/dashboard")
            cookie = res.headers.setCookie?["living_root_session"] ?? loginCookie
        })

        guard let cookie else {
            throw Abort(.internalServerError, reason: "Expected login session cookie.")
        }
        return WebSession(cookie: cookie, csrfToken: csrfToken)
    }

    @Test("Root redirects to admin dashboard")
    func rootRedirectsToAdminDashboard() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "", afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/admin/dashboard")
            })
        }
    }

    @Test("Admin dashboard renders monitoring values")
    func adminDashboardRendersMonitoringValues() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)
            let webSession = try await loginCookie(app: app)
            let device = IoTDevice(
                name: "Reservoir Controller",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Reservoir A",
                credentialHash: try Bcrypt.hash("secret"),
                credentialPrefix: "lrdev_secret",
                isActive: true
            )
            try await device.save(on: app.db)
            let deviceID = try device.requireID()

            try await TelemetryReading(deviceID: deviceID, metricKind: "ph", value: 6.38, recordedAt: Date()).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "ec", value: 1.89, recordedAt: Date()).save(on: app.db)

            try await app.testing().test(.GET, "admin/dashboard", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("Living Root dashboard"))
                #expect(body.contains("6.38"))
                #expect(body.contains("1.89"))
                #expect(body.contains("Configure Device") == false)
                #expect(body.contains("View Dashboard") == false)
            })
        }
    }

    @Test("Admin dashboard range controls render active range and all metric charts")
    func adminDashboardRangeControlsRenderActiveRangeAndCharts() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)
            let webSession = try await loginCookie(app: app)
            let device = IoTDevice(
                name: "Reservoir Controller",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Reservoir A",
                credentialHash: try Bcrypt.hash("secret"),
                credentialPrefix: "lrdev_secret",
                isActive: true
            )
            try await device.save(on: app.db)
            let deviceID = try device.requireID()

            try await TelemetryReading(deviceID: deviceID, metricKind: "ph", value: 6.31, recordedAt: Date().addingTimeInterval(-60 * 60 * 24 * 2)).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "ec", value: 1.61, recordedAt: Date().addingTimeInterval(-60 * 60 * 24 * 2)).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "waterTemperature", value: 22.2, recordedAt: Date().addingTimeInterval(-60 * 60 * 24 * 2)).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "waterLevel", value: 81.0, recordedAt: Date().addingTimeInterval(-60 * 60 * 24 * 2)).save(on: app.db)

            try await app.testing().test(.GET, "admin/dashboard?range=7d", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("Showing readings from the last 7 days."))
                #expect(body.contains("href=\"/admin/dashboard?range=7d\">7d</a>"))
                #expect(body.contains("Water temperature"))
                #expect(body.contains("Water level"))
                #expect(body.contains("pH trend for 7 days"))
                #expect(body.contains("EC trend for 7 days"))
                #expect(body.contains("Water temperature trend for 7 days"))
                #expect(body.contains("Water level trend for 7 days"))
            })
        }
    }

    @Test("Favicon route returns no content")
    func faviconReturnsNoContent() async throws {
        try await withApp { app in
            try await app.testing().test(.GET, "favicon.ico", afterResponse: { res async in
                #expect(res.status == .noContent)
            })
        }
    }

    @Test("Admin routes use session middleware redirects and login logout")
    func adminRoutesUseSessionMiddlewareRedirectsAndLoginLogout() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)

            try await app.testing().test(.GET, "admin/dashboard", afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location)?.hasPrefix("/admin/login?next=") == true)
            })

            try await app.testing().test(.GET, "admin/login", afterResponse: { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("Sign in"))
            })

            try await app.testing().test(.POST, "admin/login", beforeRequest: { req in
                try req.content.encode([
                    "username": "admin",
                    "password": "wrong-password",
                    "csrfToken": "missing-session-token"
                ], as: .urlEncodedForm)
            }, afterResponse: { res async in
                #expect(res.status == .forbidden)
            })

            let webSession = try await loginCookie(app: app)

            try await app.testing().test(.GET, "admin/login", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/admin/dashboard")
            })

            try await app.testing().test(.GET, "admin/dashboard", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async in
                #expect(res.status == .ok)
            })

            try await app.testing().test(.POST, "admin/logout", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
                try req.content.encode(["csrfToken": webSession.csrfToken], as: .urlEncodedForm)
            }, afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/admin/login")
            })

            try await app.testing().test(.GET, "admin/dashboard", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location)?.hasPrefix("/admin/login?next=") == true)
            })
        }
    }

    @Test("Admin permission middleware rejects authenticated users without console access")
    func adminPermissionMiddlewareRejectsUsersWithoutConsoleAccess() async throws {
        try await withApp { app in
            try await seedPermissions(on: app.db)
            try await seedUser(
                username: "operator",
                email: "operator@livingroot.local",
                password: "operator-password",
                role: .operatorUser,
                on: app.db
            )

            var cookie: HTTPCookies.Value?
            var csrfToken = ""
            try await app.testing().test(.GET, "admin/login", afterResponse: { res async throws in
                #expect(res.status == .ok)
                cookie = res.headers.setCookie?["living_root_session"]
                csrfToken = try extractCSRFToken(from: res.body.string)
            })

            guard let cookie else {
                throw Abort(.internalServerError, reason: "Expected login cookie.")
            }

            try await app.testing().test(.POST, "admin/login", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": cookie]
                try req.content.encode([
                    "username": "operator",
                    "password": "operator-password",
                    "csrfToken": csrfToken
                ], as: .urlEncodedForm)
            }, afterResponse: { res async in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/admin/login")
            })
        }
    }

    @Test("API auth supports access refresh logout and token revocation")
    func apiAuthSupportsTokenLifecycle() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)

            try await app.testing().test(.GET, "api/auth/me", afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            var accessToken = ""
            var refreshToken = ""
            try await app.testing().test(.POST, "api/auth/login", beforeRequest: { req in
                try req.content.encode([
                    "username": "admin",
                    "password": "living-root-admin"
                ])
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let login = try res.content.decode(AuthLoginResponse.self)
                accessToken = login.accessToken
                refreshToken = login.refreshToken
                #expect(login.user.username == "admin")
            })

            try await app.testing().test(.GET, "api/auth/me", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: accessToken)
            }, afterResponse: { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("admin"))
            })

            var rotatedAccessToken = ""
            var rotatedRefreshToken = ""
            try await app.testing().test(.POST, "api/auth/refresh", beforeRequest: { req in
                try req.content.encode(["refreshToken": refreshToken])
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let pair = try res.content.decode(AuthTokenPairResponse.self)
                rotatedAccessToken = pair.accessToken
                rotatedRefreshToken = pair.refreshToken
                #expect(rotatedAccessToken.isEmpty == false)
                #expect(rotatedRefreshToken.isEmpty == false)
            })

            try await app.testing().test(.GET, "api/auth/me", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: accessToken)
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            try await app.testing().test(.POST, "api/auth/refresh", beforeRequest: { req in
                try req.content.encode(["refreshToken": refreshToken])
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            try await app.testing().test(.POST, "api/auth/logout", beforeRequest: { req in
                try req.content.encode(["refreshToken": rotatedRefreshToken])
            }, afterResponse: { res async in
                #expect(res.status == .ok)
            })

            try await app.testing().test(.GET, "api/auth/me", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: rotatedAccessToken)
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })
        }
    }

    @Test("Development header auth is explicit and testing scoped")
    func developmentHeaderAuthIsExplicitAndTestingScoped() async throws {
        try await withApp { app in
            try await seedPermissions(on: app.db)
            let user = try await seedUser(on: app.db)
            let userID = try user.requireID()

            try await app.testing().test(.GET, "api/auth/me", beforeRequest: { req in
                req.headers.add(name: .xUserID, value: userID.uuidString)
            }, afterResponse: { res async in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("admin"))
            })
        }
    }

    @Test("Admin console creates an IoT device credential record")
    func adminCreatesDevice() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)
            let webSession = try await loginCookie(app: app)
            try await app.testing().test(.POST, "admin/devices", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
                try req.content.encode([
                    "name": "Reservoir Controller",
                    "hardwareIdentifier": "pi-main-001",
                    "locationLabel": "Reservoir A",
                    "csrfToken": webSession.csrfToken
                ], as: .urlEncodedForm)
            }, afterResponse: { res async throws in
                #expect(res.status == .seeOther)
                #expect(res.headers.first(name: .location) == "/admin/devices")

                let devices = try await IoTDevice.query(on: app.db).all()
                #expect(devices.count == 1)
                #expect(devices.first?.name == "Reservoir Controller")
                #expect(devices.first?.hardwareIdentifier == "pi-main-001")
                #expect(devices.first?.locationLabel == "Reservoir A")
                #expect(devices.first?.credentialHash.isEmpty == false)
                #expect(devices.first?.credentialPrefix.hasPrefix("lrdev_") == true)
            })
        }
    }

    @Test("Admin devices renders shared stable navigation")
    func adminDevicesRendersSharedStableNavigation() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)
            let webSession = try await loginCookie(app: app)
            try await app.testing().test(.GET, "admin/devices", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
            }, afterResponse: { res async in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("Dashboard"))
                #expect(body.contains("Devices"))
                #expect(body.contains("Telemetry"))
                #expect(body.contains("Alerts"))
                #expect(body.contains("Configure Device") == false)
                #expect(body.contains("View Dashboard") == false)
            })
        }
    }

    @Test("Admin console rotates credential for an existing hardware identifier")
    func adminRotatesCredentialForExistingHardwareIdentifier() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)
            let webSession = try await loginCookie(app: app)
            let existing = IoTDevice(
                name: "Old Device",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Old Reservoir",
                credentialHash: try Bcrypt.hash("old-secret"),
                credentialPrefix: "old-secret",
                isActive: true
            )
            try await existing.save(on: app.db)

            try await app.testing().test(.POST, "admin/devices", beforeRequest: { req in
                req.headers.cookie = ["living_root_session": webSession.cookie]
                try req.content.encode([
                    "name": "Updated Device",
                    "hardwareIdentifier": "pi-main-001",
                    "locationLabel": "Updated Reservoir",
                    "csrfToken": webSession.csrfToken
                ], as: .urlEncodedForm)
            }, afterResponse: { res async throws in
                #expect(res.status == .seeOther)

                let devices = try await IoTDevice.query(on: app.db).all()
                #expect(devices.count == 1)
                #expect(devices.first?.name == "Updated Device")
                #expect(devices.first?.locationLabel == "Updated Reservoir")
                #expect(devices.first?.credentialPrefix != "old-secret")
            })
        }
    }

    @Test("IoT telemetry endpoint stores authenticated device readings")
    func iotTelemetryEndpointStoresAuthenticatedReadings() async throws {
        try await withApp { app in
            let device = IoTDevice(
                name: "Reservoir Controller",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Reservoir A",
                credentialHash: try Bcrypt.hash("device-secret"),
                credentialPrefix: "device-secre",
                isActive: true
            )
            try await device.save(on: app.db)

            var accessToken = ""
            var refreshToken = ""
            try await app.testing().test(.POST, "api/iot/auth/token", beforeRequest: { req in
                try req.content.encode([
                    "hardwareIdentifier": "pi-main-001",
                    "credential": "device-secret",
                    "deviceSessionKey": "test-device-session"
                ])
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let response = try res.content.decode(TestDeviceAuthResponse.self)
                accessToken = response.accessToken
                refreshToken = response.refreshToken
                #expect(accessToken.isEmpty == false)
                #expect(refreshToken.isEmpty == false)
                #expect(response.device.hardwareIdentifier == "pi-main-001")
            })

            try await app.testing().test(.POST, "api/iot/telemetry", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: accessToken)
                try req.content.encode(TestTelemetryPayload(
                    hardwareIdentifier: "pi-main-001",
                    ph: 6.44,
                    ec: 1.72,
                    waterTemperature: 22.4,
                    waterLevel: 79.0
                ))
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                #expect(res.body.string.contains("\"status\":\"accepted\""))
                #expect(res.body.string.contains("\"storedReadings\":4"))

                let readings = try await TelemetryReading.query(on: app.db).all()
                #expect(readings.count == 4)
                #expect(readings.contains { $0.metricKind == "ph" && $0.value == 6.44 })
                #expect(readings.contains { $0.metricKind == "ec" && $0.value == 1.72 })
            })

            var rotatedAccessToken = ""
            var rotatedRefreshToken = ""
            try await app.testing().test(.POST, "api/iot/auth/refresh", beforeRequest: { req in
                try req.content.encode(["refreshToken": refreshToken])
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                let response = try res.content.decode(AuthTokenPairResponse.self)
                rotatedAccessToken = response.accessToken
                rotatedRefreshToken = response.refreshToken
                #expect(rotatedAccessToken.isEmpty == false)
                #expect(rotatedRefreshToken.isEmpty == false)
            })

            try await app.testing().test(.POST, "api/iot/telemetry", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: accessToken)
                try req.content.encode(TestTelemetryPayload(
                    hardwareIdentifier: "pi-main-001",
                    ph: 6.45,
                    ec: nil,
                    waterTemperature: nil,
                    waterLevel: nil
                ))
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            try await app.testing().test(.POST, "api/iot/auth/logout", beforeRequest: { req in
                try req.content.encode(["refreshToken": rotatedRefreshToken])
            }, afterResponse: { res async in
                #expect(res.status == .ok)
            })

            try await app.testing().test(.POST, "api/iot/telemetry", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: rotatedAccessToken)
                try req.content.encode(TestTelemetryPayload(
                    hardwareIdentifier: "pi-main-001",
                    ph: 6.46,
                    ec: nil,
                    waterTemperature: nil,
                    waterLevel: nil
                ))
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })
        }
    }

    @Test("IoT token and telemetry endpoints reject invalid credentials")
    func iotTelemetryEndpointRejectsInvalidCredential() async throws {
        try await withApp { app in
            let device = IoTDevice(
                name: "Reservoir Controller",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Reservoir A",
                credentialHash: try Bcrypt.hash("device-secret"),
                credentialPrefix: "device-secre",
                isActive: true
            )
            try await device.save(on: app.db)

            try await app.testing().test(.POST, "api/iot/auth/token", beforeRequest: { req in
                try req.content.encode([
                    "hardwareIdentifier": "pi-main-001",
                    "credential": "wrong-secret"
                ])
            }, afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            try await app.testing().test(.POST, "api/iot/telemetry", beforeRequest: { req in
                try req.content.encode(TestTelemetryPayload(
                    hardwareIdentifier: "pi-main-001",
                    ph: 6.44,
                    ec: nil,
                    waterTemperature: nil,
                    waterLevel: nil
                ))
            }, afterResponse: { res async throws in
                #expect(res.status == .unauthorized)
                let readings = try await TelemetryReading.query(on: app.db).all()
                #expect(readings.isEmpty)
            })
        }
    }

    @Test("Mobile telemetry endpoints require token and return latest and ranged data")
    func mobileTelemetryEndpointsReturnLatestAndRangedData() async throws {
        try await withApp { app in
            try await seedAdminAccess(on: app.db)

            let device = IoTDevice(
                name: "Reservoir Controller",
                hardwareIdentifier: "pi-main-001",
                locationLabel: "Reservoir A",
                credentialHash: try Bcrypt.hash("device-secret"),
                credentialPrefix: "device-secre",
                isActive: true
            )
            try await device.save(on: app.db)
            let deviceID = try device.requireID()

            try await TelemetryReading(deviceID: deviceID, metricKind: "ph", value: 6.21, recordedAt: Date().addingTimeInterval(-120)).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "ec", value: 1.55, recordedAt: Date().addingTimeInterval(-60)).save(on: app.db)
            try await TelemetryReading(deviceID: deviceID, metricKind: "ph", value: 6.99, recordedAt: Date().addingTimeInterval(-60 * 60 * 24 * 40)).save(on: app.db)

            try await app.testing().test(.GET, "api/mobile/telemetry/latest", afterResponse: { res async in
                #expect(res.status == .unauthorized)
            })

            var mobileAccessToken = ""
            try await app.testing().test(.POST, "api/auth/login", beforeRequest: { req in
                try req.content.encode([
                    "username": "admin",
                    "password": "living-root-admin"
                ])
            }, afterResponse: { res async throws in
                #expect(res.status == .ok)
                mobileAccessToken = try res.content.decode(AuthLoginResponse.self).accessToken
                #expect(mobileAccessToken.isEmpty == false)
            })

            try await app.testing().test(.GET, "api/mobile/telemetry/latest", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: mobileAccessToken)
            }, afterResponse: { res async in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("Reservoir Controller"))
                #expect(body.contains("\"ph\""))
                #expect(body.contains("6.21"))
            })

            try await app.testing().test(.GET, "api/mobile/telemetry?range=30d&hardwareIdentifier=pi-main-001", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: mobileAccessToken)
            }, afterResponse: { res async in
                #expect(res.status == .ok)
                let body = res.body.string
                #expect(body.contains("\"range\":\"30d\""))
                #expect(body.contains("6.21"))
                #expect(body.contains("1.55"))
                #expect(body.contains("6.99") == false)
            })

            try await app.testing().test(.GET, "api/mobile/telemetry?range=bad&hardwareIdentifier=pi-main-001", beforeRequest: { req in
                req.headers.bearerAuthorization = BearerAuthorization(token: mobileAccessToken)
            }, afterResponse: { res async in
                #expect(res.status == .badRequest)
                #expect(res.body.string.contains("range must be one of"))
            })
        }
    }
}

private struct TestTelemetryPayload: Content {
    let hardwareIdentifier: String
    let ph: Double?
    let ec: Double?
    let waterTemperature: Double?
    let waterLevel: Double?
}

private struct TestDeviceAuthResponse: Content {
    let accessToken: String
    let refreshToken: String
    let expires: Date
    let refreshExpires: Date
    let device: TestDeviceSummary
}

private struct TestDeviceSummary: Content {
    let id: UUID?
    let name: String
    let hardwareIdentifier: String?
    let locationLabel: String?
}
