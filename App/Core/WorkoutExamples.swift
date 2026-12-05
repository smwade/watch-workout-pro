import CryptoKit
import Foundation
import Observation

struct CatalogSlot: Codable, Identifiable, Equatable {
  var id = UUID()
  var workoutID: UUID
  var week = 1
  /// ISO weekday, Monday = 1. Omitted for flexible sessions.
  var weekday: Int?
}

struct CatalogPack: Codable, Identifiable, Equatable {
  enum Kind: String, Codable { case collection, program }
  var id = UUID()
  var kind: Kind
  var name: String
  var author: String
  var summary: String
  var slots: [CatalogSlot]
}

struct WorkoutCatalog: Codable, Sendable {
  var schemaVersion = 1
  var workouts: [WorkoutSpec]
  var packs: [CatalogPack]

  func validated() throws -> Self {
    let ids = Set(workouts.map(\.id))
    guard [1, 2].contains(schemaVersion), workouts.count <= 1000, packs.count <= 200,
      ids.count == workouts.count, Set(packs.map(\.id)).count == packs.count
    else {
      throw AppError.message("Invalid catalog or duplicate identifiers.")
    }
    for workout in workouts { try workout.validate() }
    for pack in packs {
      _ = try WorkoutCollection.validatedName(pack.name)
      guard pack.author.count <= 80, pack.summary.count <= 1000,
        (1...100).contains(pack.slots.count),
        Set(pack.slots.map(\.id)).count == pack.slots.count,
        pack.slots.allSatisfy({
          ids.contains($0.workoutID) && (1...52).contains($0.week)
            && ($0.weekday.map { (1...7).contains($0) } ?? true)
            && (pack.kind == .program || ($0.week == 1 && $0.weekday == nil))
        })
      else {
        throw AppError.message("Check the workouts, weeks, and days in this pack.")
      }
    }
    return self
  }

  func packet(for pack: CatalogPack) -> Self {
    let ids = Set(pack.slots.map(\.workoutID))
    return .init(workouts: workouts.filter { ids.contains($0.id) }, packs: [pack])
  }

  static let bundled: Self = {
    guard let url = Bundle.main.url(forResource: "catalog-seed", withExtension: "json"),
      let catalog = try? decode(Data(contentsOf: url))
    else { return .init(workouts: [], packs: []) }
    return catalog
  }()
  static func decode(_ data: Data) throws -> Self {
    guard data.count <= 4_000_000 else { throw AppError.message("Catalog file is too large.") }
    return try JSONDecoder().decode(Self.self, from: data).validated()
  }
}

// Compatibility for consumers that explicitly need the bundled release fixtures.
enum WorkoutExamples { static var all: [WorkoutSpec] { WorkoutCatalog.bundled.workouts } }

@MainActor @Observable final class PublishedCatalog {
  static let shared = PublishedCatalog()
  private(set) var catalog: WorkoutCatalog
  private let file: URL
  private let base = WorkoutSharing.baseURL.appending(path: "catalog/")
  private var revision: String?
  private var refreshTask: Task<Void, Never>?
  private let session: URLSession
  init(cacheDirectory: URL = .cachesDirectory, session: URLSession = .shared) {
    self.session = session
    let seed = Bundle.main.url(forResource: "catalog-seed", withExtension: "json").flatMap {
      try? Data(contentsOf: $0)
    }
    let seedHash = seed.map(Self.digest) ?? "missing"
    file = cacheDirectory.appending(path: "catalog-" + seedHash + ".json")
    if let bytes = try? Data(contentsOf: file), let cached = try? WorkoutCatalog.decode(bytes) {
      catalog = cached
      revision = Self.digest(bytes)
    } else {
      catalog = .bundled
      revision = seedHash
    }
  }
  static func digest(_ bytes: Data) -> String {
    SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
  }
  func refresh() async {
    guard !ProcessInfo.processInfo.arguments.contains("--uitesting") else { return }
    if let refreshTask {
      await refreshTask.value
      return
    }
    let task = Task { await fetchEdition() }
    refreshTask = task
    await task.value
    refreshTask = nil
  }
  private func fetchEdition() async {
    struct Manifest: Decodable { let revision: String }
    do {
      let (index, response) = try await session.data(
        from: base.appending(path: "index.json"))
      guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
      let hash = try JSONDecoder().decode(Manifest.self, from: index).revision
      guard hash != revision, hash.count == 64, hash.allSatisfy({ "0123456789abcdef".contains($0) })
      else { return }
      let (bytes, edition) = try await session.data(
        from: base.appending(path: hash + "/catalog.json"))
      guard (edition as? HTTPURLResponse)?.statusCode == 200, bytes.count <= 4_000_000,
        Self.digest(bytes) == hash
      else { return }
      let next = try WorkoutCatalog.decode(bytes)
      try bytes.write(to: file, options: .atomic)
      catalog = next
      revision = hash
    } catch { /* Offline and invalid editions keep the last validated catalog. */  }
  }
}

// Portable file fields are strict so misspelled scheduling instructions cannot
// disappear during import. Initializers in extensions retain memberwise creation.
extension CatalogSlot {
  init(from decoder: Decoder) throws {
    try rejectUnknownFields(decoder, allowed: ["id", "workoutID", "week", "weekday"])
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    workoutID = try c.decode(UUID.self, forKey: .workoutID)
    week = try c.decodeIfPresent(Int.self, forKey: .week) ?? 1
    weekday = try c.decodeIfPresent(Int.self, forKey: .weekday)
  }
}
extension CatalogPack {
  init(from decoder: Decoder) throws {
    try rejectUnknownFields(decoder, allowed: ["id", "kind", "name", "author", "summary", "slots"])
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(UUID.self, forKey: .id)
    kind = try c.decode(Kind.self, forKey: .kind)
    name = try c.decode(String.self, forKey: .name)
    author = try c.decodeIfPresent(String.self, forKey: .author) ?? ""
    summary = try c.decodeIfPresent(String.self, forKey: .summary) ?? ""
    slots = try c.decode([CatalogSlot].self, forKey: .slots)
  }
}
extension WorkoutCatalog {
  init(from decoder: Decoder) throws {
    try rejectUnknownFields(decoder, allowed: ["schemaVersion", "workouts", "packs"])
    let c = try decoder.container(keyedBy: CodingKeys.self)
    schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
    workouts = try c.decode([WorkoutSpec].self, forKey: .workouts)
    packs = try c.decode([CatalogPack].self, forKey: .packs)
  }
}
