import Vapor

struct RedirectIfAuthenticatedMiddleware: AsyncMiddleware {
    let redirectPath: String

    init(redirectPath: String = "/admin/dashboard") {
        self.redirectPath = redirectPath
    }

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(AppUser.self) == nil else {
            return req.redirect(to: redirectPath)
        }
        return try await next.respond(to: req)
    }
}
