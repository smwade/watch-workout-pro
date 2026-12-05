import SwiftUI

/// Calendar arithmetic stays local to the user's calendar and time zone.
enum ScheduleCalendar {
    static func monthStart(containing date: Date, calendar: Calendar) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
    }

    static func days(in month: Date, calendar: Calendar) -> [Date?] {
        let start = monthStart(containing: month, calendar: calendar)
        guard let range = calendar.range(of: .day, in: .month, for: start) else { return [] }
        let leading = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        var result = Array<Date?>(repeating: nil, count: leading)
        result += range.compactMap { calendar.date(byAdding: .day, value: $0 - 1, to: start) }.map(Optional.some)
        result += Array(repeating: nil, count: (7 - result.count % 7) % 7)
        return result
    }

    static func upcoming(_ entries: [ScheduleEntry], today: Date, calendar: Calendar) -> [ScheduleEntry] {
        let start = calendar.startOfDay(for: today)
        return entries.filter { !$0.complete && $0.date >= start }.sorted { $0.date < $1.date }
    }

    static func entries(_ entries: [ScheduleEntry], on date: Date, calendar: Calendar) -> [ScheduleEntry] {
        entries.filter { calendar.isDate($0.date, inSameDayAs: date) }.sorted { $0.date < $1.date }
    }
}

struct ScheduleView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(AppleWorkoutService.self) private var service
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var selecting = false
    @State private var selected: WorkoutSpec?
    @State private var pendingSelection: WorkoutSpec?
    @State private var moving: ScheduleEntry?
    @State private var error: String?
    @State private var presentation: Presentation = .upcoming
    @State private var selectedDate = Date()
    @State private var visibleMonth = Date()

    private enum Presentation: String, CaseIterable { case upcoming = "Upcoming", calendar = "Calendar" }
    private var activeWeeks: [ProgramWeek] {
        var seen = Set<UUID>()
        return (store.state.programWeeks ?? []).sorted { $0.start < $1.start }.filter {
            store.activeProgramRunIDs.contains($0.runID) &&
            $0.sessions.contains { !store.programSessionCompleted($0) } &&
            seen.insert($0.runID).inserted
        }
    }
    private var flexibleWeeks: [ProgramWeek] {
        let today = calendar.startOfDay(for: .now)
        return (store.state.programWeeks ?? []).sorted { $0.start < $1.start }.compactMap { week in
            guard week.stopped != true, store.activeProgramRunIDs.contains(week.runID), week.start <= today, let end = calendar.date(byAdding: .day, value: 7, to: week.start), today < end else { return nil }
            var copy = week
            copy.sessions = week.sessions.filter { session in
                session.weekday == nil && !store.state.schedule.contains { $0.workout.id == session.workout.id }
            }
            return copy.sessions.isEmpty ? nil : copy
        }
    }
    private var entries: [ScheduleEntry] { store.state.schedule.sorted { $0.date < $1.date } }
    private var upcomingEntries: [ScheduleEntry] { ScheduleCalendar.upcoming(entries, today: Date(), calendar: calendar) }
    private var scheduledDays: [Date] { Array(Set(upcomingEntries.map { calendar.startOfDay(for: $0.date) })).sorted() }
    private var selectedDayIsPast: Bool { calendar.startOfDay(for: selectedDate) < calendar.startOfDay(for: Date()) }
    private var selectedEntries: [ScheduleEntry] { ScheduleCalendar.entries(entries, on: selectedDate, calendar: calendar) }
    private var weekdaySymbols: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Schedule view", selection: $presentation) {
                        ForEach(Presentation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented).accessibilityIdentifier("scheduleViewMode")
                }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

                if presentation == .upcoming {
                ForEach(activeWeeks) { week in
                    Section {
                        NavigationLink {
                            ProgramWeeksView(programID: week.programID, title: week.name, runID: week.runID)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("Your program", systemImage: "calendar.badge.clock").font(.subheadline).foregroundStyle(AppTheme.accent)
                                Text(week.name).font(.headline).foregroundStyle(.primary)
                                let completed = week.sessions.filter { session in
                                    session.done || store.state.schedule.contains { $0.workout.id == session.workout.id && $0.complete }
                                }.count
                                Text("Week \(week.week) · \(completed) of \(week.sessions.count) complete").font(.subheadline).foregroundStyle(.secondary)
                                ProgressView(value: Double(completed), total: Double(max(week.sessions.count, 1)))
                            }.padding(.vertical, 8)
                        }.buttonStyle(.plain).listRowBackground(AppTheme.surface).accessibilityIdentifier("activeProgram")
                    }
                }
                if !flexibleWeeks.isEmpty {
                    Section {
                        ForEach(flexibleWeeks) { week in
                            ForEach(week.sessions) { session in
                                ProgramSessionRow(week: week, session: session, showsProgramName: true)
                                    .listRowBackground(AppTheme.surface)
                            }
                        }
                    } header: {
                        Text("Any time this week").textCase(nil).font(.headline).foregroundStyle(.primary)
                    }
                }
                }
                if presentation == .calendar {
                    Section { monthView }.listRowBackground(AppTheme.surface)
                    Section {
                        if selectedEntries.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Nothing scheduled").font(.headline)
                                Text(selectedDayIsPast ? "New workouts can be scheduled from today onward." : "Leave the day open, or add a workout from your library.").font(.subheadline).foregroundStyle(.secondary)
                                Button("Schedule a workout", systemImage: "plus") { selecting = true }.accessibilityIdentifier("calendarAddWorkout").disabled(selectedDayIsPast)
                            }.padding(.vertical, 8).listRowBackground(AppTheme.surface)
                        } else {
                            ForEach(selectedEntries) { entry in scheduleRow(entry) }
                        }
                    } header: {
                        Text(selectedDate.formatted(.dateTime.weekday(.wide).month(.wide).day())).textCase(nil).font(.headline).foregroundStyle(.primary).accessibilityIdentifier("calendarSelectedDay")
                    }
                } else if upcomingEntries.isEmpty && flexibleWeeks.isEmpty {
                    Section {
                        VStack(spacing: 16) {
                            Image(systemName: "calendar.badge.plus").font(.largeTitle).foregroundStyle(AppTheme.accent)
                            Text("Nothing scheduled yet").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                            Text("Add a workout to a date, or start a program from Library or Explore.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                            Button { selecting = true } label: {
                                Text("Schedule a workout").foregroundStyle(AppTheme.onAccent)
                            }.buttonStyle(WorkoutActionButtonStyle(prominent: true))
                        }.frame(maxWidth: .infinity).padding(.vertical, 20).listRowBackground(AppTheme.surface)
                    }
                } else {
                    ForEach(scheduledDays, id: \.self) { day in
                        Section {
                            ForEach(ScheduleCalendar.entries(upcomingEntries, on: day, calendar: calendar)) { entry in scheduleRow(entry) }
                        } header: {
                            Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).textCase(nil)
                        }
                    }
                }

                Section {
                    let syncLayout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                    syncLayout {
                        HStack(spacing: 12) {
                            Image(systemName: "applewatch").font(.title2).foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Watch sync").font(.subheadline.weight(.semibold))
                                Text("Sends upcoming sessions up to Apple’s capacity.").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 4) }
                        Button { Task { await service.sync(store, requestPermission: true) } } label: {
                            HStack {
                                if service.busy { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath").font(.body.weight(.semibold)) }
                                if dynamicTypeSize.isAccessibilitySize { Text("Send upcoming workouts") }
                            }.frame(minWidth: 44, minHeight: 44)
                        }.buttonStyle(WorkoutActionButtonStyle()).disabled(service.busy).accessibilityLabel("Send upcoming workouts")
                    }.padding(.vertical, 3).listRowBackground(AppTheme.surface)
                    if let message = service.message { Text(message).font(.caption).foregroundStyle(.secondary).listRowBackground(AppTheme.surface) }
                    if !store.state.removals.isEmpty { Text("\(store.state.removals.count) removal(s) waiting for Apple. Retry sending to finish.").font(.caption).foregroundStyle(.orange).listRowBackground(AppTheme.surface) }
                } footer: {
                    Text("Open the app regularly to keep your watch up to date.")
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .id(presentation)
            .listSectionSpacing(.custom(20))
            .navigationTitle("Schedule")
            .toolbar {
                if presentation == .calendar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Today") { selectedDate = Date(); visibleMonth = Date() }.accessibilityIdentifier("calendarToday")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { selecting = true } label: { Label("Schedule workout", systemImage: "plus") }
                        .disabled(presentation == .calendar && selectedDayIsPast)
                }
            }
            .refreshable { await service.sync(store) }
            .sheet(isPresented: $selecting, onDismiss: { selected = pendingSelection; pendingSelection = nil }) {
                NavigationStack {
                    List(store.state.workouts) { workout in
                        Button { pendingSelection = workout; selecting = false } label: { Label(workout.name, systemImage: workout.sport.icon) }.listRowBackground(AppTheme.surface)
                    }
                    .scrollContentBackground(.hidden)
                    .background(AppTheme.background)
                    .tint(AppTheme.accent)
                    .overlay { if store.state.workouts.isEmpty { ContentUnavailableView("Save a workout first", systemImage: "square.stack", description: Text("Create or import a workout in Library.")) } }
                    .navigationTitle("Choose workout")
                    .toolbar { Button("Done") { selecting = false } }
                }
            }
            .sheet(item: $selected) { ScheduleSheet(workout: $0, initialDate: presentation == .calendar ? selectedDate : Date()) }
            .sheet(item: $moving) { ScheduleSheet(workout: $0.workout, entry: $0) }
            .alert("Couldn’t update schedule", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) { Button("OK") { error = nil } } message: { Text(error ?? "") }
        }
    }

    private var monthView: some View {
        VStack(spacing: 10) {
            let headerLayout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout())
            headerLayout {
                Text(visibleMonth.formatted(.dateTime.month(.wide).year())).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("calendarMonth")
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                HStack(spacing: 8) {
                    Button { changeMonth(by: -1) } label: { Image(systemName: "chevron.left").font(.body.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.borderless).accessibilityLabel("Previous month").accessibilityIdentifier("previousMonth")
                    Button { changeMonth(by: 1) } label: { Image(systemName: "chevron.right").font(.body.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }.buttonStyle(.borderless).accessibilityLabel("Next month").accessibilityIdentifier("nextMonth")
                }
            }
            monthGrid
        }.padding(.vertical, 6)
    }

    private var monthGrid: some View {
        let days = ScheduleCalendar.days(in: visibleMonth, calendar: calendar)
        let rowCount = days.count / 7
        // An eager, finite-height grid avoids nested lazy collection measurement inside List.
        return VStack(spacing: 4) {
            HStack(spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol).font(.caption.weight(.semibold)).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(.secondary).frame(maxWidth: .infinity).accessibilityHidden(true)
                }
            }.frame(height: 20)
            ForEach(0..<rowCount, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { column in
                        if let date = days[row * 7 + column] {
                            dayCell(date).frame(maxWidth: .infinity).frame(height: 44)
                        } else {
                            Color.clear.frame(maxWidth: .infinity).frame(height: 44).accessibilityHidden(true)
                        }
                    }
                }.frame(height: 44)
            }
        }.frame(height: 20 + CGFloat(rowCount) * 44 + CGFloat(rowCount) * 4)
    }

    private func dayCell(_ date: Date) -> some View {
        let isSelected = calendar.isDate(date, inSameDayAs: selectedDate)
        let isToday = calendar.isDateInToday(date)
        let dayEntries = ScheduleCalendar.entries(entries, on: date, calendar: calendar)
        return Button { selectedDate = date } label: {
            VStack(spacing: 4) {
                Text(calendar.component(.day, from: date).formatted()).font(.body.weight(isSelected || isToday ? .semibold : .regular))
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .foregroundStyle(isSelected ? AppTheme.onAccent : isToday ? AppTheme.accent : .primary)
                    .frame(minWidth: 34, minHeight: 34)
                    .background(isSelected ? AppTheme.accent : isToday ? AppTheme.accent.opacity(0.1) : Color.clear, in: Circle())
                HStack(spacing: 3) {
                    ForEach(Array(dayEntries.prefix(3).enumerated()), id: \.offset) { _, entry in Circle().fill(entry.workout.sport.color).frame(width: 4, height: 4) }
                }.frame(height: 4)
            }.frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(dayEntries.count) \(dayEntries.count == 1 ? "workout" : "workouts")")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier(dayIdentifier(date))
    }

    private func dayIdentifier(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "calendar-day-%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func changeMonth(by offset: Int) {
        let start = ScheduleCalendar.monthStart(containing: visibleMonth, calendar: calendar)
        guard let month = calendar.date(byAdding: .month, value: offset, to: start) else { return }
        visibleMonth = month
        // Keep the agenda and visible month together, preserving the preferred day when possible.
        let day = calendar.component(.day, from: selectedDate)
        let lastDay = calendar.range(of: .day, in: .month, for: month)?.count ?? 1
        selectedDate = calendar.date(byAdding: .day, value: min(day, lastDay) - 1, to: month) ?? month
    }

    private func scheduleRow(_ entry: ScheduleEntry) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: entry.workout.sport.icon).font(.title3).foregroundStyle(entry.workout.sport.color)
                .frame(width: 42, height: 44).background(entry.workout.sport.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 5) {
                Text(entry.workout.name).font(.headline)
                Text(entry.workout.summary).font(.subheadline).foregroundStyle(.secondary)
                Text(entry.status).font(.caption).foregroundStyle(entry.complete ? .green : .secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button("Move", systemImage: "calendar") { moving = entry }.disabled(entry.complete)
                Button("Remove", systemImage: "trash", role: .destructive) { remove(entry) }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 36, height: 44).contentShape(Rectangle())
            }.accessibilityLabel("Options for \(entry.workout.name)")
        }.padding(.vertical, 6)
        .listRowBackground(AppTheme.surface)
        .swipeActions { Button("Remove", role: .destructive) { remove(entry) } }
    }

    private func remove(_ entry: ScheduleEntry) {
        do { try store.removeEntry(entry.id); Task { await service.sync(store) } }
        catch { self.error = error.localizedDescription }
    }
}

struct ScheduleSheet: View {
    @Environment(LibraryStore.self) private var store
    @Environment(AppleWorkoutService.self) private var service
    @Environment(\.dismiss) private var dismiss
    let workout: WorkoutSpec
    var entry: ScheduleEntry?
    var initialDate: Date = Date()
    @State private var date = Date()
    @State private var weekly = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section { Label(workout.name, systemImage: workout.sport.icon); Text(workout.summary).foregroundStyle(.secondary) }
                    DatePicker("Date", selection: $date, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date).datePickerStyle(.graphical)
                    if entry == nil { Toggle("Repeat weekly for 4 weeks", isOn: $weekly) }
                    Section {
                        AppleHealthDisclosureView()
                    }
                    Section {
                        Text("Plan any future date. We send sessions to Apple Workout up to Apple’s capacity; your Watch may show only the next seven days. Background updates depend on iOS. Reopen the app or tap Sync to retry. Workouts never start automatically.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error { Text(error).foregroundStyle(.red) }
                }.listRowBackground(AppTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .navigationTitle(entry == nil ? "Schedule workout" : "Move workout").navigationBarTitleDisplayMode(.inline)
            .onAppear { date = max(entry?.date ?? initialDate, Calendar.current.startOfDay(for: Date())) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save date") {
                        do {
                            if let entry { try store.moveEntry(entry.id, to: date) }
                            else { try store.schedule(workout, on: date, weekly: weekly) }
                            Task { await service.sync(store, requestPermission: true) }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }.accessibilityIdentifier("saveDate")
                }
            }
        }
    }
}
