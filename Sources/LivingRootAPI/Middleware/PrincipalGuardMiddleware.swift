import Vapor

struct PrincipalGuardMiddleware<Principal: Authenticatable>: AsyncMiddleware {
    private let reason: String

    init(reason: String = "Authentication required.") {
        self.reason = reason
    }

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(Principal.self) != nil else {
            throw Abort(.unauthorized, reason: reason)
        }
        return try await next.respond(to: req)
    }
}
