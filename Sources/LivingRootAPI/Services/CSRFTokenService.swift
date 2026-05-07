import Vapor

enum CSRFTokenService {
    static let fieldName = "csrfToken"
    private static let sessionKey = "csrf_token"

    static func token(for req: Request) -> String {
        if let existing = req.session.data[sessionKey], existing.isEmpty == false {
            return existing
        }

        let token = AuthTokenService.randomToken(byteCount: 32)
        req.session.data[sessionKey] = token
        return token
    }

    static func validate(req: Request, submittedToken: String?) throws {
        guard let expected = req.session.data[sessionKey], expected.isEmpty == false else {
            throw Abort(.forbidden, reason: "CSRF token is missing from the session.")
        }

        guard submittedToken == expected else {
            throw Abort(.forbidden, reason: "CSRF token is invalid.")
        }
    }
}
