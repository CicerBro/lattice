import Foundation
import MatrixRustSDK

package enum RTCFailure: LocalizedError, Sendable {
    case unavailable, encrypted, closed, authorization, membership

    package var errorDescription: String? {
        switch self {
        case .unavailable: "Your homeserver doesn’t advertise a compatible LiveKit service."
        case .encrypted: "This room requires end-to-end encrypted calls, which Lattice doesn’t support yet."
        case .closed: "Calls are unavailable in this room."
        case .authorization: "The call service didn’t authorize this connection."
        case .membership: "Couldn’t maintain your voice room membership. Check your connection and permissions."
        }
    }
}

struct RTCEndpoint: Decodable, Sendable {
    let url, jwt: String
}

enum RTCTransport: Sendable {
    case liveKit(String)
    case legacy(URL)

    // Accept only transports advertised by the user's own homeserver. A room
    // participant must never be able to choose where we send an OpenID token.
    static func discover(_ client: Client, server: String, hasSlot: Bool) async throws -> Self {
        guard let transports = try await client.discoverRtcTransports() else { throw RTCFailure.unavailable }
        var services = [URL]()
        var sockets = [String]()
        let local = URL(string: server)?.host == "127.0.0.1"
        for transport in transports {
            let socket: String?, service: String?
            switch transport {
            case .liveKit(let url, let address): (socket, service) = (url, address)
            case .legacyLiveKit(let url, let address): (socket, service) = (url, address)
            case .custom: continue
            }
            if let socket, secureURL(socket, scheme: "wss") != nil { sockets.append(socket) }
            if let service, let address = secureURL(service, scheme: "https", local: local) {
                services.append(address)
            }
        }
        if hasSlot, let socket = sockets.first, try await client.isStickyEventsSupported() {
            return .liveKit(socket)
        }
        if let service = services.first { return .legacy(service) }
        throw RTCFailure.unavailable
    }

    private static func secureURL(_ text: String, scheme: String, local: Bool = false) -> URL? {
        guard let url = URL(string: text), let host = url.host, !host.isEmpty,
              url.scheme == scheme || (local && host == "127.0.0.1" && url.scheme == "http"),
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return url
    }

    func authorize(_ account: Account, room: String, member: String) async throws -> RTCEndpoint {
        switch self {
        case .liveKit(let socket):
            let jwt = try await account.client.rtcLivekitGetToken(url: socket, roomId: room,
                slotId: RTCMembership.slot, memberId: member, serverName: nil)
            guard !jwt.isEmpty else { throw RTCFailure.authorization }
            return RTCEndpoint(url: socket, jwt: jwt)
        case .legacy(let service):
            // Pre-MSC4195 deployments accept a short-lived Matrix OpenID token
            // at /sfu/get. Never reuse the Matrix access token for this request.
            let proof = try await account.client.requestOpenidToken()
            var request = URLRequest(url: service.appending(path: "sfu/get"), timeoutInterval: 12)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: [
                "room": room, "device_id": account.credentials.device,
                "openid_token": ["access_token": proof.accessToken, "token_type": proof.tokenType,
                                 "matrix_server_name": proof.matrixServerName, "expires_in": proof.expiresInSeconds]
            ])
            let (body, response) = try await MatrixTransport.session.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw RTCFailure.authorization }
            let endpoint = try JSONDecoder().decode(RTCEndpoint.self, from: body)
            guard Self.secureURL(endpoint.url, scheme: "wss") != nil, !endpoint.jwt.isEmpty else {
                throw RTCFailure.authorization
            }
            return endpoint
        }
    }
}
