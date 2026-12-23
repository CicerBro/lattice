import Foundation
import Security
import MatrixRustSDK

package struct Credentials: Codable, Sendable {
    let token, server, mode, key: String
    let refresh, oauth: String?
    package let user, device: String
    let directory: UUID

    init(_ session: Session, key: String, directory: UUID) {
        token = session.accessToken
        refresh = session.refreshToken
        user = session.userId
        device = session.deviceId
        server = session.homeserverUrl
        oauth = session.oauthData
        mode = session.slidingSyncVersion == .stable ? "stable" :
            session.slidingSyncVersion == .unstable ? "unstable" : "none"
        self.key = key
        self.directory = directory
    }

    var session: Session {
        Session(accessToken: token, refreshToken: refresh, userId: user, deviceId: device,
                homeserverUrl: server, oauthData: oauth,
                slidingSyncVersion: mode == "stable" ? .stable : mode == "unstable" ? .unstable : .none)
    }
}

package enum SessionStorageError: Error, Equatable {
    case alreadySaved
    case denied
    case locked
    case other(OSStatus)

    init(_ status: OSStatus) {
        switch status {
        case errSecDuplicateItem: self = .alreadySaved
        case errSecUserCanceled, errSecAuthFailed: self = .denied
        case errSecInteractionNotAllowed, errSecNotAvailable: self = .locked
        default: self = .other(status)
        }
    }
}

package actor Vault {
    private let service: String
    package init(service: String = "local.matrixmacos.Lattice") { self.service = service }
    private var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: "current"]
    }

    package func load() throws -> Credentials? {
        var request = query
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &item)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else { throw SessionStorageError(status) }
        guard let data = item as? Data else { throw Problem.keychain }
        return try JSONDecoder().decode(Credentials.self, from: data)
    }

    package func save(_ value: Credentials) throws {
        var request = query
        request[kSecValueData as String] = try JSONEncoder().encode(value)
        request[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        // Never overwrite another device's store passphrase on a duplicate login.
        let status = SecItemAdd(request as CFDictionary, nil)
        guard status == errSecSuccess else { throw SessionStorageError(status) }
    }

    package func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw SessionStorageError(status) }
    }
}

package final class Account: Sendable {
    let client: Client
    package let credentials: Credentials
    let path: URL

    private init(_ client: Client, _ credentials: Credentials, _ path: URL) {
        self.client = client
        self.credentials = credentials
        self.path = path
    }

    private static func connect(_ server: String, path: URL, key: String,
                                mode: SlidingSyncVersionBuilder) async throws -> Client {
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let store = SqliteStoreBuilder(dataPath: path.path, cachePath: path.path).passphrase(passphrase: key)
        return try await ClientBuilder().homeserverUrl(url: server)
            .threadsEnabled(enabled: true, threadSubscriptions: false)
            .autoEnableCrossSigning(autoEnableCrossSigning: true)
            .sqliteStore(config: store).slidingSyncVersionBuilder(versionBuilder: mode).build()
    }

    package static func login(_ server: String, username: String, password: String,
                              root: URL) async throws -> Account {
        let url = try serverURL(server)
        let directory = UUID()
        let path = root.appending(path: directory.uuidString)
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            throw Problem.noSecrets
        }
        let key = Data(bytes).base64EncodedString()
        do {
            let client = try await connect(url, path: path, key: key, mode: .discover)
            try await client.login(username: username, password: password,
                                   initialDeviceName: "Lattice for Mac", deviceId: nil)
            let saved = Credentials(try client.session(), key: key, directory: directory)
            return Account(client, saved, path)
        } catch {
            try? FileManager.default.removeItem(at: path)
            throw error
        }
    }

    package static func restore(_ saved: Credentials, root: URL) async throws -> Account {
        let path = root.appending(path: saved.directory.uuidString)
        guard FileManager.default.fileExists(atPath: path.path) else { throw Problem.noSecrets }
        let mode: SlidingSyncVersionBuilder = saved.mode == "stable" ? .stable :
            saved.mode == "unstable" ? .unstable : .none
        let client = try await connect(saved.server, path: path, key: saved.key, mode: mode)
        try await client.restoreSession(session: saved.session)
        return Account(client, saved, path)
    }

    package func logout() async throws { try await client.logout() }
    package func eraseLocalData() async throws { try FileManager.default.removeItem(at: path) }
    package func recover(_ key: String) async throws {
        try await client.encryption().recover(recoveryKey: key)
    }
}
