import Fluent
import Foundation
import Vapor

struct AuthController: RouteCollection {
    func boot(routes: any RoutesBuilder) throws {
        let apiAuth = routes.grouped("api", "auth")
        apiAuth.post("login", use: loginAPI)

        let accessProtected = apiAuth.grouped(
            AccessTokenAuthenticatorMiddleware(),
            InsecureHeaderUserAuthenticatorMiddleware(),
            PrincipalGuardMiddleware<AppUser>(reason: "Access token authentication required.")
        )
        accessProtected.get("me", use: currentUser)
        accessProtected.get("sessions", use: listSessions)
        accessProtected.post("sessions", ":tokenID", "revoke", use: revokeSession)

        let refreshProtected = apiAuth.grouped(
            RefreshTokenAuthenticatorMiddleware(),
            PrincipalGuardMiddleware<AppUser>(reason: "Authentication required.")
        )
        refreshProtected.post("refresh", use: refreshTokenPair)
        refreshProtected.post("logout", use: logoutAPI)
    }

    @Sendable
    func loginAPI(req: Request) async throws -> AuthLoginResponse {
        let payload = try req.content.decode(AuthLoginRequest.self)
        let principal = try await validateAndAuthenticate(
            identifier: payload.identifierValue,
            password: payload.password,
            req: req
        )

        let deviceSessionKey = payload.deviceSessionKey?.nilIfBlank
            ?? AuthSessionService.currentDeviceSessionKey(from: req)
            ?? UUID().uuidString.lowercased()

        let tokenPair = try await req.db.transaction { database in
            try await AuthTokenService.issueTokenPair(
                userID: principal.userID,
                rememberMe: payload.rememberMe ?? false,
                deviceSessionKey: deviceSessionKey,
                userAgent: req.headers.first(name: .userAgent),
                ipAddress: req.remoteAddress?.description,
                on: database
            )
        }

        AuthSessionService.setAuthenticatedSession(req: req, userID: principal.userID, deviceSessionKey: deviceSessionKey)

        return AuthLoginResponse(
            accessToken: tokenPair.accessToken,
            refreshToken: tokenPair.refreshToken,
            expires: tokenPair.expires,
            refreshExpires: tokenPair.refreshExpires,
            user: UserContextResponse(user: principal.user)
        )
    }

    @Sendable
    func refreshTokenPair(req: Request) async throws -> AuthTokenPairResponse {
        let payload = try req.content.decode(AuthRefreshRequest.self)
        let currentToken = try req.requireCurrentAuthToken()
        let currentUser = try req.requireCurrentUser()
        let currentUserID = try currentUser.requireID()
        let refreshToken = payload.refreshToken.trimmed

        guard refreshToken.isEmpty == false,
              AuthTokenService.hashToken(refreshToken) == currentToken.refreshTokenHash
        else {
            throw Abort(.unauthorized, reason: "Invalid refresh token.")
        }

        let rememberMe = currentToken.refreshExpiresAt.timeIntervalSince(Date()) > (7 * 24 * 60 * 60)
        let tokenPair = try await req.db.transaction { database in
            currentToken.refreshed = true
            currentToken.refreshedAt = Date()
            try await currentToken.update(on: database)

            return try await AuthTokenService.issueTokenPair(
                userID: currentUserID,
                rememberMe: rememberMe,
                deviceSessionKey: currentToken.deviceSessionKey,
                userAgent: req.headers.first(name: .userAgent),
                ipAddress: req.remoteAddress?.description,
                on: database
            )
        }

        AuthSessionService.setAuthenticatedSession(
            req: req,
            userID: currentUserID,
            deviceSessionKey: currentToken.deviceSessionKey ?? UUID().uuidString.lowercased()
        )

        return tokenPair
    }

    @Sendable
    func logoutAPI(req: Request) async throws -> AuthLogoutResponse {
        let user = try req.requireCurrentUser()
        let currentToken = req.currentAuthToken()

        try await revokeTokens(
            for: try user.requireID(),
            tokenID: currentToken?.id,
            deviceSessionKey: currentToken?.deviceSessionKey ?? AuthSessionService.currentDeviceSessionKey(from: req),
            on: req.db
        )

        AuthSessionService.clearAuthenticatedSession(req: req)
        return AuthLogoutResponse(success: true)
    }

    @Sendable
    func currentUser(req: Request) async throws -> UserContextResponse {
        UserContextResponse(user: try req.requireCurrentUser())
    }

    @Sendable
    func listSessions(req: Request) async throws -> [AuthSessionInfoResponse] {
        let user = try req.requireCurrentUser()
        let currentTokenID = req.currentAuthToken()?.id
        let tokens = try await AppAuthToken.query(on: req.db)
            .filter(\.$user.$id, .equal, try user.requireID())
            .sort(\.$createdAt, .descending)
            .limit(100)
            .all()

        return tokens.compactMap { token in
            guard let tokenID = token.id else { return nil }
            return AuthSessionInfoResponse(
                id: tokenID,
                current: currentTokenID == tokenID,
                refreshed: token.refreshed,
                revoked: token.revoked,
                accessExpiresAt: token.accessExpiresAt,
                refreshExpiresAt: token.refreshExpiresAt,
                createdAt: token.createdAt,
                userAgent: token.userAgent,
                ipAddress: token.ipAddress
            )
        }
    }

    @Sendable
    func revokeSession(req: Request) async throws -> AuthLogoutResponse {
        let user = try req.requireCurrentUser()
        let userID = try user.requireID()

        guard let tokenIDRaw = req.parameters.get("tokenID"),
              let tokenID = UUID(uuidString: tokenIDRaw)
        else {
            throw Abort(.badRequest, reason: "Invalid token session id.")
        }

        guard let target = try await AppAuthToken.query(on: req.db)
            .filter(\.$id, .equal, tokenID)
            .filter(\.$user.$id, .equal, userID)
            .first()
        else {
            throw Abort(.notFound, reason: "Session token not found.")
        }

        target.revoked = true
        target.refreshed = true
        target.revokedAt = Date()
        target.refreshedAt = target.refreshedAt ?? Date()
        try await target.update(on: req.db)

        return AuthLogoutResponse(success: true)
    }

    private func validateAndAuthenticate(identifier rawIdentifier: String, password rawPassword: String, req: Request) async throws -> AuthPrincipal {
        let identifier = rawIdentifier.trimmed.lowercased()
        guard identifier.isEmpty == false else {
            throw Abort(.badRequest, reason: "Username or email is required.")
        }
        guard rawPassword.trimmed.isEmpty == false else {
            throw Abort(.badRequest, reason: "Password is required.")
        }

        var user = try await AppUser.query(on: req.db)
            .filter(\.$username, .equal, identifier)
            .first()
        if user == nil {
            user = try await AppUser.query(on: req.db)
                .filter(\.$email, .equal, identifier)
                .first()
        }

        guard let user,
              user.isActive,
              try Bcrypt.verify(rawPassword, created: user.passwordHash)
        else {
            throw Abort(.unauthorized, reason: "Invalid credentials.")
        }

        return AuthPrincipal(user: user, userID: try user.requireID())
    }

    private func revokeTokens(
        for userID: UUID,
        tokenID: UUID?,
        deviceSessionKey: String?,
        on database: any Database
    ) async throws {
        var targetTokenIDs: Set<UUID> = []
        if let tokenID {
            targetTokenIDs.insert(tokenID)
        }

        if let deviceSessionKey, deviceSessionKey.isEmpty == false {
            let tokens = try await AppAuthToken.query(on: database)
                .filter(\.$user.$id, .equal, userID)
                .filter(\.$deviceSessionKey, .equal, deviceSessionKey)
                .all()
                .compactMap(\.id)
            targetTokenIDs.formUnion(tokens)
        }

        let now = Date()
        for tokenID in targetTokenIDs {
            guard let token = try await AppAuthToken.find(tokenID, on: database) else { continue }
            token.revoked = true
            token.refreshed = true
            token.revokedAt = now
            token.refreshedAt = token.refreshedAt ?? now
            try await token.update(on: database)
        }
    }
}

private struct AuthPrincipal {
    let user: AppUser
    let userID: UUID
}

struct AuthLoginRequest: Content {
    let username: String?
    let email: String?
    let password: String
    let rememberMe: Bool?
    let deviceSessionKey: String?

    var identifierValue: String {
        username?.nilIfBlank ?? email?.nilIfBlank ?? ""
    }
}

struct AuthRefreshRequest: Content {
    let refreshToken: String
}

struct AuthTokenPairResponse: Content {
    let accessToken: String
    let refreshToken: String
    let expires: Date
    let refreshExpires: Date
}

struct AuthLoginResponse: Content {
    let accessToken: String
    let refreshToken: String
    let expires: Date
    let refreshExpires: Date
    let user: UserContextResponse
}

struct AuthLogoutResponse: Content {
    let success: Bool
}

struct AuthSessionInfoResponse: Content {
    let id: UUID
    let current: Bool
    let refreshed: Bool
    let revoked: Bool
    let accessExpiresAt: Date
    let refreshExpiresAt: Date
    let createdAt: Date?
    let userAgent: String?
    let ipAddress: String?
}

struct UserContextResponse: Content {
    let id: UUID?
    let name: String
    let username: String
    let email: String
    let role: String
    let isActive: Bool

    init(user: AppUser) {
        self.id = user.id
        self.name = user.name
        self.username = user.username
        self.email = user.email
        self.role = user.role
        self.isActive = user.isActive
    }
}
