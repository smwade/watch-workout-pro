import SwiftUI

struct WorkoutKindEditor: View {
    @Binding var workout: WorkoutSpec
    var body: some View {
        switch workout.kind {
        case .custom: EmptyView()
        case .singleGoal:
            Section("Goal") {
                StepEditor(step: Binding(get: { workout.goal ?? .init(goal: .open) }, set: { workout.goal = $0 }), sport: workout.sport, unit: workout.unit, indoor: workout.indoor, showRole: false, singleGoal: true, initiallyExpanded: true)
            }
        case .pacer:
            Section("Finish target") {
                TextField("Distance", value: Binding(get: { workout.pacerDistance ?? 0 }, set: { workout.pacerDistance = $0 }), format: .number).keyboardType(.decimalPad)
                Text("Distance in \(workout.unit.symbol)").font(.caption)
                DurationEntry(seconds: Binding(get: { workout.pacerTime ?? 0 }, set: { workout.pacerTime = $0 }), title: "Finish time")
            }
        case .swimBikeRun:
            Section("Activities in order") {
                ForEach(workout.activities.indices, id: \.self) { index in
                    VStack {
                        Picker("Leg \(index + 1)", selection: $workout.activities[index].sport) { ForEach([Sport.swimming, .cycling, .running]) { Text($0.title).tag($0) } }
                        if workout.activities[index].sport == .swimming {
                            Picker("Swimming location", selection: $workout.activities[index].swimmingLocation) { ForEach(SwimmingLocation.allCases) { Text($0.rawValue).tag($0) } }
                        } else {
                            Picker("Location", selection: $workout.activities[index].location) { ForEach(WorkoutLocation.allCases) { Text($0.rawValue.capitalized).tag($0) } }
                        }
                        HStack {
                            if index > 0 { Button("Move up") { workout.activities.swapAt(index, index - 1) } }
                            Spacer()
                            Button("Remove", role: .destructive) { workout.activities.remove(at: index) }
                        }.buttonStyle(.borderless)
                    }
                }
                Button("Add activity") { workout.activities.append(.init(sport: .running)) }
                Text("Apple checks the activity order before saving. Start and advance the workout on your watch.").font(.caption)
            }
        }
    }
}
struct AlertEditor: View {
    @Binding var step: WorkoutStepSpec
    let sport: Sport
    let indoor: Bool
    private var kind: Binding<AlertKind?> {
        Binding(get: { step.alert?.kind ?? (step.heartRateZone != nil ? .heartRateZone : nil) }, set: { kind in
            step.heartRateZone = nil
            step.alert = kind.map(AlertSpec.example)
        })
    }
    var body: some View {
        Picker("Target alert", selection: kind) {
            Text("None").tag(nil as AlertKind?)
            ForEach(AlertKind.allCases) { Text($0.title).tag(Optional($0)) }
        }
        if let current = kind.wrappedValue {
            if !WorkoutCapabilities.alerts(for: sport, indoor: indoor).contains(current) {
                Text("This alert may not be supported for this activity and location. Save checks Apple’s support.").font(.caption).foregroundStyle(.orange)
            }
            if current.isZone {
                Stepper("Zone \(step.alert?.zone ?? step.heartRateZone ?? 2)", value: Binding(get: { step.alert?.zone ?? step.heartRateZone ?? 2 }, set: { value in step.heartRateZone = nil; step.alert = .init(kind: current, zone: value) }), in: 1...(current == .heartRateZone ? 5 : 7))
            } else {
                TextField(current.isRange ? "Lower bound" : "Threshold", value: Binding(get: { step.alert?.value ?? 0 }, set: { step.alert?.value = $0 }), format: .number).keyboardType(.decimalPad)
                if current.isRange { TextField("Upper bound", value: Binding(get: { step.alert?.upper ?? 0 }, set: { step.alert?.upper = $0 }), format: .number).keyboardType(.decimalPad) }
                Picker("Target units", selection: Binding(get: { step.alert?.unit ?? current.units[0] }, set: { step.alert?.unit = $0 })) { ForEach(current.units) { Text($0.title).tag($0) } }
                if current.supportsAverage { Picker("Measurement", selection: Binding(get: { step.alert?.metric ?? .current }, set: { step.alert?.metric = $0 })) { ForEach(AlertMetric.allCases) { Text($0.rawValue.capitalized).tag($0) } } }
                if step.alert?.unit == .secondsPerKilometer || step.alert?.unit == .secondsPerMile { Text("Enter pace in seconds: 5:00 = 300. Range bounds run from faster to slower pace.").font(.caption) }
            }
        }
    }
}
