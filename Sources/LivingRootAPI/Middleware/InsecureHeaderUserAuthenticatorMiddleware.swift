import Foundation
import Vapor

extension HTTPHeaders.Name {
    static let xUserID = HTTPHeaders.Name("x-user-id")
}

struct InsecureHeaderUserAuthenticatorMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(AppUser.self) == nil else {
            return try await next.respond(to: req)
        }

        guard allowHeaderAuth(req: req) else {
            return try await next.respond(to: req)
        }

        guard let userIDHeader = req.headers.first(name: .xUserID) else {
            return try await next.respond(to: req)
        }

        guard let userID = UUID(uuidString: userIDHeader) else {
            throw Abort(.unauthorized, reason: "Invalid x-user-id header.")
        }

        guard let user = try await AppUser.query(on: req.db)
            .filter(\.$id, .equal, userID)
            .filter(\.$isActive, .equal, true)
            .first()
        else {
            throw Abort(.unauthorized, reason: "User is not active or does not exist.")
        }

        req.auth.login(user)
        return try await next.respond(to: req)
    }

    private func allowHeaderAuth(req: Request) -> Bool {
        req.application.environment == .testing
            || Environment.get("ALLOW_INSECURE_HEADER_AUTH")?.lowercased() == "true"
    }
}
