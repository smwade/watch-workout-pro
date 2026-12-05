import SwiftUI

struct WorkoutEditor: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State var workout: WorkoutSpec
    var onSave: ((WorkoutSpec) -> Void)? = nil
    @State private var error: String?
    @State var smartGenerationID: UUID? = nil
    @State private var reordering = false
    @State private var activityMessage: String?
    @State private var showingSettings = false
    var body: some View {
        NavigationStack {
            Form {
                Group {
                    if workout.kind != .swimBikeRun { activitySection }
                    Section("Structure") {
                        Picker("Format", selection: Binding(get: { workout.kind }, set: changeKind)) {
                            ForEach(WorkoutKind.allCases) { Text($0.title).tag($0) }
                        }.accessibilityIdentifier("workoutKind")
                        if workout.kind == .swimBikeRun { Text("Add swim, bike, and run activities in order. Set the location for each leg below.").font(.caption).foregroundStyle(.secondary) }
                        if workout.kind == .singleGoal || workout.kind == .pacer { Text("This workout’s name stays in the app; Apple Workout displays its goal.").font(.caption).foregroundStyle(.secondary) }
                    }
                    Section("Workout") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Name").font(.caption).foregroundStyle(.secondary)
                            TextField("Workout name", text: $workout.name)
                                .font(.headline).accessibilityIdentifier("workoutName")
                        }.padding(.vertical, 3)
                        if workout.kind != .swimBikeRun {
                        if workout.kind != .custom || WorkoutCapabilities.goals(for: workout.sport, indoor: workout.indoor).contains(.distance) {
                            Picker("Distance units", selection: Binding(get: { workout.unit }, set: changeUnit)) {
                                ForEach(workout.sport == .swimming ? [.meters, .yards] : DistanceUnit.allCases) { Text($0.symbol).tag($0) }
                            }.accessibilityIdentifier("distanceUnits")
                        }
                        Button("Default units & pool settings") { showingSettings = true }
                            .accessibilityIdentifier("editorDefaults")
                        Picker("Location", selection: Binding(get: { workout.resolvedLocation }, set: { workout.location = $0; workout.indoor = $0 == .indoor })) {
                            ForEach(WorkoutLocation.allCases) { Text($0.rawValue.capitalized).tag($0) }
                        }
                        if workout.sport == .swimming {
                            if workout.kind == .singleGoal { Picker("Swimming location", selection: $workout.swimmingLocation) { ForEach(SwimmingLocation.allCases) { Text($0.rawValue).tag($0) } } }
                            HStack { Text("Pool length"); Spacer(); TextField("Length", value: $workout.poolLength, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80); Text(workout.unit.symbol).foregroundStyle(.secondary) }
                        }
                    }
                    }
                    if let activityMessage { Section { Label(activityMessage, systemImage: "info.circle").font(.footnote).foregroundStyle(.secondary) } }
                    if workout.sport.isStrength { Section { Text("Use timed exercise steps, or open steps with rep cues in the name. Advance open steps manually on your watch. Reps and lifted weight aren’t recorded by this app.").font(.footnote).foregroundStyle(.secondary) } }
                    if workout.kind == .custom {
                    Section("Warmup") {
                        if workout.warmup != nil {
                            StepEditor(step: Binding(get: { workout.warmup ?? .init() }, set: { workout.warmup = $0 }), sport: workout.sport, unit: workout.unit, indoor: workout.indoor, showRole: false)
                                .swipeActions { Button("Remove", role: .destructive) { workout.warmup = nil } }
                        } else {
                            addAction("Add warmup", icon: "plus.circle.fill") {
                                workout.warmup = .init(name: "Easy warmup", value: workout.sport == .swimming ? 200 : 600, goalForSport: workout.sport)
                            }
                        }
                    }
                    ForEach($workout.blocks) { $block in
                        Section {
                            Stepper(value: $block.repeats, in: 1...100) {
                                HStack {
                                    Text("Rounds")
                                    Spacer()
                                    Text("\(block.repeats)").monospacedDigit().foregroundStyle(.secondary)
                                }
                            }.accessibilityValue("\(block.repeats) rounds")
                            ForEach($block.steps) { $step in
                                StepEditor(step: $step, sport: workout.sport, unit: workout.unit, indoor: workout.indoor, initiallyExpanded: workout.blocks.count == 1 && block.steps.count == 1 && !store.state.workouts.contains(where: { $0.id == workout.id }))
                            }
                            .onDelete { block.steps.remove(atOffsets: $0) }
                            .onMove { block.steps.move(fromOffsets: $0, toOffset: $1) }
                            let actionLayout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 16))
                            actionLayout {
                                addAction("Add work step", icon: "plus.circle.fill") {
                                    block.steps.append(.init(name: "Work", value: workout.sport == .swimming ? 100 : 180, goalForSport: workout.sport))
                                }
                                if !typeSize.isAccessibilitySize { Divider().frame(height: 24) }
                                addAction("Add rest", icon: "pause.circle.fill") {
                                    block.steps.append(.init(name: "Rest", role: .recovery, goal: .time, value: 20))
                                }
                            }.buttonStyle(.borderless)
                        } header: {
                            blockHeader(id: block.id)
                        }
                    }
                    Section {
                        addAction("Add set", icon: "plus.rectangle.on.rectangle") {
                            workout.blocks.append(.init(steps: [.init(name: "Work", value: workout.sport == .swimming ? 100 : 180, goalForSport: workout.sport)]))
                        }
                        Button {
                            withAnimation { reordering.toggle() }
                        } label: {
                            Label(reordering ? "Done reordering" : "Reorder steps", systemImage: reordering ? "checkmark.circle.fill" : "arrow.up.arrow.down")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(reordering ? workout.sport.color : .secondary)
                                .padding(.vertical, 3)
                        }
                    }
                    Section("Cooldown") {
                        if workout.cooldown != nil {
                            StepEditor(step: Binding(get: { workout.cooldown ?? .init() }, set: { workout.cooldown = $0 }), sport: workout.sport, unit: workout.unit, indoor: workout.indoor, showRole: false)
                                .swipeActions { Button("Remove", role: .destructive) { workout.cooldown = nil } }
                        } else {
                            addAction("Add cooldown", icon: "plus.circle.fill") {
                                workout.cooldown = .init(name: "Easy cooldown", value: workout.sport == .swimming ? 100 : 300, goalForSport: workout.sport)
                            }
                        }
                    }
                    } else {
                        WorkoutKindEditor(workout: $workout)
                    }
                    Section("Notes") {
                        TextField("Anything to remember", text: $workout.notes, axis: .vertical).lineLimit(3...6)
                        Text("Notes stay in this app. Step names are sent to Apple Workout.").font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("validationError") } }
                }.listRowBackground(AppTheme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .environment(\.editMode, .constant(reordering ? .active : .inactive))
            .sheet(isPresented: $showingSettings) { NavigationStack { WorkoutDefaultsView().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showingSettings = false } } } } }
            .navigationTitle(store.state.workouts.contains(where: { $0.id == workout.id }) ? "Edit workout" : smartGenerationID != nil ? "Review workout" : "Create workout").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { do { _ = try workout.applePlan(); if let smartGenerationID { _ = try store.saveSmartWorkout(workout, generationID: smartGenerationID) } else { try store.save(workout) }; onSave?(workout); dismiss() } catch { self.error = error.localizedDescription } }.fontWeight(.semibold).accessibilityIdentifier("saveWorkout")
                }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
            }
        }
    }
    private func changeKind(_ kind: WorkoutKind) {
        if workout.name == workout.sport.defaultWorkoutName || workout.name == "New multisport" { workout.name = kind == .swimBikeRun ? "New multisport" : workout.sport.defaultWorkoutName }
        workout.kind = kind
        workout.blocks = []; workout.warmup = nil; workout.cooldown = nil
        workout.goal = nil; workout.pacerDistance = nil; workout.pacerTime = nil; workout.activities = []
        switch kind {
        case .custom: workout.blocks = [.init(steps: [.init(goal: .time, value: 300)])]
        case .singleGoal: workout.goal = .init(name: "Goal", goal: .time, value: 1800)
        case .pacer: workout.sport = .running; workout.pacerDistance = 5; workout.unit = .kilometers; workout.pacerTime = 1800
        case .swimBikeRun: workout.activities = [.init(), .init(sport: .cycling), .init(sport: .running)]
        }
        activityMessage = "Workout type changed. Review the new prescription before saving."
    }
    private func blockHeader(id: UUID) -> some View {
        let number = (workout.blocks.firstIndex(where: { $0.id == id }) ?? 0) + 1
        return HStack {
            Text("Set \(number)")
            Spacer()
            Menu {
                Button("Remove set", systemImage: "trash", role: .destructive) { workout.blocks.removeAll { $0.id == id } }
            } label: {
                Image(systemName: "ellipsis").font(.body.weight(.semibold)).frame(width: 44, height: 36).contentShape(Rectangle())
            }.accessibilityLabel("Set \(number) options")
        }.textCase(nil)
    }

    private var activitySection: some View {
        Section {
            ActivityPicker(sport: Binding(get: { workout.sport }, set: changeSport), summary: editorSummary, kind: workout.kind)
        }
    }
    private var editorSummary: String {
        let sets = workout.blocks.count == 1 ? "set" : "sets"
        if workout.kind != .custom { return workout.kindSummary }
        return "\(workout.mainMetric) \(workout.metricUnit) · \(workout.blocks.count) \(sets)"
    }
    private func addAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(workout.sport.color)
                Text(title).foregroundStyle(.primary)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func changeSport(_ sport: Sport) {
        let previous = workout.sport
        guard previous != sport else { return }
        workout.sport = sport
        if workout.name == previous.defaultWorkoutName || workout.name == "New swim" { workout.name = sport.defaultWorkoutName }
        workout.indoor = sport.defaultIndoor
        workout.changeDistanceUnit(to: store.workoutDefaults.unit(for: sport))
        if sport == .swimming { workout.poolLength = store.workoutDefaults.poolLength }
        activityMessage = nil
        // Preserve prescriptions; validation explains incompatible goals and alerts.

        warnAboutPoolDistances()
    }

    private func changeUnit(_ unit: DistanceUnit) {
        workout.changeDistanceUnit(to: unit)
        activityMessage = nil
        warnAboutPoolDistances()
    }

    private func warnAboutPoolDistances() {
        guard workout.sport == .swimming else { return }
        let steps = workout.blocks.flatMap(\.steps) + [workout.warmup, workout.cooldown].compactMap { $0 }
        if steps.contains(where: { [.distance, .sendOff].contains($0.goal) && abs($0.value / workout.poolLength - ($0.value / workout.poolLength).rounded()) >= 0.00001 }) {
            activityMessage = "Distances were converted to \(workout.unit.symbol). Adjust swim steps to whole lengths of your \(workout.poolLength.formatted()) \(workout.unit.symbol) pool before saving."
        }
    }


}
extension WorkoutStepSpec {
    init(name: String, value: Double, goalForSport sport: Sport) {
        self.init(name: name, goal: sport == .swimming ? .distance : .time, value: value)
    }
}
struct StepEditor: View {
    @Binding var step: WorkoutStepSpec
    let sport: Sport
    let unit: DistanceUnit
    var indoor: Bool = true
    var showRole = true
    var singleGoal = false
    var initiallyExpanded = false
    @State private var expanded = false
    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Step name", text: $step.name).font(.headline)
                if showRole { Picker("Step", selection: $step.role) { Text("Work").tag(StepRole.work); Text("Recovery").tag(StepRole.recovery) }.pickerStyle(.segmented) }
                Picker("Goal", selection: $step.goal) {
                    ForEach(singleGoal ? GoalKind.allCases : WorkoutCapabilities.goals(for: sport, indoor: indoor)) { Text($0.title).tag($0) }
                }
                if step.goal == .energy { HStack { Text("Energy (kcal)"); TextField("kcal", value: $step.value, format: .number).keyboardType(.decimalPad) } }
                if step.goal == .time { DurationEntry(seconds: $step.value, title: "Duration") }
                if step.goal == .distance || step.goal == .sendOff {
                    HStack {
                        Text("Distance")
                        Spacer()
                        TextField("Distance", value: $step.value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
                        Text(unit.symbol).foregroundStyle(.secondary)
                    }
                }
                if step.goal == .sendOff {
                    DurationEntry(seconds: $step.seconds, title: "Leave every", limit: 86400)
                    Text("Swim and rest share this interval. For 100s on 1:45, enter 1 min and 45 sec.").font(.caption).foregroundStyle(.secondary)
                }
                if step.goal == .open { Text("Advance to the next step manually on your watch.").font(.caption).foregroundStyle(.secondary) }
                if !singleGoal { AlertEditor(step: $step, sport: sport, indoor: indoor) }

            }.padding(.vertical, 12)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: step.role == .recovery ? "pause.circle" : "circle.inset.filled").font(.body).foregroundStyle(step.role == .recovery ? Color.secondary : sport.color)
                VStack(alignment: .leading, spacing: 3) {
                    Text(step.name.isEmpty ? "Untitled step" : step.name).fontWeight(.medium).foregroundStyle(.primary)
                    Text(step.label(unit: unit)).font(.subheadline).foregroundStyle(.secondary)
                }
            }.padding(.vertical, 5)
        }.tint(AppTheme.accent)
            .onAppear { if initiallyExpanded { expanded = true } }
    }
}
struct DurationEntry: View {
    @Binding var seconds: Double
    let title: String
    var limit: Double = 100000
    @Environment(\.dynamicTypeSize) private var typeSize
    private var minutes: Binding<Int> { Binding(get: { Int(DurationInput.bounded(seconds, limit: limit)) / 60 }, set: { seconds = DurationInput.replacingMinutes($0, in: seconds, limit: limit) }) }
    private var remainder: Binding<Int> { Binding(get: { Int(DurationInput.bounded(seconds, limit: limit)) % 60 }, set: { seconds = DurationInput.replacingSeconds($0, in: seconds, limit: limit) }) }
    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(title)
            if !typeSize.isAccessibilitySize { Spacer() }
            HStack(spacing: 6) {
                TextField("Minutes", value: minutes, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(minWidth: 45, idealWidth: 65).accessibilityLabel("\(title) minutes")
                Text("min").foregroundStyle(.secondary)
                TextField("Seconds", value: remainder, format: .number).keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(minWidth: 36, idealWidth: 50).accessibilityLabel("\(title) seconds")
                Text("sec").foregroundStyle(.secondary)
            }
        }
    }
}
