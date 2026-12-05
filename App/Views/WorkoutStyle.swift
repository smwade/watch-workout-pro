import SwiftUI
import UIKit

/// Shared palette; Observation tracks the selection in every view using these colors.
@MainActor enum AppTheme {
    static var background: Color { AppearancePreferences.shared.theme.background }
    static var surface: Color { AppearancePreferences.shared.theme.surface }
    static var raised: Color { AppearancePreferences.shared.theme.raised }
    static var accent: Color { AppearancePreferences.shared.theme.accent }
    static var onAccent: Color { adaptive(0xFFFFFF, 0x17121F) }
    static var outline: Color { AppearancePreferences.shared.theme.outline }

    nonisolated static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }
}

/// Keeps native pill styling while giving action labels a little more breathing room.
struct WorkoutActionButtonStyle: PrimitiveButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        let button = Button(role: configuration.role, action: configuration.trigger) {
            configuration.label.padding(.horizontal, 4).padding(.vertical, 3)
        }
        if prominent {
            button.buttonStyle(.borderedProminent)
        } else {
            button.buttonStyle(.bordered)
        }
    }
}

extension Sport {
    var color: Color {
        switch self {
        case .swimming: AppTheme.adaptive(0x126BCC, 0x78B1FF)
        case .running: AppTheme.adaptive(0x267D3D, 0x7CD293)
        case .cycling, .walking, .hiking: AppTheme.adaptive(0x137B71, 0x6ACFB9)
        case .strength, .functionalStrength, .core: AppTheme.adaptive(0x7751B8, 0xBAA1F0)
        case .hiit, .boxing, .kickboxing, .jumpRope: AppTheme.adaptive(0xAD541A, 0xE9AB79)
        case .yoga, .pilates, .flexibility, .cooldown: AppTheme.adaptive(0x656AA2, 0xB0B5E4)
        default: AppTheme.adaptive(0x0C798E, 0x6CC7D8)
        }
    }
    var shortTitle: String { self == .swimming ? "Swim" : title }
}
extension WorkoutSpec {
    var timedSeconds: Double {
        if kind == .pacer { return pacerTime ?? 0 }
        if kind == .singleGoal { return goal?.goal == .time ? goal!.value : 0 }
        func seconds(_ step: WorkoutStepSpec) -> Double {
            switch step.goal { case .time: step.value; case .sendOff: step.seconds; default: 0 }
        }
        return (warmup.map(seconds) ?? 0) + blocks.reduce(0) { total, block in total + Double(block.repeats) * block.steps.reduce(0) { $0 + seconds($1) } } + (cooldown.map(seconds) ?? 0)
    }
    var hasOpenSteps: Bool { allSteps.contains { $0.goal == .open } }
    var energy: Double {
        if kind == .singleGoal { return goal?.goal == .energy ? goal!.value : 0 }
        return (warmup?.goal == .energy ? warmup!.value : 0) + (cooldown?.goal == .energy ? cooldown!.value : 0) + blocks.reduce(0) { total, block in total + Double(block.repeats) * block.steps.filter { $0.goal == .energy }.reduce(0) { $0 + $1.value } }
    }
    var mainMetric: String {
        if kind == .swimBikeRun { return activities.count.formatted() }
        if kind == .singleGoal, goal?.goal == .energy { return goal!.value.formatted() }
        if kind == .singleGoal, goal?.goal == .open { return "Open" }
        if distance > 0 { return distance.formatted(.number.precision(.fractionLength(0...1))) }
        if energy > 0 && timedSeconds == 0 && !hasOpenSteps { return energy.formatted() }
        if hasOpenSteps { return blocks.reduce(0) { $0 + $1.repeats }.formatted() }
        return (timedSeconds / 60).formatted(.number.precision(.fractionLength(0...1)))
    }
    var metricUnit: String {
        if kind == .swimBikeRun { return "activities" }
        if kind == .singleGoal, goal?.goal == .energy { return "kcal" }
        if kind == .singleGoal, goal?.goal == .open { return "goal" }
        if distance == 0 && energy > 0 && timedSeconds == 0 && !hasOpenSteps { return "kcal" }
        return distance > 0 ? unit.symbol : hasOpenSteps ? "rounds" : "min"
    }
    var setPreview: String {
        blocks.map { block in
            let first = block.steps.first
            let detail = first.map { $0.label(unit: unit) } ?? ""
            return block.repeats > 1 ? "\(block.repeats) × \(detail)" : detail
        }.joined(separator: "  /  ")
    }
}
struct WorkoutProfile: View {
    let workout: WorkoutSpec
    var compact = false
    var styleOverride: WorkoutPreviewStyle?
    @AppStorage(WorkoutPreviewStyle.preferenceKey, store: WorkoutPreviewPreferences.defaults)
    private var selectedStyle = WorkoutPreviewStyle.effortBlocks.rawValue
    private var style: WorkoutPreviewStyle { styleOverride ?? WorkoutPreviewStyle(rawValue: selectedStyle) ?? .effortBlocks }

    var body: some View {
        let data = WorkoutPreviewData(workout: workout)
        Canvas { context, size in
            let marks = data.marks(style: style, width: size.width, compact: compact)
            let baseline = size.height - 1
            let color = workout.sport.color
            if style == .effortRibbon, let first = marks.first, let last = marks.last {
                var outline = Path()
                outline.move(to: CGPoint(x: first.x, y: baseline - first.height * baseline))
                for mark in marks {
                    let y = baseline - mark.height * baseline
                    outline.addLine(to: CGPoint(x: mark.x, y: y))
                    outline.addLine(to: CGPoint(x: mark.x + mark.width, y: y))
                }
                var area = outline
                area.addLine(to: CGPoint(x: last.x + last.width, y: baseline))
                area.addLine(to: CGPoint(x: first.x, y: baseline))
                area.closeSubpath()
                context.fill(area, with: .color(color.opacity(0.18)))
                context.stroke(outline, with: .color(color.opacity(0.85)), lineWidth: compact ? 1.25 : 2)
            } else {
                for mark in marks {
                    let height = mark.height * baseline
                    let y = style == .phaseBeads ? (size.height - height) / 2 : baseline - height
                    let rect = CGRect(x: mark.x, y: y, width: mark.width, height: height)
                    let radius = style == .phaseBeads ? min(height / 2, mark.width / 2) : min(3, mark.width / 3)
                    let path = Path(roundedRect: rect, cornerRadius: radius)
                    if style == .phaseBeads && mark.open {
                        context.stroke(path, with: .color(color.opacity(0.85)), lineWidth: 1)
                    } else {
                        context.fill(path, with: .color(color.opacity(mark.recovery ? 0.3 : 0.85)))
                    }
                }
            }
        }
        .frame(width: compact ? 116 : nil, height: compact ? 18 : 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(style.title) workout preview. \(data.basis.rawValue). Heights are illustrative.")
        .accessibilityIdentifier("workoutProfile-\(style.rawValue)")
    }
}

struct WorkoutPreviewSettingsView: View {
    @AppStorage(WorkoutPreviewStyle.preferenceKey, store: WorkoutPreviewPreferences.defaults)
    private var selectedStyle = WorkoutPreviewStyle.effortBlocks.rawValue
    private var sample: WorkoutSpec {
        WorkoutExamples.all.first { $0.name == "Progression Run" } ?? WorkoutSpec.new(for: .running)
    }
    var body: some View {
        List {
            Section {
                ForEach(WorkoutPreviewStyle.allCases) { style in
                    Button {
                        selectedStyle = style.rawValue
                    } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(style.title).font(.headline).foregroundStyle(.primary)
                                if style == .effortBlocks { Text("Default").font(.caption).foregroundStyle(.secondary) }
                                Spacer()
                                if selectedStyle == style.rawValue {
                                    Image(systemName: "checkmark").foregroundStyle(AppTheme.accent)
                                }
                            }
                            Text(style.detail).font(.subheadline).foregroundStyle(.secondary)
                            WorkoutProfile(workout: sample, styleOverride: style).accessibilityHidden(true)
                        }.padding(.vertical, 6).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("previewStyle-\(style.rawValue)")
                    .accessibilityValue(selectedStyle == style.rawValue ? "Selected" : "")
                }
            } footer: {
                Text("Previews illustrate the workout’s structure, not measured effort. Mixed units and open steps use symbolic spacing. Applies to workout cards, details, and share previews.")
            }
        }
        .scrollContentBackground(.hidden).background(AppTheme.background)
        .navigationTitle("Workout previews").navigationBarTitleDisplayMode(.inline)
    }
}
struct ActivityBadge: View {
    let sport: Sport
    var body: some View {
        Image(systemName: sport.icon).font(.title2.weight(.medium))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .foregroundStyle(sport.color).frame(width: 48, height: 50)
            .background(sport.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityHidden(true)
    }
}

struct ExampleWorkoutCard: View {
    let workout: WorkoutSpec
    var body: some View { SavedWorkoutCard(workout: workout) }
}

struct SavedWorkoutCard: View {
    let workout: WorkoutSpec
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var typeSize
    private var hasStructure: Bool { workout.warmup != nil || workout.cooldown != nil || !workout.blocks.isEmpty || workout.kind != .custom }
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ActivityBadge(sport: workout.sport)
            VStack(alignment: .leading, spacing: 5) {
                Text(workout.name).font(.headline.weight(.semibold)).foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(workout.mainMetric) \(workout.metricUnit)").font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                Text(workout.kind == .swimBikeRun ? "Multisport" : workout.sport.title).font(.caption).foregroundStyle(.secondary)
                if hasStructure && !typeSize.isAccessibilitySize {
                    WorkoutProfile(workout: workout, compact: true).padding(.top, 5).accessibilityHidden(true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 12) {
                if workout.favorite { Image(systemName: "star.fill").font(.caption).foregroundStyle(.orange) }
                if showsChevron { Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary) }
            }.padding(.top, 5)
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(AppTheme.outline.opacity(0.5), lineWidth: 0.5) }
            .contentShape(RoundedRectangle(cornerRadius: 18))
    }
}
