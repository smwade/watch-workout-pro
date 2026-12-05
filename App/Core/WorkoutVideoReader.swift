import AVFoundation
import Foundation
import Speech
import Vision

/// Extracts evidence, never a prescription. Media and transcription remain on device.
enum WorkoutVideoReader {
    static let maximumBytes = 200_000_000
    static let maximumDuration: Double = 180

    struct Extraction: Sendable {
        var instructions: String
        var warnings: [String]
    }

    static func validate(size: Int, duration: Double) throws {
        guard size > 0, size <= maximumBytes else {
            throw AppError.message("Choose a video smaller than 200 MB.")
        }
        guard duration.isFinite, duration > 0, duration <= maximumDuration else {
            throw AppError.message("Choose a video up to 3 minutes long. Trim longer videos to the workout instructions first.")
        }
    }

    static func read(_ url: URL, locale: Locale = .current) async throws -> Extraction {
        guard #available(iOS 26.0, *) else {
            throw AppError.message("Video transcription requires iOS 26 or later. You can import a screenshot or paste the workout instructions instead.")
        }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        try validate(size: size, duration: duration)
        guard !(try await asset.loadTracks(withMediaType: .video)).isEmpty else {
            throw AppError.message("This file has no video track. Choose a video or screen recording.")
        }
        try Task.checkCancellation()
        let visual = try await screenText(asset: asset, duration: duration)
        var warnings = ["On-screen text is sampled once per second; brief overlays and unlabeled movements may be missed. Check the video before creating your workout."]
        var spoken = ""
        if !(try await asset.loadTracks(withMediaType: .audio)).isEmpty {
            do {
                spoken = try await transcribe(asset: asset, locale: locale)
                if spoken.isEmpty { warnings.append("No spoken instructions were recognized. Check the on-screen text and add any missing speech below.") }
            }
            catch is CancellationError { throw CancellationError() }
            catch { warnings.append("Speech wasn’t extracted: \(error.localizedDescription) You can retry with the correct spoken language, or type missing instructions below.") }
        } else { warnings.append("This video has no audio track.") }
        try Task.checkCancellation()
        let instructions = combine(spoken: spoken, visual: visual)
        guard !instructions.isEmpty else {
            throw AppError.message((warnings + ["No readable workout instructions were found. Try a screenshot, another video, or paste the instructions."]).joined(separator: "\n\n"))
        }
        return Extraction(instructions: instructions, warnings: warnings)
    }

    static func combine(spoken: String, visual: String) -> String {
        [("Spoken instructions", spoken), ("On-screen text", visual)].compactMap { title, text in
            let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : "\(title):\n\(text)"
        }.joined(separator: "\n\n")
    }

    private static func screenText(asset: AVAsset, duration: Double) async throws -> String {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.2, preferredTimescale: 600)
        var lines: [String] = []
        var previous = ""
        for second in 0..<Int(ceil(duration)) {
            try Task.checkCancellation()
            let image = try await generator.image(at: CMTime(seconds: Double(second), preferredTimescale: 600)).image
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            request.usesLanguageCorrection = true
            request.customWords = ["AMRAP", "EMOM", "HIIT", "reps", "sets"]
            try VNImageRequestHandler(cgImage: image).perform([request])
            let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
            // Deduplicate consecutive overlays only: later repeats may be meaningful.
            if !text.isEmpty && text != previous { lines.append("[\(second)s] \(text)") }
            previous = text
        }
        return lines.joined(separator: "\n\n")
    }

    @available(iOS 26.0, *)
    private static func transcribe(asset: AVAsset, locale: Locale) async throws -> String {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw AppError.message("On-device speech recognition isn’t available for this device or language.")
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .transcription)
        if let installation = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await installation.downloadAndInstall()
        }
        try Task.checkCancellation()
        let audioURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("m4a")
        defer { try? FileManager.default.removeItem(at: audioURL) }
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
            throw AppError.message("Couldn’t read this video’s audio.")
        }
        try await export.export(to: audioURL, as: .m4a)
        let audio = try AVAudioFile(forReading: audioURL)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        return try await withTaskCancellationHandler {
            async let collected: String = collect(transcriber)
            do {
                _ = try await analyzer.analyzeSequence(from: audio)
                try await analyzer.finalizeAndFinishThroughEndOfInput()
                let text = try await collected
                try Task.checkCancellation()
                return text
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    @available(iOS 26.0, *)
    private static func collect(_ transcriber: SpeechTranscriber) async throws -> String {
        var text: [String] = []
        for try await result in transcriber.results {
            try Task.checkCancellation()
            text.append("[\(Int(result.range.start.seconds))s] \(String(result.text.characters))")
        }
        return text.joined(separator: "\n")
    }
}
