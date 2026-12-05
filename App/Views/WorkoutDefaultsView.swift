import SwiftUI

struct WorkoutDefaultsView: View {
    @Environment(LibraryStore.self) private var store
    @State private var error: String?
    var body: some View {
        Form {
            Section { Text("Starting settings for new workouts. Your saved workouts keep their current units and goals.").font(.subheadline).foregroundStyle(.secondary) }
                Section("Distance units & pool") {
                    ForEach(Sport.allCases.filter(\.supportsDistance)) { sport in
                        Picker(sport.title, selection: unitBinding(for: sport)) {
                            ForEach(sport == .swimming ? [.yards, .meters] : DistanceUnit.allCases) { unit in
                                Text(unit.rawValue.capitalized).tag(unit)
                            }
                        }.accessibilityIdentifier("defaultUnit-\(sport.rawValue)")
                    }
                    Picker("Default pool length", selection: Binding(get: { store.workoutDefaults.poolLength }, set: { length in
                        var defaults = store.workoutDefaults; defaults.poolLength = length; save(defaults)
                    })) {
                        ForEach([25.0, 50.0], id: \.self) { length in
                            Text("\(length.formatted()) \(store.workoutDefaults.unit(for: .swimming).symbol)").tag(length)
                        }
                    }.accessibilityIdentifier("defaultPoolLength")
                }
        }
        .scrollContentBackground(.hidden)
        .background(AppTheme.background)
        .tint(AppTheme.accent)
        .navigationTitle("Workout defaults").navigationBarTitleDisplayMode(.inline)
        .alert("Couldn’t save defaults", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK") { error = nil }
        } message: { Text(error ?? "") }
    }
    private func unitBinding(for sport: Sport) -> Binding<DistanceUnit> {
        Binding(get: { store.workoutDefaults.unit(for: sport) }, set: { unit in
            var defaults = store.workoutDefaults; defaults.units[sport.rawValue] = unit; save(defaults)
        })
    }
    private func save(_ defaults: WorkoutDefaults) {
        do { try store.saveDefaults(defaults) } catch { self.error = error.localizedDescription }
    }
}
