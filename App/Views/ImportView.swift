import SwiftUI
import UniformTypeIdentifiers

struct ImportView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var initialText = ""
    var embedded = false
    var showsInstructions = true
    var onSaved: (() -> Void)? = nil
    var onInterpret: ((String) -> Void)? = nil
    var connectionAction: (() -> Void)? = nil
    @State private var request = Sport.swimming.sampleRequest
    @State private var sport: Sport = .swimming
    @State private var unit: DistanceUnit = .yards
    @State private var poolLength: Double = 25
    @State private var text = ""
    @State private var reviewedText = ""
    @State private var checkedText = ""
    @State private var preview: [WorkoutSpec] = []
    @State private var pack: WorkoutCatalog?
    @State private var copied = false
    @State private var choosingFile = false
    @State private var error: String?
    @State private var explanation: String?
    @State private var explaining = false
    @State private var readingFile = false
    @State private var fileTask: Task<Void, Never>?
    private var ready: [WorkoutSpec] { !readingFile && text == reviewedText ? preview : [] }
    private var readyPack: WorkoutCatalog? { !readingFile && text == reviewedText ? pack : nil }
    private var validPool: Bool { sport != .swimming || (poolLength.isFinite && poolLength > 0 && poolLength <= 100) }
    private var prompt: String { AIHandoff.prompt(request: request, sport: sport, unit: unit, poolLength: poolLength) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    if showsInstructions {
                    VStack(alignment: .leading, spacing: 12) {

                        Text("Use ChatGPT, Claude, or any AI you like. We’ll give it the instructions, then turn its reply into a workout you can edit and send to your watch.").font(.subheadline).foregroundStyle(.secondary).lineSpacing(3)
                    }
                    if let connectionAction {
                        VStack(alignment: .leading, spacing: 12) {
                            Button(action: connectionAction) { Label("Connect an assistant", systemImage: "link").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8) }.foregroundStyle(AppTheme.onAccent).buttonStyle(WorkoutActionButtonStyle(prominent: true))
                            Text("Set up direct workout delivery, or use the copy-and-paste steps below.").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        stepTitle(1, "Describe your workout")
                        TextField("What would you like to do?", text: $request, axis: .vertical).lineLimit(3...6).padding(16).background(AppTheme.raised, in: RoundedRectangle(cornerRadius: 16)).accessibilityIdentifier("aiRequest")
                        ActivityPicker(sport: $sport)
                            .onChange(of: sport) { previous, current in
                                unit = current == .swimming ? .yards : .meters; copied = false
                                if request == previous.sampleRequest { request = current.sampleRequest }
                            }
                        HStack {
                            if WorkoutCapabilities.goals(for: sport, indoor: sport.defaultIndoor).contains(.distance) { Picker("Distance units", selection: $unit) { ForEach(sport == .swimming ? [.yards, .meters] : DistanceUnit.allCases) { Text($0.symbol).tag($0) } } }
                            if sport == .swimming {
                                Spacer()
                                Text("Pool").foregroundStyle(.secondary)
                                TextField("Length", value: $poolLength, format: .number).keyboardType(.decimalPad).frame(width: 45).multilineTextAlignment(.trailing)
                                Text(unit.symbol).foregroundStyle(.secondary)
                            }
                        }.font(.subheadline)
                        if sport.isStrength { Text("Use time or open steps for each exercise. Rep and weight cues are instructions; advance open steps manually on your watch.").font(.caption).foregroundStyle(.secondary) }
                        if !validPool { Text("Choose a pool length between 1 and 100.").font(.caption).foregroundStyle(.red) }
                    }.modifier(AISectionSurface())
                    VStack(alignment: .leading, spacing: 12) {
                        stepTitle(2, "Ask your AI")
                        Text("Copy the full prompt and paste it into your assistant. It includes your request and everything needed to make a compatible workout.").font(.subheadline).foregroundStyle(.secondary)
                        DisclosureGroup("View prompt and workout format") {
                            Text(prompt)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 8)
                        }.font(.subheadline).accessibilityIdentifier("aiWorkoutFormat")
                        Button {
                            UIPasteboard.general.string = prompt; copied = true
                        } label: { Label("Copy prompt for my AI", systemImage: "doc.on.doc").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8) }
                            .foregroundStyle(AppTheme.onAccent).buttonStyle(WorkoutActionButtonStyle(prominent: true)).accessibilityIdentifier("copyAIPrompt").disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !validPool)
                        if copied { Text("Prompt copied. Switch to your AI, paste, and send. Come back here with its reply.").accessibilityIdentifier("promptCopied").font(.caption).foregroundStyle(.secondary) }
                    }.modifier(AISectionSurface())
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if showsInstructions { stepTitle(3, "Bring the reply back") }
                        Text(showsInstructions ? "Copy the complete JSON reply and paste it below, or save it as a .json file and open it here. Preview before saving to your library." : "Paste workout, collection, or program JSON, or choose a file. Notes can be interpreted with Apple Intelligence.").font(.subheadline).foregroundStyle(.secondary)
                        Button {
                            guard let reply = UIPasteboard.general.string, !reply.isEmpty else { error = "Copy your workout text first, then tap Paste."; return }
                            text = reply; review()
                        } label: { Label(showsInstructions ? "Paste AI reply" : "Paste workout text", systemImage: "doc.on.clipboard").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8) }.buttonStyle(WorkoutActionButtonStyle()).accessibilityIdentifier("pasteAIReply")
                        Button(showsInstructions ? "Open a workout file" : "Choose a file", systemImage: "folder") { choosingFile = true }.font(.subheadline).accessibilityIdentifier("uploadImportFile").disabled(readingFile)

                    }.modifier(AISectionSurface()).disabled(readingFile)
                    if readingFile { ProgressView("Reading instructions…") }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle").font(.subheadline).foregroundStyle(.red).padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.07), in: RoundedRectangle(cornerRadius: 16)).accessibilityIdentifier("importError")
                    }
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, ready.isEmpty, readyPack == nil, let onInterpret {
                        Button("Interpret with Apple Intelligence", systemImage: "sparkles") {
                            onInterpret(text); dismiss()
                        }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).disabled(readingFile || OnDeviceWorkoutAI.unavailableMessage != nil).accessibilityIdentifier("interpretImportedText")
                        if let message = OnDeviceWorkoutAI.unavailableMessage { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    }
                    if let error, OnDeviceWorkoutAI.unavailableMessage == nil {
                        Button(explaining ? "Explaining…" : "Explain with Apple Intelligence", systemImage: "sparkles") {
                            let original = text
                            explaining = true
                            Task { @MainActor in
                                defer { explaining = false }
                                do {
                                    let result = try await ImportDiagnostics.explain(source: original, diagnostic: error)
                                    if text == original && self.error == error { explanation = result }
                                } catch { if text == original { explanation = error.localizedDescription } }
                            }
                        }.disabled(explaining)
                        Text("Correct the source in your other app, then paste or upload it again.").font(.caption).foregroundStyle(.secondary)
                    }
                    if let explanation { Text(explanation).font(.subheadline).textSelection(.enabled) }
                    if let packet = readyPack, let item = packet.packs.first {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(item.kind == .collection ? "Your collection is ready" : "Your program is ready").font(.title2.bold())
                            Text(item.name).font(.headline)
                            Text("\(packet.workouts.count) workouts · \(item.slots.count) sessions").foregroundStyle(.secondary)
                            if !item.summary.isEmpty { Text(item.summary).font(.subheadline) }
                            NavigationLink(item.kind == .collection ? "Review and save collection" : "Review and save program") {
                                PackDetail(packet: packet, onSaved: {
                                    if embedded { text = ""; pack = nil; reviewedText = "" }
                                    onSaved?()
                                    if !embedded { dismiss() }
                                })
                            }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).accessibilityIdentifier("reviewImportPack")
                        }
                    }
                    if !ready.isEmpty {
                        VStack(alignment: .leading, spacing: 16) {
                            Text("Your workout is ready").font(.title2.bold())
                            ForEach(ready) { workout in
                                VStack(alignment: .leading, spacing: 14) {
                                    Label(workout.name, systemImage: workout.sport.icon).font(.headline).foregroundStyle(workout.sport.color)
                                    Text("\(workout.mainMetric) \(workout.metricUnit)").font(.title2.weight(.semibold))
                                    if let goal = workout.goal { StepRow(step: goal, unit: workout.unit) }
                                    if workout.kind == .pacer || workout.kind == .swimBikeRun { Text(workout.kindSummary).font(.body) }
                                    if let warmup = workout.warmup { StepRow(step: warmup, unit: workout.unit) }
                                    ForEach(workout.blocks) { block in
                                        VStack(alignment: .leading, spacing: 6) {
                                            if block.repeats > 1 { Text("Repeat \(block.repeats) times").font(.caption.weight(.semibold)).foregroundStyle(.secondary) }
                                            ForEach(block.steps) { StepRow(step: $0, unit: workout.unit) }
                                        }
                                    }
                                    if let cooldown = workout.cooldown { StepRow(step: cooldown, unit: workout.unit) }
                                    if !workout.notes.isEmpty { Text(workout.notes).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                                    if store.state.workouts.contains(where: { $0.id == workout.id }) { Text("Updates your saved workout. Existing scheduled sessions keep their original steps.").font(.caption).foregroundStyle(.secondary) }
                                }.padding(18).background(AppTheme.raised, in: RoundedRectangle(cornerRadius: 20))
                            }
                            Button("Save \(ready.count) \(ready.count == 1 ? "workout" : "workouts")") {
                                do { try store.importJSON(store.exportJSON(ready)); if embedded { text = ""; preview = []; reviewedText = "" }; onSaved?(); if !embedded { dismiss() } } catch { self.error = error.localizedDescription }
                            }.fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 8).foregroundStyle(AppTheme.onAccent).buttonStyle(WorkoutActionButtonStyle(prominent: true))
                        }.accessibilityIdentifier("importPreview")
                    }
                }.padding(20).frame(maxWidth: 680, alignment: .leading).frame(maxWidth: .infinity)
            }.background(AppTheme.background)
            .tint(AppTheme.accent).scrollDismissesKeyboard(.interactively)
            .navigationTitle(showsInstructions ? "Create with your AI" : "Import").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { if !embedded { Button("Done") { dismiss() } } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }.accessibilityIdentifier("dismissImportKeyboard") }
            }
            .onChange(of: text) { _, _ in
                explanation = nil
                if text != reviewedText { preview = []; pack = nil }
                if text != checkedText { error = nil }
            }
            .onChange(of: prompt) { _, _ in copied = false }
            .onAppear {
                #if DEBUG
                // The UI-test runner cannot write the foreground app's clipboard.
                if ProcessInfo.processInfo.arguments.contains("--uitesting"),
                   let fixture = ProcessInfo.processInfo.environment["WWP_UI_TEST_CLIPBOARD"] {
                    UIPasteboard.general.string = fixture
                }
                #endif
                if !initialText.isEmpty { text = initialText; review() }
            }
            .onDisappear { fileTask?.cancel() }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: showsInstructions ? [.json] : WorkoutSourceReader.contentTypes) { result in
                do {
                    let url = try result.get()
                    readingFile = true; error = nil
                    fileTask?.cancel()
                    fileTask = Task { @MainActor in
                        defer { readingFile = false }
                        do {
                            let extraction = try await WorkoutSourceReader.readSourceFile(url)
                            try Task.checkCancellation()
                            text = extraction.instructions; review()
                        } catch is CancellationError {} catch { self.error = error.localizedDescription }
                    }
                } catch { self.error = error.localizedDescription }
            }
        }
    }
    private func stepTitle(_ number: Int, _ title: String) -> some View {
        HStack(spacing: 10) {
            Text("\(number)").font(.caption.weight(.semibold)).foregroundStyle(AppTheme.accent).frame(width: 28, height: 28).background(AppTheme.accent.opacity(0.1), in: Circle())
            Text(title).font(.headline)
        }
    }
    private func review() {
        preview = []; pack = nil
        checkedText = text
        explanation = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !showsInstructions && onInterpret != nil && !trimmed.isEmpty && !trimmed.hasPrefix("{") && !trimmed.hasPrefix("[") && !trimmed.contains("```") {
            preview = []; error = nil
            return
        }
        do {
            switch try WorkoutFile.review(text) {
            case .workouts(let bundle):
                for workout in bundle.workouts {
                    do { _ = try workout.applePlan() }
                    catch { throw AppError.message("\(workout.name): \(error.localizedDescription)") }
                }
                preview = bundle.workouts
            case .pack(let packet): pack = packet
            }
            reviewedText = text; error = nil
        }
        catch { preview = []; self.error = error.localizedDescription }
    }
}

private struct AISectionSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AppTheme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(AppTheme.outline, lineWidth: 0.5) }
    }
}
