import SwiftUI

/// Choose a starting point before entering the editor. Nothing is saved by choosing a path.
struct CreateWorkoutView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    private struct SourceInput {
        var text = ""
    }
    private enum Route: Identifiable {
        case manual, intelligence, externalAI, photo, importWorkout, review
        case source(SourceInput)
        var id: String {
            switch self {
            case .manual: "manual"
            case .intelligence: "intelligence"
            case .externalAI: "externalAI"
            case .photo: "photo"
            case .importWorkout: "import"
            case .review: "review"
            case .source: "source"
            }
        }
    }
    @State private var route: Route?
    @State private var nextRoute: Route?
    @State private var generated: WorkoutSpec?
    @State private var generationID: UUID?
    @State private var finished = false
    @State private var choosingAI = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(spacing: 12) {
                        choice("Build manually", icon: "slider.horizontal.3", identifier: "createManually") {
                            route = .manual
                        }
                        choice("Create with AI", icon: "sparkles", identifier: "createWithAI") {
                            choosingAI = true
                        }
                        choice("Photo or video", icon: "photo", identifier: "createFromPhoto") {
                            route = .photo
                        }
                        choice("Paste text or import a file", icon: "doc.on.clipboard", identifier: "createFromImport") {
                            route = .importWorkout
                        }
                    }
                }.padding(24).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            }
            .background(AppTheme.background)
            .navigationTitle("Add a workout").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() }.accessibilityIdentifier("closeWorkoutCreation") } }
            .navigationDestination(isPresented: $choosingAI) {
                ScrollView {
                    VStack(spacing: 12) {
                        choice("Apple Intelligence", icon: "sparkles", identifier: "createWithAppleIntelligence", subtitle: "Describe your workout and create it on your iPhone.") {
                            route = .intelligence
                        }
                        choice("Create with your AI", icon: "bubble.left.and.bubble.right", identifier: "createWithYourAI", subtitle: "Copy a prompt for ChatGPT, Claude, or another AI, then paste its reply or import a file.") {
                            route = .externalAI
                        }
                    }.padding(24).frame(maxWidth: 680).frame(maxWidth: .infinity)
                }
                .background(AppTheme.background)
                .navigationTitle("Create with AI").navigationBarTitleDisplayMode(.inline)
            }
            .sheet(item: $route, onDismiss: advance) { route in
                switch route {
                case .manual:
                    WorkoutEditor(workout: store.newWorkout(), onSave: { _ in finished = true })
                case .intelligence:
                    OnDeviceWorkoutView(context: store.newWorkout(), input: .description, onGenerated: reviewGenerated)
                case .externalAI:
                    ImportView(showsInstructions: true, onSaved: { finished = true })
                case .photo:
                    OnDeviceWorkoutView(context: store.newWorkout(), input: .photo, onGenerated: reviewGenerated)
                case .source(let source):
                    OnDeviceWorkoutView(context: store.newWorkout(), input: .text, initialSource: source.text, onGenerated: reviewGenerated)
                case .importWorkout:
                    ImportView(showsInstructions: false, onSaved: { finished = true }, onInterpret: { text in
                        nextRoute = .source(.init(text: text))
                    })
                case .review:
                    if let generated {
                        WorkoutEditor(workout: generated, onSave: { _ in finished = true }, smartGenerationID: generationID)
                    }
                }
            }
        }.tint(AppTheme.accent)
    }
    private func reviewGenerated(_ workout: WorkoutSpec) {
        generated = workout; generationID = UUID(); nextRoute = .review
    }
    private func advance() {
        if finished { dismiss() }
        else if let nextRoute { self.nextRoute = nil; route = nextRoute }
    }
    private func choice(_ title: String, icon: String, identifier: String, subtitle: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: icon).font(.title2).foregroundStyle(AppTheme.accent).frame(width: 30)
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary).padding(.top, 5)
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                .contentShape(RoundedRectangle(cornerRadius: 18))
        }.buttonStyle(.plain).accessibilityIdentifier(identifier)
    }
}
