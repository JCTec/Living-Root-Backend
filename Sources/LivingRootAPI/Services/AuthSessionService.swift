import Foundation
import Vapor

enum AuthSessionService {
    static let userIDKey = "auth_user_id"
    static let deviceSessionKey = "auth_device_session_key"
    static let intendedPathKey = "auth_intended_path"

    static func setAuthenticatedSession(req: Request, userID: UUID, deviceSessionKey: String) {
        req.session.data[userIDKey] = userID.uuidString
        req.session.data[self.deviceSessionKey] = deviceSessionKey
    }

    static func clearAuthenticatedSession(req: Request) {
        req.session.data[userIDKey] = nil
        req.session.data[deviceSessionKey] = nil
        req.session.data[intendedPathKey] = nil
    }

    static func currentUserID(from req: Request) -> UUID? {
        guard let raw = req.session.data[userIDKey] else { return nil }
        return UUID(uuidString: raw)
    }

    static func currentDeviceSessionKey(from req: Request) -> String? {
        req.session.data[deviceSessionKey]
    }

    static func setIntendedPath(req: Request, path: String) {
        req.session.data[intendedPathKey] = path
    }

    static func currentIntendedPath(from req: Request) -> String? {
        req.session.data[intendedPathKey]
    }

    static func consumeIntendedPath(req: Request) -> String? {
        let value = req.session.data[intendedPathKey]
        req.session.data[intendedPathKey] = nil
        return value
    }
}
