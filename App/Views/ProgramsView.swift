import SwiftUI
import UniformTypeIdentifiers

extension WorkoutCatalog: Transferable {
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { value in
      var file = value
      file.schemaVersion = 2
      return try JSONEncoder().encode(file)
    }
      .suggestedFileName { ($0.packs.first?.name ?? "Workout pack") + ".json" }
  }
  static func collection(_ collection: WorkoutCollection) -> Self {
    let slots = collection.workouts.map { CatalogSlot(id: $0.id, workoutID: $0.id) }
    let pack = CatalogPack(
      id: collection.id, kind: .collection, name: collection.name, author: "", summary: "",
      slots: slots)
    return .init(workouts: collection.workouts, packs: [pack])
  }
}

private let dayNames = [
  "Any day", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday",
]

struct ProgramsView: View {
  var embedded = false
  @Environment(LibraryStore.self) private var store
  @State private var creating = false
  @State private var importing = false
  @State private var error: String?
  private var runs: [ProgramWeek] {
    var seen = Set<UUID>()
    return (store.state.programWeeks ?? []).sorted { $0.start < $1.start }
      .filter { seen.insert($0.runID).inserted }
  }
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 16) {
      ForEach(runs.filter { store.activeProgramRunIDs.contains($0.runID) }) { week in
        NavigationLink("Manage active program: " + week.name) {
          ProgramWeeksView(programID: week.programID, title: week.name, runID: week.runID)
        }
      }
      if (store.state.programs ?? []).isEmpty {
        ContentUnavailableView("Make room for a routine", systemImage: "calendar.badge.clock",
          description: Text("Create a program with fixed days, flexible sessions, or a mix of both. Find ready-made programs in Explore."))
          .listRowBackground(Color.clear)
      }
      ForEach(store.state.programs ?? [], id: \.packs.first?.id) { packet in
        if let pack = packet.packs.first {
          NavigationLink { PackDetail(packet: packet, saved: true) } label: { CatalogPackCard(pack: pack) }.buttonStyle(.plain)
        }
      }
      if runs.contains(where: { !store.activeProgramRunIDs.contains($0.runID) }) {
        DisclosureGroup("Program history") {
          ForEach(runs.filter { !store.activeProgramRunIDs.contains($0.runID) }) { week in
            NavigationLink {
              ProgramWeeksView(programID: week.programID, title: week.name, runID: week.runID)
            } label: {
              VStack(alignment: .leading) {
                Text(week.name)
                Text(week.stopped == true ? "Stopped" : "Completed").font(.caption).foregroundStyle(.secondary)
              }.padding(.vertical, 6)
            }
          }
        }.padding(.top, 12)
      }
      Button("Import a file", systemImage: "square.and.arrow.down") { importing = true }
        .accessibilityLabel("Import program file")
      }.padding(20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
    }
    .scrollContentBackground(.hidden).background(AppTheme.background)
    .navigationTitle(embedded ? "Library" : "My programs")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Create program", systemImage: "plus") { creating = true }
          .accessibilityIdentifier("createProgram")
      }
    }
    .sheet(isPresented: $creating) { ProgramEditor() }
    .sheet(isPresented: $importing) { ImportView(showsInstructions: false) }
    .alert(
      "Program file", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })
    ) {
      Button("OK") {}
    } message: {
      Text(error ?? "")
    }
  }
}

struct ProgramEditor: View {
  @Environment(LibraryStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let original: WorkoutCatalog?
  @State private var name: String
  @State private var slots: [CatalogSlot]
  init(original: WorkoutCatalog? = nil) {
    self.original = original
    _name = State(initialValue: original?.packs.first?.name ?? "")
    _slots = State(initialValue: original?.packs.first?.slots ?? [])
  }
  @State private var choosingWorkout = false
  @State private var workoutQuery = ""
  @State private var week = 1
  @State private var day = 0
  @State private var error: String?
  var workouts: [WorkoutSpec] {
    var seen = Set<UUID>()
    return
      ((original?.workouts ?? []) + store.state.workouts + PublishedCatalog.shared.catalog.workouts)
      .filter { seen.insert($0.id).inserted }
  }
  var body: some View {
    NavigationStack {
      Form {
        TextField("Program name", text: $name)
        Section("Add a session") {
          Stepper("Week \(week)", value: $week, in: 1...52)
          Picker("Day", selection: $day) {
            ForEach(dayNames.indices, id: \.self) { Text(dayNames[$0]).tag($0) }
          }
          Button("Choose workout") {
            workoutQuery = ""
            choosingWorkout = true
          }.disabled(slots.count >= 100)
        }
        ForEach(Set(slots.map(\.week)).sorted(), id: \.self) { number in
          Section("Week \(number)") {
            ForEach(slots.filter { $0.week == number }) { slot in
              VStack(alignment: .leading) {
                Text(workouts.first { $0.id == slot.workoutID }?.name ?? "Workout")
                Text(dayNames[slot.weekday ?? 0]).foregroundStyle(.secondary)
              }.swipeActions {
                Button("Remove", role: .destructive) { slots.removeAll { $0.id == slot.id } }
              }
            }
          }
        }
      }.navigationTitle(original == nil ? "Create program" : "Edit program")
        .sheet(isPresented: $choosingWorkout) {
          NavigationStack {
            List(workouts.filter { workoutQuery.isEmpty || $0.name.localizedCaseInsensitiveContains(workoutQuery) }) { workout in
              Button(workout.name) {
                slots.append(.init(workoutID: workout.id, week: week, weekday: day == 0 ? nil : day))
                choosingWorkout = false
              }
            }.navigationTitle("Choose workout")
              .searchable(text: $workoutQuery, prompt: "Find a workout")
              .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosingWorkout = false } } }
          }
        }
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
          ToolbarItem(placement: .confirmationAction) {
            Button("Save") {
              do {
                let pack = CatalogPack(
                  id: original?.packs.first?.id ?? UUID(), kind: .program, name: name, author: "",
                  summary: original?.packs.first?.summary ?? "", slots: slots)
                try store.keepProgram(
                  WorkoutCatalog(workouts: workouts, packs: [pack]).packet(for: pack),
                  replacing: original != nil)
                dismiss()
              } catch { self.error = error.localizedDescription }
            }.disabled(
              slots.isEmpty || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
        .alert(
          "Couldn’t save",
          isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })
        ) {
          Button("OK") {}
        } message: {
          Text(error ?? "")
        }
    }
  }
}

struct PackDetail: View {
  @Environment(LibraryStore.self) private var store
  @Environment(AppleWorkoutService.self) private var service
  let packet: WorkoutCatalog
  var saved = false
  var publicLink = false
  var onSaved: (() -> Void)? = nil
  @State private var editing = false
  @State private var date = Date()
  @State private var message: String?
  var body: some View {
    if let pack = packet.packs.first {
      List {
        Section {
          if !pack.author.isEmpty { Text("By " + pack.author).font(.headline) }
          if !pack.summary.isEmpty { Text(pack.summary) }
          if saved { Button("Edit program") { editing = true } }
          if publicLink {
            ShareLink(
              "Share public link",
              item: WorkoutSharing.baseURL.appending(path: "c/" + pack.id.uuidString))
          } else {
            ShareLink(item: packet, preview: SharePreview(pack.name)) {
              Label("Share a copy", systemImage: "square.and.arrow.up")
            }
          }
        }
        ForEach(Set(pack.slots.map(\.week)).sorted(), id: \.self) { week in
          Section(pack.kind == .program ? "Week \(week)" : "Workouts") {
            ForEach(pack.slots.filter { $0.week == week }) { slot in
              if let workout = packet.workouts.first(where: { $0.id == slot.workoutID }) {
                NavigationLink {
                  WorkoutDetailView(workoutID: workout.id, example: workout)
                } label: {
                  VStack(alignment: .leading) {
                    Text(workout.name).font(.headline)
                    if pack.kind == .program {
                      Text(dayNames[slot.weekday ?? 0]).foregroundStyle(.secondary)
                    }
                  }
                }
              }
            }
          }
        }
        if !saved {
          Button(pack.kind == .program ? "Save to my programs" : "Save to my collections") {
            perform {
              try store.importPack(packet)
              if let onSaved { onSaved() }
              else { message = "Saved to your library." }
            }
          }
        }
        if pack.kind == .program {
          if let active = (store.state.programWeeks ?? []).first(where: { store.activeProgramRunIDs.contains($0.runID) }) {
            Section("Active program") {
              Text("You can follow one program at a time.")
              NavigationLink("Manage " + active.name) {
                ProgramWeeksView(programID: active.programID, title: active.name, runID: active.runID)
              }
            }
          } else {
          Section("Start program") {
            DatePicker(
              "Week containing", selection: $date, in: Date.now..., displayedComponents: .date)
            let monday = LibraryStore.monday(containing: date)
            Text(
              "Week 1 begins \(monday.formatted(date: .abbreviated, time: .omitted)). Fixed days go on your schedule. Choose a day later for flexible workouts."
            )
            .font(.footnote).foregroundStyle(.secondary)
            Button("Add program to schedule") {
              perform {
                try store.startProgram(packet, weekOf: date)
                message = "Added to Schedule."
                Task { await service.sync(store) }
              }
            }
          }
        }
        }
      }.navigationTitle(pack.name).navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editing) { ProgramEditor(original: packet) }
        .alert(
          "Workout pack",
          isPresented: .init(get: { message != nil }, set: { if !$0 { message = nil } })
        ) {
          Button("OK") {}
        } message: {
          Text(message ?? "")
        }
    }
  }
  private func perform(_ action: () throws -> Void) {
    do { try action() } catch {
      message = error.localizedDescription
    }
  }
}

struct ProgramWeeksView: View {
  var programID: UUID?
  var title = "Program weeks"
  var runID: UUID?
  var body: some View {
    Group {
      if let runID {
        ProgramManagementView(runID: runID, programID: programID)
      } else {
        List { ProgramWeeksContent(programID: programID) }
          .scrollContentBackground(.hidden).background(AppTheme.background)
      }
    }.navigationTitle(title)
  }
}

struct ProgramManagementView: View {
  @Environment(LibraryStore.self) private var store
  @Environment(AppleWorkoutService.self) private var service
  let runID: UUID
  var programID: UUID?
  @State private var shifting = false
  @State private var stopping = false
  @State private var offset = 1
  @State private var error: String?
  var body: some View {
    List {
    Section {
      if store.activeProgramRunIDs.contains(runID) {
        Button("Shift remaining weeks", systemImage: "calendar.badge.clock") { offset = 1; shifting = true }
        Button("Stop program", systemImage: "stop.circle", role: .destructive) { stopping = true }
      } else {
        Text((store.state.programWeeks ?? []).contains { $0.runID == runID && $0.stopped == true } ? "Program stopped" : "Program completed")
          .foregroundStyle(.secondary)
      }
    }
      ProgramWeeksContent(programID: programID, runID: runID)
    }
    .scrollContentBackground(.hidden).background(AppTheme.background)
    .confirmationDialog("Stop this program?", isPresented: $stopping, titleVisibility: .visible) {
      Button("Stop program", role: .destructive) {
        perform { try store.stopProgram(runID: runID) }
      }
    } message: {
      Text("Remove its unfinished scheduled workouts and flexible sessions. Completed sessions, your saved program, and unrelated workouts stay.")
    }
    .sheet(isPresented: $shifting) {
      NavigationStack {
        Form {
          Section {
            Stepper(value: $offset, in: -52...52) {
              Text(offset == 0 ? "No change" : "\(abs(offset)) \(abs(offset) == 1 ? "week" : "weeks") \(offset > 0 ? "later" : "earlier")")
            }.accessibilityIdentifier("programShiftWeeks")
            Text("Move all unfinished sessions by whole weeks, keeping their weekdays. Completed sessions and unrelated workouts stay on their original dates.")
            Button("Apply shift") {
              do {
                try store.shiftProgram(runID: runID, byWeeks: offset)
                shifting = false
                Task { await service.sync(store) }
              } catch { self.error = error.localizedDescription }
            }.disabled(offset == 0)
          }
        }
        .navigationTitle("Shift program")
        .toolbar { Button("Cancel") { shifting = false } }
        .alert("Couldn’t shift program", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
          Button("OK") {}
        } message: { Text(error ?? "") }
      }
    }
    .alert("Program", isPresented: .init(get: { error != nil && !shifting }, set: { if !$0 { error = nil } })) {
      Button("OK") {}
    } message: { Text(error ?? "") }
  }
  private func perform(_ action: () throws -> Void) {
    do { try action(); Task { await service.sync(store) } }
    catch { self.error = error.localizedDescription }
  }
}

struct ProgramWeeksContent: View {
  @Environment(LibraryStore.self) private var store
  var programID: UUID?
  var runID: UUID?
  private var weeks: [ProgramWeek] {
    (store.state.programWeeks ?? []).filter { (programID == nil || $0.programID == programID) && (runID == nil || $0.runID == runID) }
      .sorted { $0.start < $1.start }
  }
  var body: some View {
    Group {
      if weeks.isEmpty {
        ContentUnavailableView("Your program starts here", systemImage: "calendar.badge.clock",
          description: Text("Start a program from Library or Explore. Its sessions will appear in Schedule."))
          .listRowBackground(Color.clear)
      }
      ForEach(weeks) { week in
        Section("\(week.name) · Week \(week.week) · \(week.start.formatted(.dateTime.month().day()))") {
          ForEach(week.sessions) { session in
            ProgramSessionRow(week: week, session: session)
              .listRowBackground(AppTheme.surface)
          }
        }
      }
    }
  }
}

struct ProgramSessionRow: View {
  @Environment(LibraryStore.self) private var store
  @Environment(AppleWorkoutService.self) private var service
  @Environment(\.calendar) private var calendar
  let week: ProgramWeek
  let session: ProgramSession
  var showsProgramName = false
  @State private var error: String?
  var body: some View {
    let entry = store.state.schedule.first { $0.workout.id == session.workout.id }
    VStack(alignment: .leading, spacing: 8) {
      if showsProgramName {
        Text("\(week.name) · Week \(week.week)").font(.caption).foregroundStyle(.secondary)
      }
      NavigationLink {
        WorkoutDetailView(workoutID: session.workout.id, example: session.workout)
      } label: { Text(session.workout.name).font(.headline) }.buttonStyle(.plain)
      if let entry {
        Text(entry.date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(.secondary)
      }
      HStack(spacing: 20) {
        if entry == nil && !session.done && week.stopped != true {
          Menu("Choose day") {
            ForEach(0..<7, id: \.self) { offset in
              let date = calendar.date(byAdding: .day, value: offset, to: week.start)!
              Button(date.formatted(.dateTime.weekday(.wide).day())) {
                perform {
                  try store.schedule(session.workout, on: date)
                  Task { await service.sync(store) }
                }
              }.disabled(date < calendar.startOfDay(for: .now))
            }
          }
        }
        Button(session.done || entry?.complete == true ? "Completed" : week.stopped == true ? "Stopped" : "Mark done") {
          perform { try store.toggleSession(session.id, in: week.id) }
        }.disabled(entry?.complete == true || week.stopped == true).buttonStyle(.borderless)
      }.font(.subheadline)
    }.padding(.vertical, 6)
      .alert("Program", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
        Button("OK") {}
      } message: { Text(error ?? "") }
  }
  private func perform(_ action: () throws -> Void) {
    do { try action() } catch {
      self.error = error.localizedDescription
    }
  }
}

struct PublicPacksList: View {
  var body: some View {
    let catalog = PublishedCatalog.shared.catalog
    List {
      ForEach([CatalogPack.Kind.collection, .program], id: \.self) { kind in
        Section(kind == .collection ? "Collections" : "Programs") {
          ForEach(catalog.packs.filter { $0.kind == kind }) { pack in
            NavigationLink {
              PackDetail(packet: catalog.packet(for: pack), publicLink: true)
            } label: {
              VStack(alignment: .leading) {
                Text(pack.name).font(.headline)
                Text(pack.author).foregroundStyle(.secondary)
              }
            }
          }
        }
      }
    }.navigationTitle("Explore packs")
  }
}

struct PublicPackView: View {
  let id: UUID
  @State private var checked = false
  var body: some View {
    NavigationStack {
      let catalog = PublishedCatalog.shared.catalog
      if let pack = catalog.packs.first(where: { $0.id == id }) {
        PackDetail(packet: catalog.packet(for: pack), publicLink: true)
      } else if checked {
        ContentUnavailableView(
          "Pack unavailable", systemImage: "folder",
          description: Text("Check your connection or ask for an updated link."))
      } else {
        ProgressView()
      }
    }.task {
      await PublishedCatalog.shared.refresh()
      checked = true
    }
  }
}
