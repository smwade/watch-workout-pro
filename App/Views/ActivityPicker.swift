import SwiftUI

struct ActivityPicker: View {
    @Binding private var selection: Sport?
    private let allowsAutomatic: Bool
    private var kind: WorkoutKind = .custom
    private var summary: String? = nil
    @State private var choosing = false
    @Environment(\.dynamicTypeSize) private var typeSize

    init(sport: Binding<Sport>, summary: String? = nil, kind: WorkoutKind = .custom) {
        self.kind = kind
        self.summary = summary
        _selection = Binding(get: { sport.wrappedValue }, set: { if let value = $0 { sport.wrappedValue = value } })
        allowsAutomatic = false
    }
    init(selection: Binding<Sport?>) {
        _selection = selection
        allowsAutomatic = true
    }
    var body: some View {
        Button { choosing = true } label: {
            HStack(alignment: .center, spacing: 14) {
                if !typeSize.isAccessibilitySize {
                    Image(systemName: selection?.icon ?? "sparkles")
                        .font(.title2).foregroundStyle(selection?.color ?? AppTheme.accent)
                        .frame(width: 44, height: 44)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Activity").font(.subheadline).foregroundStyle(.secondary)
                    Text(selection?.title ?? "Choose from description")
                        .font(.title3.weight(.semibold)).foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let summary { Text(summary).font(.subheadline).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.body.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(minHeight: 64).padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Activity")
        .accessibilityValue(selection?.title ?? "Choose from description")
        .accessibilityHint("Opens the activity chooser")
        .accessibilityIdentifier(allowsAutomatic ? "aiWorkoutType" : "chooseActivity")
        .sheet(isPresented: $choosing) { ActivitySelection(sport: $selection, allowsAutomatic: allowsAutomatic, kind: kind) }
    }
}
private struct ActivitySelection: View {
    @Binding var sport: Sport?
    let allowsAutomatic: Bool
    let kind: WorkoutKind
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    private var groups: [(String, [Sport])] {
        let strength: [Sport] = [.strength, .functionalStrength, .hiit, .core, .mixedCardio]
        let common: [Sport] = [.running, .cycling, .swimming, .walking]
        let endurance: [Sport] = [.hiking, .rowing, .elliptical, .stairClimbing, .jumpRope]
        let movement: [Sport] = [.yoga, .pilates, .boxing, .kickboxing, .dance, .flexibility, .cooldown, .other]
        return [("Common activities", common), ("Strength & intervals", strength), ("Endurance", endurance), ("Movement & mobility", movement)].map { title, values in
            (title, values.filter { WorkoutCapabilities.sports(for: kind).contains($0) && (search.isEmpty || $0.title.localizedCaseInsensitiveContains(search) || $0.rawValue.localizedCaseInsensitiveContains(search)) })
        }
    }
    var body: some View {
        NavigationStack {
            List {
                if allowsAutomatic && search.isEmpty {
                    Section {
                        Button { sport = nil; dismiss() } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "sparkles").foregroundStyle(AppTheme.accent).frame(width: 28)
                                Text("Choose from description").foregroundStyle(.primary)
                                Spacer()
                                if sport == nil { Image(systemName: "checkmark").foregroundStyle(.tint) }
                            }.frame(minHeight: 44).padding(.vertical, 5)
                        }.accessibilityIdentifier("activity-automatic")
                            .accessibilityAddTraits(sport == nil ? .isSelected : [])
                    }.listRowBackground(AppTheme.surface)
                }
                ForEach(groups, id: \.0) { title, activities in
                    if !activities.isEmpty {
                        Section(title) {
                            ForEach(activities) { activity in
                                Button { sport = activity; dismiss() } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: activity.icon).foregroundStyle(activity.color).frame(width: 28)
                                        Text(activity.title).foregroundStyle(.primary)
                                        Spacer()
                                        if activity == sport { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                    }.frame(minHeight: 44).padding(.vertical, 5)
                                }.listRowBackground(AppTheme.surface).accessibilityIdentifier("activity-\(activity.rawValue)")
                                    .accessibilityAddTraits(activity == sport ? .isSelected : [])
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .navigationTitle("Choose activity").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Find an activity")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
