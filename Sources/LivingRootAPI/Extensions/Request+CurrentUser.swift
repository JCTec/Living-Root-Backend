import Vapor

extension Request {
    func requireCurrentUser() throws -> AppUser {
        guard let user = auth.get(AppUser.self) else {
            throw Abort(.unauthorized, reason: "Authenticated user context is missing.")
        }
        return user
    }

    func currentAuthToken() -> AppAuthToken? {
        auth.get(AppAuthToken.self)
    }

    func requireCurrentAuthToken() throws -> AppAuthToken {
        guard let token = currentAuthToken() else {
            throw Abort(.unauthorized, reason: "Authenticated token context is missing.")
        }
        return token
    }
}
