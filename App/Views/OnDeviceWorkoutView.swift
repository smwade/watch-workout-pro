import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

struct OnDeviceWorkoutView: View {
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let context: WorkoutSpec
    let onGenerated: (WorkoutSpec) -> Void
    enum Input { case description, photo, text }
    let input: Input
    private var fromSource: Bool { input != .description }
    @State private var sourceText = ""
    @State private var sourceName: String?
    @State private var choosingFile = false
    @State private var photo: PhotosPickerItem?
    @State private var showingCamera = false
    @State private var readingSource = false
    @State private var sourceTask: Task<Void, Never>?
    @State private var request = ""
    @State private var generating = false
    @State private var error: String?
    @State private var generationTask: Task<Void, Never>?
    @Environment(\.scenePhase) private var scenePhase
    @State private var availabilityMessage = OnDeviceWorkoutAI.unavailableMessage
    init(context: WorkoutSpec, input: Input = .description, initialSource: String = "", onGenerated: @escaping (WorkoutSpec) -> Void) {
        self.context = context
        self.onGenerated = onGenerated
        self.input = input
        _sourceText = State(initialValue: initialSource)
    }

    var body: some View {
        NavigationStack {
            Form {
                if fromSource {
                    Section("Review extracted instructions") {
                        if input == .photo {
                            Button("Take photo", systemImage: "camera") { openCamera() }
                                .disabled(!UIImagePickerController.isSourceTypeAvailable(.camera) || generating || readingSource)
                        }
                        PhotosPicker(selection: $photo, matching: .any(of: [.images, .videos])) {
                            Label("Choose photo or video", systemImage: "photo.on.rectangle")
                        }.disabled(generating || readingSource)
                        Button("Choose a file", systemImage: "folder") { choosingFile = true }
                            .disabled(generating || readingSource)
                        if readingSource { ProgressView("Reading instructions…") }
                        if let sourceName { Text(sourceName).font(.caption).foregroundStyle(.secondary) }
                        TextEditor(text: $sourceText)
                            .frame(minHeight: 150)
                            .disabled(generating || readingSource)
                            .accessibilityLabel("Workout source text")
                            .accessibilityIdentifier("workoutSourceText")
                        if sourceText.count > WorkoutSourceReader.maximumCharacters {
                            Text("Shorten this text to 6,000 characters before generating (currently \(sourceText.count)).").foregroundStyle(.red)
                        }
                    }
                }
                Section(fromSource ? "Adjustments (optional)" : "Describe your workout") {
                    TextField("For example, a 20-minute run with warmup and intervals", text: $request, axis: .vertical)
                        .lineLimit(4...8).accessibilityIdentifier("onDeviceWorkoutRequest")
                        .disabled(generating)
                    if let message = availabilityMessage {
                        Text(message).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button(action: generate) {
                        HStack {
                            if generating { ProgressView() }
                            Text(generating ? "Creating workout…" : "Generate workout")
                        }
                    }
                    .disabled(generating || readingSource || !validInput || availabilityMessage != nil)
                    .accessibilityIdentifier("generateOnDeviceWorkout")
                }
                if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("onDeviceAIError") } }

            }
            .scrollContentBackground(.hidden)
            .background(AppTheme.background)
            .tint(AppTheme.accent)
            .navigationTitle(input == .photo ? "Photo or video" : (fromSource ? "Interpret workout" : "Apple Intelligence")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { generationTask?.cancel(); sourceTask?.cancel(); dismiss() }.accessibilityIdentifier("cancelOnDeviceWorkout") } }
            .fullScreenCover(isPresented: $showingCamera) {
                WorkoutCameraView(onPhoto: { data in
                    showingCamera = false
                    readSource(name: "Camera photo") { try WorkoutSourceReader.read(data, type: .jpeg) }
                }, onCancel: { showingCamera = false }).ignoresSafeArea()
            }
            .onChange(of: photo) { _, selected in
                guard let selected else { return }
                readingSource = true; error = nil; sourceText = ""; sourceName = nil
                sourceTask?.cancel()
                sourceTask = Task { @MainActor in
                    defer { readingSource = false; photo = nil }
                    do {
                        if selected.supportedContentTypes.contains(where: { $0.conforms(to: .movie) || $0.conforms(to: .video) }) {
                            guard let movie = try await selected.loadTransferable(type: WorkoutMovie.self) else {
                                throw AppError.message("Couldn’t load this video. Try choosing it from Files.")
                            }
                            defer { try? FileManager.default.removeItem(at: movie.url.deletingLastPathComponent()) }
                            let extraction = try await WorkoutVideoReader.read(movie.url)
                            try Task.checkCancellation()
                            sourceText = extraction.instructions; sourceName = "Selected video"
                            return
                        }
                        guard let data = try await selected.loadTransferable(type: Data.self) else {
                            throw AppError.message("Couldn’t load this picture. Try another photo.")
                        }
                        let text = try await Task.detached { try WorkoutSourceReader.read(data, type: .image) }.value
                        try Task.checkCancellation()
                        sourceText = text; sourceName = "Selected photo"
                    } catch is CancellationError {} catch { self.error = error.localizedDescription }
                }
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: WorkoutSourceReader.contentTypes) { result in
                do { readFile(try result.get()) } catch { self.error = error.localizedDescription }
            }
            .interactiveDismissDisabled(generating || readingSource)
            .onDisappear { generationTask?.cancel(); sourceTask?.cancel() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { availabilityMessage = OnDeviceWorkoutAI.unavailableMessage }
            }
        }
    }
    private func readFile(_ url: URL) {
        sourceTask?.cancel(); readingSource = true; error = nil
        sourceText = ""
        sourceTask = Task { @MainActor in
            defer { readingSource = false }
            do {
                let extraction = try await WorkoutSourceReader.readSourceFile(url)
                try Task.checkCancellation()
                sourceText = extraction.instructions; sourceName = url.lastPathComponent
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }

    private var validInput: Bool {
        if fromSource { return (try? WorkoutSourceReader.validateText(sourceText)) != nil && request.count <= 1000 }
        return (try? OnDeviceWorkoutAI.validateRequest(request)) != nil
    }

    private func openCamera() {
        Task { @MainActor in
            let allowed = await AVCaptureDevice.requestAccess(for: .video)
            if allowed { showingCamera = true }
            else { error = "Camera access is off. Enable it in Settings, or choose a photo." }
        }
    }

    private func readSource(name: String, operation: @escaping @Sendable () throws -> String) {
        sourceTask?.cancel()
        readingSource = true; error = nil; sourceText = ""; sourceName = nil
        sourceTask = Task { @MainActor in
            defer { readingSource = false }
            do {
                let text = try await Task.detached(operation: operation).value
                try Task.checkCancellation()
                sourceText = text; sourceName = name
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }

    private func generate() {
        generating = true; error = nil
        generationTask = Task { @MainActor in
            defer { generating = false }
            do {
                var workout = try await OnDeviceWorkoutAI.generate(request: request, source: fromSource ? sourceText : nil, defaults: store.workoutDefaults)
                try Task.checkCancellation()
                workout.id = context.id
                workout.favorite = context.favorite
                onGenerated(workout); dismiss()
            } catch is CancellationError {} catch { self.error = "Couldn’t create this workout. \(error.localizedDescription) Try a simpler request, or build it manually." }
        }
    }
}

/// File-backed transfer avoids loading an entire video into app memory.
struct WorkoutMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let size = try received.file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size > 0, size <= WorkoutVideoReader.maximumBytes else { throw AppError.message("Choose a video smaller than 200 MB.") }
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let destination = directory.appendingPathComponent("video").appendingPathExtension(received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            do { try FileManager.default.copyItem(at: received.file, to: destination) }
            catch { try? FileManager.default.removeItem(at: directory); throw error }
            return WorkoutMovie(url: destination)
        }
    }
}
