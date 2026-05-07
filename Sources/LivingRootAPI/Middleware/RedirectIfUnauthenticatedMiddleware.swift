import Foundation
import Vapor

struct RedirectIfUnauthenticatedMiddleware: AsyncMiddleware {
    let loginPath: String

    init(loginPath: String = "/admin/login") {
        self.loginPath = loginPath
    }

    func respond(to req: Request, chainingTo next: any AsyncResponder) async throws -> Response {
        guard req.auth.get(AppUser.self) != nil else {
            let destination = intendedDestination(req: req)
            AuthSessionService.setIntendedPath(req: req, path: destination)
            let encoded = destination.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "/"
            return req.redirect(to: "\(loginPath)?next=\(encoded)")
        }

        return try await next.respond(to: req)
    }

    private func intendedDestination(req: Request) -> String {
        let path = req.url.path.isEmpty ? "/" : req.url.path
        guard let query = req.url.query, query.isEmpty == false else {
            return path
        }
        return "\(path)?\(query)"
    }
}
