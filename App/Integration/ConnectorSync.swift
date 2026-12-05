import Foundation
import Observation
import Security

struct ConnectorCommand: Codable, Identifiable, Sendable {
    let id: UUID
    let kind: String
    var workout: WorkoutSpec?
    var date: String?
    var sessionID: UUID?
}
struct ConnectorReceipt: Codable, Equatable, Sendable {
    let commandID: UUID
    var status: String
    var message: String
    var entryID: UUID?
    var removalIDs: [UUID] = []
}
struct ConnectorLibraryState: Codable, Sendable {
    var receipts: [ConnectorReceipt] = []
    var sessions: [String: UUID] = [:]
}
struct ConnectorSetup: Codable, Sendable {
    let serverURL: String
    let enrollmentKey: String
}
struct ConnectorConnection: Codable, Sendable {
    let serverURL: URL
    let token: String
}

extension LibraryStore {
    /// Import + schedule + deduplication receipt are one atomic library write.
    func applyConnectorCommand(_ command: ConnectorCommand) throws {
        var next = state
        var remote = next.connector ?? ConnectorLibraryState()
        guard !remote.receipts.contains(where: { $0.commandID == command.id }) else { return }
        var receipt = ConnectorReceipt(commandID: command.id, status: "received_on_phone", message: "Saved on iPhone.")
        do {
            switch command.kind {
            case "save", "schedule":
                guard let workout = command.workout else { throw AppError.message("Missing workout.") }
                try workout.validate()
                var day: Date?
                if command.kind == "schedule" {
                    guard command.sessionID != nil, let text = command.date else { throw AppError.message("Missing session or date.") }
                    day = try Self.connectorDate(text)
                    guard day! >= Calendar.current.startOfDay(for: Date()) else { throw AppError.message("This date is in the past on your iPhone. Ask your AI to choose a new date.") }
                }
                if let index = next.workouts.firstIndex(where: { $0.id == workout.id }) { next.workouts[index] = workout }
                else { next.workouts.append(workout) }
                if let day, let session = command.sessionID {
                    // A revised remote prescription gets a new Apple plan ID. Retire the old snapshot first.
                    if let oldID = remote.sessions[session.uuidString], let old = next.schedule.first(where: { $0.id == oldID }) {
                        next.removals.append(old); next.schedule.removeAll { $0.id == oldID }; receipt.removalIDs.append(oldID)
                    }
                    let entry = ScheduleEntry(id: command.id, workout: workout, date: day)
                    next.schedule.append(entry); remote.sessions[session.uuidString] = entry.id; receipt.entryID = entry.id
                    receipt.message = "Saved on iPhone; waiting for Apple scheduling."
                }
            case "remove":
                guard let session = command.sessionID else { throw AppError.message("Missing session.") }
                if let entryID = remote.sessions.removeValue(forKey: session.uuidString), let old = next.schedule.first(where: { $0.id == entryID }) {
                    next.removals.append(old); next.schedule.removeAll { $0.id == entryID }; receipt.removalIDs = [entryID]
                    receipt.message = "Removed on iPhone; Apple removal pending."
                } else { receipt.status = "removed"; receipt.message = "No scheduled session remains on iPhone." }
            default: throw AppError.message("Unsupported connector command.")
            }
        } catch {
            // A rejected command cannot partially change the library.
            next = state; remote = next.connector ?? ConnectorLibraryState()
            receipt.status = "rejected"; receipt.message = String(error.localizedDescription.prefix(1000)); receipt.entryID = nil; receipt.removalIDs = []
        }
        remote.receipts.append(receipt); next.connector = remote
        try commit(next)
    }
    static func connectorDate(_ text: String) throws -> Date {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = Calendar.current.timeZone; formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        guard text.count == 10, let date = formatter.date(from: text), formatter.string(from: date) == text else { throw AppError.message("Use a valid date in YYYY-MM-DD format.") }
        return Calendar.current.startOfDay(for: date)
    }
    func refreshConnectorReceipts() throws {
        guard var remote = state.connector else { return }
        for index in remote.receipts.indices {
            var receipt = remote.receipts[index]
            if receipt.status == "rejected" { continue }
            let pendingRemoval = receipt.removalIDs.contains { id in state.removals.contains { $0.id == id } }
            if let entryID = receipt.entryID {
                if let entry = state.schedule.first(where: { $0.id == entryID }) {
                    receipt.status = entry.complete ? "completed" : (entry.published && !pendingRemoval ? "submitted_to_apple" : "received_on_phone")
                    receipt.message = pendingRemoval ? "Old Apple session removal pending. " + entry.status : entry.status
                } else {
                    receipt.status = state.removals.contains { $0.id == entryID } ? "received_on_phone" : "removed"
                    receipt.message = receipt.status == "removed" ? "Session removed or replaced on iPhone." : "Apple removal pending."
                }
            } else if !receipt.removalIDs.isEmpty {
                receipt.status = pendingRemoval ? "received_on_phone" : "removed"
                receipt.message = pendingRemoval ? "Apple removal pending." : "Removed from Apple schedule."
            }
            remote.receipts[index] = receipt
        }
        if remote.receipts != state.connector?.receipts { var next = state; next.connector = remote; try commit(next) }
    }
}

protocol ConnectorCredentialStore {
    func read() throws -> ConnectorConnection?
    func write(_ connection: ConnectorConnection?) throws
}
private final class UITestConnectorCredentials: ConnectorCredentialStore {
    private var connection: ConnectorConnection?
    init() {
        if ProcessInfo.processInfo.arguments.contains("--uitesting-connected") {
            connection = ConnectorConnection(serverURL: URL(string: "https://workouts.ordinaryrocket.com")!, token: "isolated-ui-test-token")
        }
    }
    func read() throws -> ConnectorConnection? { connection }
    func write(_ connection: ConnectorConnection?) throws { self.connection = connection }
}
struct KeychainConnectorCredentials: ConnectorCredentialStore {
    var service = "com.ordinaryrocket.watchworkoutpro.connector"
    var legacyService = "com.ordinaryrocket.workouttowatch.connector"
    private var query: [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "connection"] }
    private var legacyQuery: [String: Any] {
        var item = query; item[kSecAttrService as String] = legacyService; return item
    }
    func read() throws -> ConnectorConnection? {
        if let connection = try read(query) { return connection }
        guard let connection = try read(legacyQuery) else { return nil }
        try write(connection)
        return connection
    }
    private func read(_ query: [String: Any]) throws -> ConnectorConnection? {
        var lookup = query; lookup[kSecReturnData as String] = true; lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?; let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw AppError.message("Couldn’t read your connection securely.") }
        return try JSONDecoder().decode(ConnectorConnection.self, from: data)
    }
    func write(_ connection: ConnectorConnection?) throws {
        if let connection {
            let data = try JSONEncoder().encode(connection)
            let result = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
            if result == errSecItemNotFound {
                var item = query; item[kSecValueData as String] = data; item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw AppError.message("Couldn’t save your connection securely.") }
            } else if result != errSecSuccess { throw AppError.message("Couldn’t update your connection securely.") }
        } else { let result = SecItemDelete(query as CFDictionary); guard result == errSecSuccess || result == errSecItemNotFound else { throw AppError.message("Couldn’t remove your connection securely.") } }
        // Retire the legacy item after a successful write, including disconnects, so it cannot return.
        let cleanup = SecItemDelete(legacyQuery as CFDictionary)
        guard cleanup == errSecSuccess || cleanup == errSecItemNotFound else { throw AppError.message("Couldn’t finish updating your connection securely.") }
    }
}
private final class NoConnectorRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}
@MainActor @Observable final class ConnectorSync {
    static let shared: ConnectorSync = {
        // UI tests never touch a person's persistent connection or sync a real account.
        let credentials: any ConnectorCredentialStore = ProcessInfo.processInfo.arguments.contains("--uitesting") ? UITestConnectorCredentials() : KeychainConnectorCredentials()
        return ConnectorSync(credentials: credentials)
    }()
    static let defaultURL = "https://workouts.ordinaryrocket.com"
    var setupDraft: ConnectorSetup?
    var connected = false
    var busy = false
    var message = "Connect your assistant to create and schedule workouts."
    var connectionCode: String?
    var codeExpires: Date?
    var lastSync: Date?
    private var connection: ConnectorConnection?
    private let credentials: any ConnectorCredentialStore
    private let session: URLSession
    private var sent: [UUID: ConnectorReceipt] = [:]
    var serverURL: String { connection?.serverURL.absoluteString ?? Self.defaultURL }
    init(credentials: any ConnectorCredentialStore = KeychainConnectorCredentials(), session: URLSession? = nil) {
        self.credentials = credentials
        self.session = session ?? URLSession(configuration: .ephemeral, delegate: NoConnectorRedirects(), delegateQueue: nil)
        do { connection = try credentials.read(); connected = connection != nil } catch { message = error.localizedDescription }
    }
    static func validatedURL(_ text: String) throws -> URL {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), let host = url.host, url.user == nil, url.password == nil, url.query == nil, url.fragment == nil, url.path.isEmpty || url.path == "/" else { throw AppError.message("Enter a server address such as https://workouts.ordinaryrocket.com.") }
        #if DEBUG
        let local = url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)
        #else
        let local = false
        #endif
        guard url.scheme == "https" || local else { throw AppError.message("Use an HTTPS server address.") }
        return url
    }
    func connect(server: String, setupKey: String, store: LibraryStore) async {
        guard !busy, !connected else { return }; busy = true; defer { busy = false }
        do {
            let url = try Self.validatedURL(server)
            struct Registered: Decodable { let token: String }
            let data = try await request(base: url, path: "device/register", token: nil, body: ["enrollmentKey": setupKey])
            let registered = try JSONDecoder().decode(Registered.self, from: data)
            let next = ConnectorConnection(serverURL: url, token: registered.token)
            try credentials.write(next); connection = next; connected = true
            var library = store.state; library.connector = ConnectorLibraryState(); try store.commit(library)
            message = "Connected. Add the connector URL to your assistant, then generate a code here."
        } catch { message = error.localizedDescription }
    }
    func generateCode() async {
        if ProcessInfo.processInfo.arguments.contains("--uitesting-connected") {
            connectionCode = "isolated-ui-test-code"; codeExpires = Date().addingTimeInterval(300); message = "Approval code ready."; return
        }
        guard let connection, !busy else { return }; busy = true; defer { busy = false }
        do {
            struct Code: Decodable { let code: String; let expiresIn: Double }
            let response = try await request(base: connection.serverURL, path: "device/connection-code", token: connection.token, body: [:])
            let result = try JSONDecoder().decode(Code.self, from: response)
            connectionCode = result.code; codeExpires = Date().addingTimeInterval(result.expiresIn)
            message = "Paste this code into the connector’s authorization page. It expires in five minutes."
        } catch { message = error.localizedDescription }
    }
    func disconnect(store: LibraryStore) async {
        guard let connection, !busy else { return }; busy = true; defer { busy = false }
        do {
            _ = try await request(base: connection.serverURL, path: "device/disconnect", token: connection.token, body: [:])
            try credentials.write(nil); self.connection = nil; connected = false; sent = [:]; connectionCode = nil; codeExpires = nil
            var next = store.state; next.connector = nil; try store.commit(next)
            message = "Disconnected. Workouts already saved on this iPhone are kept."
        } catch { message = "Couldn’t revoke the connection. \(error.localizedDescription)" }
    }
    func sync(_ store: LibraryStore, apple: AppleWorkoutService) async {
        if ProcessInfo.processInfo.arguments.contains("--uitesting-connected") { return }
        guard let connection, !busy else { return }; busy = true; defer { busy = false }
        do {
            struct Inbox: Decodable { let commands: [ConnectorCommand] }
            // Drain bounded pages; subsequent foreground refreshes continue longer queues.
            for _ in 0..<10 {
                let data = try await request(base: connection.serverURL, path: "device/commands", token: connection.token)
                let commands = try JSONDecoder().decode(Inbox.self, from: data).commands
                for command in commands { try store.applyConnectorCommand(command) }
                await apple.sync(store)
                try store.refreshConnectorReceipts()
                for receipt in store.state.connector?.receipts ?? [] where sent[receipt.commandID] != receipt {
                    let body = ["commandID": receipt.commandID.uuidString, "status": receipt.status, "message": String(receipt.message.prefix(1000))]
                    _ = try await request(base: connection.serverURL, path: "device/receipts", token: connection.token, body: body)
                    sent[receipt.commandID] = receipt
                }
                if commands.count < 100 { break }
            }
            lastSync = Date(); message = "Up to date. Check Schedule for Apple delivery status."
            if let expires = codeExpires, expires < Date() { connectionCode = nil; codeExpires = nil }
        } catch { message = "Sync paused: \(error.localizedDescription)" }
    }
    private func request(base: URL, path: String, token: String?, body: [String: String]? = nil) async throws -> Data {
        var request = URLRequest(url: base.appending(path: path)); request.timeoutInterval = 20
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body { request.httpMethod = "POST"; request.setValue("application/json", forHTTPHeaderField: "Content-Type"); request.httpBody = try JSONEncoder().encode(body) }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            struct Failure: Decodable { let error: String }
            throw AppError.message((try? JSONDecoder().decode(Failure.self, from: data).error) ?? "Server request failed. Try again.")
        }
        guard data.count <= 5_000_000 else { throw AppError.message("Server response too large.") }
        return data
    }
}
