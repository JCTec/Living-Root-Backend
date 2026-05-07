import Vapor

struct CSRFMiddleware: AsyncMiddleware {
    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.method == .POST || req.method == .PUT || req.method == .PATCH || req.method == .DELETE else {
            return try await next.respond(to: req)
        }

        let form = try req.content.decode(CSRFForm.self)
        try CSRFTokenService.validate(req: req, submittedToken: form.csrfToken)
        return try await next.respond(to: req)
    }
}

private struct CSRFForm: Content {
    let csrfToken: String?
}
