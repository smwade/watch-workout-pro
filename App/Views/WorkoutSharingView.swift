import SwiftUI
import UIKit
import LinkPresentation
import CoreImage.CIFilterBuiltins

struct WorkoutSharingView: View {
    let workout: WorkoutSpec
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var sharedURL: URL?
    @State private var showingActivity = false
    @State private var qrImage: UIImage?
    @State private var showingQRCodeShare = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SavedWorkoutCard(workout: workout)
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Better together").font(.title2.bold())
                        Text("Anyone with the link or code can view this workout and its notes.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button {
                        Task {
                            busy = true; error = nil
                            defer { busy = false }
                            do {
                                if sharedURL == nil { sharedURL = try await WorkoutSharing.publish(workout) }
                                showingActivity = true
                            } catch { self.error = error.localizedDescription }
                        }
                    } label: {
                        HStack { if busy { ProgressView() }; Label(busy ? "Preparing…" : "Share link", systemImage: "square.and.arrow.up") }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }.buttonStyle(WorkoutActionButtonStyle(prominent: true)).foregroundStyle(AppTheme.onAccent).disabled(busy).accessibilityIdentifier("shareWorkoutLink")
                    if let qrImage {
                        Image(uiImage: qrImage)
                            .interpolation(.none).resizable().scaledToFit()
                            .frame(maxWidth: 320).frame(maxWidth: .infinity)
                            .accessibilityLabel("QR code for \(workout.name)")
                            .accessibilityIdentifier("workoutQRCode")
                        Button { showingQRCodeShare = true } label: {
                            Label("Share QR code", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }.buttonStyle(WorkoutActionButtonStyle()).accessibilityIdentifier("shareWorkoutQRCode")
                    } else {
                        Button {
                            Task {
                                busy = true; error = nil
                                defer { busy = false }
                                do {
                                    if sharedURL == nil { sharedURL = try await WorkoutSharing.publish(workout) }
                                    if let sharedURL { qrImage = try WorkoutQRCode.image(for: sharedURL) }
                                } catch { self.error = error.localizedDescription }
                            }
                        } label: {
                            Label("Create QR code", systemImage: "qrcode")
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }.buttonStyle(WorkoutActionButtonStyle()).disabled(busy).accessibilityIdentifier("createWorkoutQRCode")
                    }
                    if let error { Text(error).foregroundStyle(.red).accessibilityIdentifier("sharingError") }
                    if let json = try? store.exportJSON([workout]) {
                        ShareLink(item: WorkoutJSONDocument(text: json), preview: SharePreview(workout.name, image: Image(systemName: workout.sport.icon))) {
                            Label("Share a workout file", systemImage: "doc")
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                        }.buttonStyle(WorkoutActionButtonStyle())
                    }
                }.padding(24).frame(maxWidth: 620).frame(maxWidth: .infinity)
            }.background(AppTheme.background)
                .navigationTitle("Share workout").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
                .sheet(isPresented: $showingActivity) {
                    if let sharedURL { WorkoutActivitySheet(workout: workout, url: sharedURL).presentationDetents([.medium, .large]) }
                }
                .sheet(isPresented: $showingQRCodeShare) {
                    if let qrImage { WorkoutQRCodeActivitySheet(image: qrImage).presentationDetents([.medium, .large]) }
                }
        }
    }
}

/// Encode the HTTPS snapshot so Camera can open either the app or its browser preview.
enum WorkoutQRCode {
    static func image(for url: URL) throws -> UIImage {
        _ = try WorkoutSharing.token(from: url)
        guard url.scheme == "https" else { throw AppError.message("QR codes require a web workout link.") }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(url.absoluteString.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage,
              let pixels = CIContext().createCGImage(output, from: output.extent) else {
            throw AppError.message("Couldn’t create the QR code. Try again.")
        }
        // Four white modules on every side, with integer scaling to keep edges sharp.
        let scale = 10
        let size = (pixels.width + 8) * scale
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: size, height: size))
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: pixels).draw(in: CGRect(x: 4 * scale, y: 4 * scale, width: pixels.width * scale, height: pixels.height * scale))
        }
    }
}

private struct WorkoutQRCodeActivitySheet: UIViewControllerRepresentable {
    let image: UIImage
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [image], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct WorkoutActivitySheet: UIViewControllerRepresentable {
    let workout: WorkoutSpec
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [WorkoutLinkItem(workout: workout, url: url)], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private final class WorkoutLinkItem: NSObject, UIActivityItemSource {
    let workout: WorkoutSpec
    let url: URL
    let previewImage: UIImage?
    @MainActor init(workout: WorkoutSpec, url: URL) {
        self.workout = workout; self.url = url
        let renderer = ImageRenderer(content: WorkoutSharePreview(workout: workout).environment(\.colorScheme, .dark))
        renderer.scale = 2
        previewImage = renderer.uiImage
    }
    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { url }
    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { url }
    func activityViewController(_ activityViewController: UIActivityViewController, subjectForActivityType activityType: UIActivity.ActivityType?) -> String { workout.name }
    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.originalURL = url; metadata.url = url
        metadata.title = "\(workout.name) · \(workout.sport.title) · \(workout.mainMetric) \(workout.metricUnit)"
        if let previewImage { metadata.imageProvider = NSItemProvider(object: previewImage) }
        if let image = UIImage(named: "ShareLogo") { metadata.iconProvider = NSItemProvider(object: image) }
        return metadata
    }
}

/// A wide image lets Messages show the actual workout instead of a monochrome activity icon.
struct WorkoutSharePreview: View {
    let workout: WorkoutSpec
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image("ShareLogo").resizable().frame(width: 28, height: 28).clipShape(RoundedRectangle(cornerRadius: 7))
                Text("Watch Workout Pro").font(.system(size: 20, weight: .semibold)).foregroundStyle(AppTheme.accent)
                Spacer()
                Image(systemName: workout.sport.icon).font(.system(size: 28)).foregroundStyle(workout.sport.color)
            }
            Text(workout.name).font(.system(size: 32, weight: .bold)).lineLimit(2).minimumScaleFactor(0.65)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(workout.mainMetric) \(workout.metricUnit)").font(.system(size: 30, weight: .semibold))
                Text(workout.sport.title).font(.system(size: 20))
            }.foregroundStyle(workout.sport.color)
            WorkoutProfile(workout: workout).scaleEffect(x: 1, y: 1.5, anchor: .bottom).frame(height: 42, alignment: .bottom)
            Spacer(minLength: 0)
            Text("pulshealth.com/watch-workout-pro").font(.system(size: 16)).foregroundStyle(.secondary)
        }
        .padding(24).frame(width: 600, height: 315, alignment: .topLeading)
        .foregroundStyle(.white).background(AppTheme.surface)
    }
}

struct SharedWorkoutView: View {
    let url: URL
    @Environment(LibraryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var workout: WorkoutSpec?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Group {
                if let workout {
                    if store.state.workouts.contains(where: { $0.id == workout.id }) {
                        WorkoutDetailView(workoutID: workout.id)
                    } else {
                        WorkoutDetailView(workoutID: workout.id, example: workout, received: true)
                    }
                } else if let error {
                    ContentUnavailableView {
                        Label("Couldn’t open workout", systemImage: "link")
                    } description: { Text(error) } actions: { Button("Try again") { Task { await load() } } }
                } else { ProgressView("Opening shared workout…") }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }.task(id: url) {
            workout = nil
            await load()
        }
    }
    private func load() async {
        error = nil
        do {
            let loaded = try await WorkoutSharing.load(url)
            try Task.checkCancellation()
            workout = loaded
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}
