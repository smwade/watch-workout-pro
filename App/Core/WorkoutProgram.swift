import Foundation

struct ProgramWeek: Codable, Identifiable {
  var id = UUID()
  var enrollmentID: UUID?
  var stopped: Bool?
  var programID: UUID
  var name: String
  var start: Date
  var week: Int
  var sessions: [ProgramSession]
  // Older libraries did not distinguish repeated enrollments.
  var runID: UUID { enrollmentID ?? programID }
}

struct ProgramSession: Codable, Identifiable {
  var id = UUID()
  var workout: WorkoutSpec
  var weekday: Int?
  var done = false
}

extension LibraryStore {
  func programSessionCompleted(_ session: ProgramSession) -> Bool {
    session.done || state.schedule.contains { $0.workout.id == session.workout.id && $0.complete }
  }

  var activeProgramRunIDs: Set<UUID> {
    Set((state.programWeeks ?? []).filter {
      $0.stopped != true && $0.sessions.contains { !programSessionCompleted($0) }
    }.map(\.runID))
  }

  var activeProgramName: String? {
    (state.programWeeks ?? []).first { activeProgramRunIDs.contains($0.runID) }?.name
  }

  func stopProgram(runID: UUID) throws {
    let weeks = (state.programWeeks ?? []).filter { $0.runID == runID && $0.stopped != true }
    guard !weeks.isEmpty else { throw AppError.message("This program is no longer active.") }
    let pending = Set(weeks.flatMap(\.sessions).map { $0.workout.id })
    var next = state
    let removed = next.schedule.filter { pending.contains($0.workout.id) && !$0.complete }
    next.removals.append(contentsOf: removed)
    next.schedule.removeAll { pending.contains($0.workout.id) && !$0.complete }
    for i in next.programWeeks?.indices ?? 0..<0 {
      if next.programWeeks?[i].runID == runID { next.programWeeks?[i].stopped = true }
    }
    try commit(next)
  }

  func shiftProgram(runID: UUID, byWeeks offset: Int) throws {
    guard offset != 0, (-52...52).contains(offset), activeProgramRunIDs.contains(runID) else {
      throw AppError.message("Choose a nonzero shift of up to 52 weeks for an active program.")
    }
    let today = calendar.startOfDay(for: now())
    var next = state
    var result: [ProgramWeek] = []
    for original in state.programWeeks ?? [] {
      guard original.runID == runID, original.stopped != true else { result.append(original); continue }
      let completed = original.sessions.filter { programSessionCompleted($0) }
      let pending = original.sessions.filter { !programSessionCompleted($0) }
      guard !pending.isEmpty else { result.append(original); continue }
      let start = calendar.date(byAdding: .day, value: offset * 7, to: original.start)!
      guard calendar.date(byAdding: .day, value: 7, to: start)! > today else {
        throw AppError.message("The shift puts unfinished sessions in a past week. Choose a later shift.")
      }
      for session in pending {
        let indexes = next.schedule.indices.filter { next.schedule[$0].workout.id == session.workout.id && !next.schedule[$0].complete }
        if indexes.isEmpty, let weekday = session.weekday {
          guard calendar.date(byAdding: .day, value: weekday - 1, to: start)! >= today else {
            throw AppError.message("The shift puts an unfinished workout in the past. Choose a later shift.")
          }
        }
        for i in indexes {
          let old = next.schedule[i]
          let date = calendar.date(byAdding: .day, value: offset * 7, to: old.date)!
          guard date >= today else { throw AppError.message("The shift puts a workout in the past. Choose a later shift.") }
          next.removals.append(old)
          next.schedule[i] = ScheduleEntry(workout: old.workout, date: date)
        }
      }
      if !completed.isEmpty {
        var history = original
        history.sessions = completed
        result.append(history)
      }
      var moved = original
      if !completed.isEmpty { moved.id = UUID() }
      moved.start = start
      moved.sessions = pending
      result.append(moved)
    }
    next.programWeeks = result
    try commit(next)
  }

  func keepProgram(_ packet: WorkoutCatalog, replacing: Bool = false) throws {
    _ = try packet.validated()
    guard packet.packs.count == 1, let pack = packet.packs.first, pack.kind == .program else {
      throw AppError.message("Choose one program to save.")
    }
    var next = state
    var saved = next.programs ?? []
    let copy = packet.packet(for: pack)
    if let index = saved.firstIndex(where: { $0.packs.first?.id == pack.id }) {
      guard replacing else { return }
      saved[index] = copy
    } else {
      saved.append(copy)
    }
    next.programs = saved
    try commit(next)
  }

  static func monday(containing date: Date, calendar: Calendar = .current) -> Date {
    let offset = (calendar.component(.weekday, from: date) + 5) % 7
    return calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: date))!
  }

  func startProgram(_ packet: WorkoutCatalog, weekOf date: Date) throws {
    _ = try packet.validated()
    guard let pack = packet.packs.first, pack.kind == .program else {
      throw AppError.message("Select a program.")
    }
    guard activeProgramRunIDs.isEmpty else {
      throw AppError.message("You already have an active program. Stop or finish it before starting another.")
    }
    let enrollmentID = UUID()
    let start = Self.monday(containing: date, calendar: calendar)
    guard start >= Self.monday(containing: now(), calendar: calendar) else {
      throw AppError.message("Choose this week or a future week.")
    }
    var next = state
    var weeks = next.programWeeks ?? []
    let workouts = Dictionary(uniqueKeysWithValues: packet.workouts.map { ($0.id, $0) })
    var enrollmentWeeks: [ProgramWeek] = []
    for number in Set(pack.slots.map(\.week)).sorted() {
      let monday = calendar.date(byAdding: .day, value: (number - 1) * 7, to: start)!
      var week = ProgramWeek(
        enrollmentID: enrollmentID, programID: pack.id, name: pack.name, start: monday, week: number, sessions: [])
      for slot in pack.slots where slot.week == number {
        var workout = workouts[slot.workoutID]!
        workout.id = UUID()  // Independent occurrence, including repeats of the same workout.
        if let day = slot.weekday {
          let target = calendar.date(byAdding: .day, value: day - 1, to: monday)!
          guard target >= calendar.startOfDay(for: now()) else {
            throw AppError.message("A fixed day has passed. Choose a later start week.")
          }
          next.schedule.append(ScheduleEntry(workout: workout, date: target))
        }
        week.sessions.append(.init(workout: workout, weekday: slot.weekday))
      }
      enrollmentWeeks.append(week)
    }
    weeks.append(contentsOf: enrollmentWeeks)
    next.programWeeks = weeks
    try commit(next)
  }

  func toggleSession(_ id: UUID, in weekID: UUID) throws {
    var next = state
    guard let w = next.programWeeks?.firstIndex(where: { $0.id == weekID }),
      let s = next.programWeeks?[w].sessions.firstIndex(where: { $0.id == id })
    else { return }
    guard next.programWeeks?[w].stopped != true else { throw AppError.message("This program has been stopped.") }
    if next.programWeeks?[w].sessions[s].done == true,
       let runID = next.programWeeks?[w].runID,
       !activeProgramRunIDs.subtracting([runID]).isEmpty {
      throw AppError.message("Stop your active program before reopening a completed program.")
    }
    next.programWeeks?[w].sessions[s].done.toggle()
    try commit(next)
  }
}
