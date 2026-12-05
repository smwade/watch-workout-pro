import CryptoKit
import XCTest

@testable import WatchWorkoutPro

@MainActor final class ProgramCatalogTests: XCTestCase {
  private func store() -> LibraryStore {
    LibraryStore(
      file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
  }
  func testOneActiveProgramStopAndRestartPreserveHistory() throws {
    let store = store()
    let catalog = WorkoutCatalog.bundled
    let pack = try XCTUnwrap(catalog.packs.first { $0.name == "Pool rotation" })
    let packet = catalog.packet(for: pack)
    try store.startProgram(packet, weekOf: Date.now)
    let original = try XCTUnwrap(store.state.programWeeks?.first)
    XCTAssertThrowsError(try store.startProgram(packet, weekOf: Date.now.addingTimeInterval(86400 * 14)))
    try store.toggleSession(original.sessions[0].id, in: original.id)
    try store.stopProgram(runID: original.runID)
    XCTAssertTrue(store.activeProgramRunIDs.isEmpty)
    XCTAssertEqual(store.state.programWeeks?.first?.sessions[0].done, true)
    XCTAssertThrowsError(try store.toggleSession(original.sessions[0].id, in: original.id))
    try store.startProgram(packet, weekOf: Date.now)
    XCTAssertEqual(store.activeProgramRunIDs.count, 1)
    XCTAssertNotEqual(store.activeProgramRunIDs.first, original.runID)
    XCTAssertEqual(store.state.programWeeks?.filter { $0.stopped == true }.count, 1)
    try store.stopProgram(runID: try XCTUnwrap(store.activeProgramRunIDs.first))
    let reopened = LibraryStore(file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
    let decoded = try JSONDecoder().decode(LibraryState.self, from: JSONEncoder().encode(store.state))
    try reopened.commit(decoded)
    XCTAssertTrue(reopened.activeProgramRunIDs.isEmpty)
    XCTAssertEqual(reopened.state.programWeeks?.first?.sessions[0].done, true)
  }

  func testShiftAndStopOnlyAffectUnfinishedProgramSessions() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
    let monday = calendar.date(from: DateComponents(year: 2026, month: 10, day: 26))!
    let store = LibraryStore(file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), now: { monday }, calendar: calendar)
    let workout = try XCTUnwrap(WorkoutCatalog.bundled.workouts.first)
    let pack = CatalogPack(kind: .program, name: "Mixed", author: "", summary: "",
      slots: [.init(workoutID: workout.id, week: 1, weekday: 2),
              .init(workoutID: workout.id, week: 1, weekday: 4),
              .init(workoutID: workout.id, week: 1),
              .init(workoutID: workout.id, week: 2, weekday: 2)])
    try store.startProgram(.init(workouts: [workout], packs: [pack]), weekOf: monday)
    let run = try XCTUnwrap(store.activeProgramRunIDs.first)
    let unrelated = try XCTUnwrap(store.schedule(workout, on: monday).first)
    var state = store.state
    state.schedule[0].complete = true
    state.schedule[0].published = true
    let completed = state.schedule[0]
    let pending = state.schedule[1]
    try store.commit(state)
    let usage = store.lifetimeUsage.sessionsScheduled
    try store.shiftProgram(runID: run, byWeeks: 2)
    XCTAssertEqual(store.state.schedule.first { $0.id == completed.id }, completed)
    XCTAssertEqual(store.state.schedule.first { $0.id == unrelated.id }, unrelated)
    let moved = try XCTUnwrap(store.state.schedule.first { $0.workout.id == pending.workout.id })
    XCTAssertEqual(moved.date, calendar.date(byAdding: .day, value: 14, to: pending.date))
    XCTAssertNotEqual(moved.id, pending.id)
    XCTAssertTrue(store.state.removals.contains { $0.id == pending.id })
    XCTAssertFalse(store.state.removals.contains { $0.id == completed.id || $0.id == unrelated.id })
    XCTAssertEqual(store.lifetimeUsage.sessionsScheduled, usage)
    let history = try XCTUnwrap(store.state.programWeeks?.first { $0.sessions.contains { $0.workout.id == completed.workout.id } })
    XCTAssertEqual(history.start, monday)
    XCTAssertEqual(history.sessions.count, 1)
    XCTAssertEqual(store.state.programWeeks?.first { $0.sessions.contains { $0.weekday == nil } }?.start,
                   calendar.date(byAdding: .day, value: 14, to: monday))
    let encoder = JSONEncoder(); encoder.outputFormatting = .sortedKeys
    let before = try encoder.encode(store.state)
    XCTAssertThrowsError(try store.shiftProgram(runID: run, byWeeks: -4))
    XCTAssertEqual(try encoder.encode(store.state), before)
    try store.stopProgram(runID: run)
    XCTAssertEqual(Set(store.state.schedule.map(\.id)), Set([completed.id, unrelated.id]))
    XCTAssertTrue(store.activeProgramRunIDs.isEmpty)
    XCTAssertEqual(store.lifetimeUsage.sessionsScheduled, usage)
  }

  func testCompletedProgramDoesNotReactivateAlongsideAnother() throws {
    let store = store()
    let catalog = WorkoutCatalog.bundled
    let packet = catalog.packet(for: try XCTUnwrap(catalog.packs.first { $0.name == "Pool rotation" }))
    try store.startProgram(packet, weekOf: Date.now)
    let week = try XCTUnwrap(store.state.programWeeks?.first)
    for session in week.sessions { try store.toggleSession(session.id, in: week.id) }
    XCTAssertTrue(store.activeProgramRunIDs.isEmpty)
    try store.startProgram(packet, weekOf: Date.now)
    XCTAssertThrowsError(try store.toggleSession(week.sessions[0].id, in: week.id))
    XCTAssertEqual(store.activeProgramRunIDs.count, 1)
  }

  func testMarathonExampleSchedulesSixteenCompleteWeeks() throws {
    let catalog = try WorkoutCatalog.bundled.validated()
    let pack = try XCTUnwrap(catalog.packs.first { $0.name == "Marathon build: 16 weeks" })
    XCTAssertEqual(pack.slots.count, 64)
    XCTAssertEqual(Set(pack.slots.map(\.week)), Set(1...16))
    for week in 1...16 {
      XCTAssertEqual(Set(pack.slots.filter { $0.week == week }.compactMap(\.weekday)), Set([2, 4, 6, 7]))
    }
    let raceSlot = try XCTUnwrap(pack.slots.last)
    let race = try XCTUnwrap(catalog.workouts.first { $0.id == raceSlot.workoutID })
    XCTAssertEqual(race.unit, .kilometers)
    XCTAssertEqual(try XCTUnwrap(race.goal?.value), 42.195, accuracy: 0.00001)
    let store = store()
    try store.startProgram(catalog.packet(for: pack), weekOf: Date.now.addingTimeInterval(86400 * 14))
    XCTAssertEqual(store.state.programWeeks?.count, 16)
    XCTAssertEqual(store.state.schedule.count, 64)
    XCTAssertEqual(Set(store.state.schedule.map { $0.workout.id }).count, 64)
  }
  func testMixedWeeksAndDuplicateStartSurviveReload() throws {
    let catalog = WorkoutCatalog.bundled
    let pack = try XCTUnwrap(
      catalog.packs.first { $0.kind == .program && $0.slots.contains { $0.weekday != nil } })
    let packet = catalog.packet(for: pack)
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let store = LibraryStore(file: file)
    let nextWeek = Calendar.current.date(byAdding: .day, value: 7, to: Date())!
    try store.keepProgram(packet)
    try store.startProgram(packet, weekOf: nextWeek)
    XCTAssertEqual(store.state.schedule.count, pack.slots.filter { $0.weekday != nil }.count)
    XCTAssertTrue(
      store.state.schedule.allSatisfy { Calendar.current.component(.weekday, from: $0.date) == 7 })
    XCTAssertThrowsError(try store.startProgram(packet, weekOf: nextWeek))
    let restored = LibraryStore(file: file)
    XCTAssertEqual(restored.state.programWeeks?.count, 2)
    let week = try XCTUnwrap(restored.state.programWeeks?.first)
    let session = try XCTUnwrap(week.sessions.first { $0.weekday == nil })
    try restored.toggleSession(session.id, in: week.id)
    XCTAssertEqual(
      restored.state.programWeeks?.first?.sessions.first { $0.id == session.id }?.done, true)
    let shared = try JSONEncoder().encode(packet)
    XCTAssertFalse(String(decoding: shared, as: UTF8.self).contains("sessionsScheduled"))
    XCTAssertEqual(try WorkoutCatalog.decode(shared).packs.first, pack)
  }
  func testMultiweekProgramSchedulesAndInvalidEditionIsRejected() throws {
    let workout = try XCTUnwrap(WorkoutCatalog.bundled.workouts.first)
    var pack = CatalogPack(
      kind: .program, name: "Daily", author: "", summary: "",
      slots: (1...12).map { CatalogSlot(workoutID: workout.id, week: $0, weekday: 1) })
    let store = store()
    XCTAssertNoThrow(
      try store.startProgram(
        .init(workouts: [workout], packs: [pack]), weekOf: Date.now.addingTimeInterval(86400 * 10)))
    XCTAssertEqual(store.state.schedule.count, 12)
    XCTAssertEqual(store.state.programWeeks?.count, 12)
    pack.slots[0].workoutID = UUID()
    XCTAssertThrowsError(try WorkoutCatalog(workouts: [workout], packs: [pack]).validated())
  }
}

private final class CatalogFixtureProtocol: URLProtocol, @unchecked Sendable {
  static let edition: Data = {
    var catalog = WorkoutCatalog.bundled
    catalog.packs[0].name = "Revised public pack"
    return try! JSONEncoder().encode(catalog)
  }()
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    let url = request.url!
    let badEdition = request.value(forHTTPHeaderField: "X-Test-Invalid") != nil
    let hash =
      badEdition
      ? String(repeating: "0", count: 64)
      : SHA256.hash(data: Self.edition).map { String(format: "%02x", $0) }.joined()
    let payload =
      url.lastPathComponent == "index.json"
      ? Data("{\"revision\":\"\(hash)\"}".utf8) : (badEdition ? Data("invalid".utf8) : Self.edition)
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: payload)
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}

extension ProgramCatalogTests {
  func testValidatedUpdateSurvivesOfflineLaunchAndRejectsMismatchingHash() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [CatalogFixtureProtocol.self]
    let library = PublishedCatalog(
      cacheDirectory: directory, session: URLSession(configuration: config))
    XCTAssertEqual(library.catalog.packs.first?.name, WorkoutCatalog.bundled.packs.first?.name)
    await library.refresh()
    XCTAssertEqual(library.catalog.packs.first?.name, "Revised public pack")
    config.httpAdditionalHeaders = ["X-Test-Invalid": "yes"]
    let restored = PublishedCatalog(
      cacheDirectory: directory, session: URLSession(configuration: config))
    XCTAssertEqual(restored.catalog.packs.first?.name, "Revised public pack")
    await restored.refresh()
    XCTAssertEqual(restored.catalog.packs.first?.name, "Revised public pack")
  }
}
