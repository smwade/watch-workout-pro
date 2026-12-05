import XCTest
@testable import WatchWorkoutPro

final class ConnectorTests: XCTestCase {
    func testKeychainServiceRenameMigratesAndDisconnectDoesNotRestoreLegacyCredential() throws {
        let prefix = "watchworkoutpro-test-\(UUID().uuidString)"
        let old = KeychainConnectorCredentials(service: prefix + "-old", legacyService: prefix + "-unused")
        let renamed = KeychainConnectorCredentials(service: prefix + "-new", legacyService: prefix + "-old")
        defer { try? old.write(nil); try? renamed.write(nil) }
        let connection = ConnectorConnection(serverURL: URL(string: "https://example.com")!, token: "synthetic-test-token")
        try old.write(connection)
        XCTAssertEqual(try renamed.read()?.token, connection.token)
        XCTAssertNil(try old.read())
        try renamed.write(nil)
        XCTAssertNil(try renamed.read())
    }
    @MainActor private func store() -> LibraryStore {
        LibraryStore(file: FileManager.default.temporaryDirectory.appending(path: "connector-tests-\(UUID()).json"))
    }
    private func date() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date().addingTimeInterval(86400))
    }
    @MainActor func testDuplicateDeliveryAndRestartDoNotDuplicateSessions() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "connector-restart-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let library = LibraryStore(file: file)
        let command = ConnectorCommand(id: UUID(), kind: "schedule", workout: WorkoutSpec.examples[0], date: date(), sessionID: UUID())
        try library.applyConnectorCommand(command)
        let reopened = LibraryStore(file: file)
        try reopened.applyConnectorCommand(command)
        XCTAssertEqual(reopened.state.workouts.count, 1)
        XCTAssertEqual(reopened.state.schedule.count, 1)
        XCTAssertEqual(reopened.state.connector?.receipts.count, 1)
        XCTAssertEqual(reopened.state.schedule.first?.id, command.id)
    }
    @MainActor func testReplacementRetiresOldSnapshotAndRemovalUsesRemoteSession() throws {
        let library = store(), session = UUID()
        var workout = WorkoutSpec.examples[0]
        let first = ConnectorCommand(id: UUID(), kind: "schedule", workout: workout, date: date(), sessionID: session)
        try library.applyConnectorCommand(first)
        workout.name = "Revised prescription"
        let replacement = ConnectorCommand(id: UUID(), kind: "schedule", workout: workout, date: date(), sessionID: session)
        try library.applyConnectorCommand(replacement)
        XCTAssertEqual(library.state.schedule.count, 1)
        XCTAssertEqual(library.state.schedule.first?.workout.name, workout.name)
        XCTAssertEqual(library.state.removals.first?.id, first.id)
        XCTAssertEqual(library.state.connector?.sessions[session.uuidString], replacement.id)
        let removal = ConnectorCommand(id: UUID(), kind: "remove", sessionID: session)
        try library.applyConnectorCommand(removal)
        XCTAssertTrue(library.state.schedule.isEmpty)
        XCTAssertEqual(library.state.removals.count, 2)
        XCTAssertEqual(library.state.workouts.count, 1)
        try library.refreshConnectorReceipts()
        XCTAssertEqual(library.state.connector?.receipts.last?.status, "received_on_phone")
        var next = library.state; next.removals = []; try library.commit(next)
        try library.refreshConnectorReceipts()
        XCTAssertEqual(library.state.connector?.receipts.last?.status, "removed")
    }
    @MainActor func testInvalidCommandIsRejectedAtomicallyAndOnce() throws {
        let library = store()
        let command = ConnectorCommand(id: UUID(), kind: "schedule", workout: WorkoutSpec.examples[0], date: "2020-01-01", sessionID: UUID())
        try library.applyConnectorCommand(command); try library.applyConnectorCommand(command)
        XCTAssertTrue(library.state.workouts.isEmpty)
        XCTAssertTrue(library.state.schedule.isEmpty)
        XCTAssertEqual(library.state.connector?.receipts.count, 1)
        XCTAssertEqual(library.state.connector?.receipts.first?.status, "rejected")
    }
    @MainActor func testAppleAcceptanceIsDistinctFromPhoneReceipt() throws {
        let library = store()
        let command = ConnectorCommand(id: UUID(), kind: "schedule", workout: WorkoutSpec.examples[0], date: date(), sessionID: UUID())
        try library.applyConnectorCommand(command); try library.refreshConnectorReceipts()
        XCTAssertEqual(library.state.connector?.receipts.first?.status, "received_on_phone")
        var next = library.state; next.schedule[0].published = true; next.schedule[0].status = "Scheduled with Apple"; try library.commit(next)
        try library.refreshConnectorReceipts()
        XCTAssertEqual(library.state.connector?.receipts.first?.status, "submitted_to_apple")
        XCTAssertEqual(library.state.connector?.receipts.first?.message, "Scheduled with Apple")
    }
    @MainActor func testExistingLibraryStillLoadsWithoutConnectorState() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "connector-old-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(#"{"workouts":[],"schedule":[],"removals":[]}"#.utf8).write(to: file)
        let library = LibraryStore(file: file)
        XCTAssertNil(library.loadError); XCTAssertNil(library.state.connector)
    }
    @MainActor func testServerURLsAndCalendarDatesRejectAmbiguousInputs() throws {
        XCTAssertThrowsError(try ConnectorSync.validatedURL("https://user:password@example.com"))
        XCTAssertThrowsError(try ConnectorSync.validatedURL("https://example.com/?token=secret"))
        XCTAssertThrowsError(try ConnectorSync.validatedURL("http://example.com"))
        XCTAssertNoThrow(try ConnectorSync.validatedURL("https://workouts.ordinaryrocket.com"))
        XCTAssertThrowsError(try LibraryStore.connectorDate("2026-02-30"))
        XCTAssertThrowsError(try LibraryStore.connectorDate("2026-2-01"))
        XCTAssertNoThrow(try LibraryStore.connectorDate("2026-12-15"))
    }
}

private final class MemoryConnectorCredentials: ConnectorCredentialStore {
    var connection: ConnectorConnection?
    func read() throws -> ConnectorConnection? { connection }
    func write(_ connection: ConnectorConnection?) throws { self.connection = connection }
}
private final class ConnectorURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (Int, Data))?
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        do {
            let (code, data) = try Self.handler!(request)
            client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() {}
}
extension ConnectorTests {
    @MainActor func testHTTPReceiverRetriesLostAcknowledgmentWithoutRepublishing() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "connector-http-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: file); ConnectorURLProtocol.handler = nil }
        let library = LibraryStore(file: file), credentials = MemoryConnectorCredentials()
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [ConnectorURLProtocol.self]
        let command = ConnectorCommand(id: UUID(), kind: "schedule", workout: WorkoutSpec.examples[1], date: date(), sessionID: UUID())
        let inbox = try JSONSerialization.data(withJSONObject: ["commands": [JSONSerialization.jsonObject(with: JSONEncoder().encode(command))]])
        var receiptAttempts = 0
        ConnectorURLProtocol.handler = { request in
            switch request.url!.path {
            case "/device/register": return (200, Data(#"{"token":"test-device-token"}"#.utf8))
            case "/device/commands":
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-device-token")
                return (200, inbox)
            case "/device/receipts":
                receiptAttempts += 1
                return receiptAttempts == 1 ? (503, Data(#"{"error":"Try again"}"#.utf8)) : (200, Data(#"{"ok":true}"#.utf8))
            default: return (404, Data())
            }
        }
        let sync = ConnectorSync(credentials: credentials, session: URLSession(configuration: config))
        await sync.connect(server: "https://example.test", setupKey: "test", store: library)
        XCTAssertTrue(sync.connected); XCTAssertNotNil(credentials.connection)
        let scheduler = FakeScheduler(); let apple = AppleWorkoutService(scheduler: scheduler)
        await sync.sync(library, apple: apple)
        XCTAssertTrue(sync.message.contains("paused")); XCTAssertEqual(scheduler.publishCount, 1)
        let reopened = LibraryStore(file: file)
        await sync.sync(reopened, apple: apple)
        XCTAssertEqual(scheduler.publishCount, 1); XCTAssertEqual(reopened.state.schedule.count, 1)
        XCTAssertEqual(receiptAttempts, 2)
        XCTAssertEqual(reopened.state.connector?.receipts.first?.status, "submitted_to_apple")
        XCTAssertNotNil(sync.lastSync)
    }
}

extension ConnectorTests {
    func testClaudeSetupLinkPrefillsOnlyPublicConnectorDetails() throws {
        let url = WorkoutAssistant.claude.setupURL(serverURL: "https://workouts.ordinaryrocket.com/")
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.host, "claude.ai")
        XCTAssertEqual(components.path, "/customize/connectors")
        let query = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query["connectorUrl"], "https://workouts.ordinaryrocket.com/mcp")
        XCTAssertEqual(query["connectorName"], "Watch Workout Pro")
        XCTAssertEqual(query["modal"], "add-custom-connector")
        XCTAssertEqual(query.count, 3, "No approval code or account credential belongs in the external install link")
    }
}
