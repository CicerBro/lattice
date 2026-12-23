import Foundation
import MatrixRustSDK

// Only for client endpoints unavailable through the pinned Swift bindings.
// Never follow a redirect with account credentials or authentication payloads.
final class MatrixTransport: NSObject, URLSessionTaskDelegate {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config, delegate: MatrixTransport(), delegateQueue: nil)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

extension Account {
    enum ClientVersion: String { case v1, v3 }

    func matrixRequest(_ path: [String], version: ClientVersion = .v3, method: String = "GET", query: [URLQueryItem] = [],
                       body: Data? = nil) async throws -> (data: Data, status: Int) {
        let session = try client.session()
        guard session.userId == credentials.user, session.deviceId == credentials.device,
              session.homeserverUrl == credentials.server,
              let base = URL(string: try serverURL(credentials.server)) else { throw Problem.invalidServer }
        var url = base.appending(path: "_matrix/client/\(version.rawValue)", directoryHint: .isDirectory)
        for part in path {
            guard !part.isEmpty, part != ".", part != ".." else { throw URLError(.badURL) }
            url.append(component: part, directoryHint: .notDirectory)
        }
        if !query.isEmpty { url.append(queryItems: query) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + session.accessToken, forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await MatrixTransport.session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http.statusCode)
    }
}
