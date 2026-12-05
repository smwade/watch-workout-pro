import Foundation
import UIKit
import Vision
import PDFKit
import UniformTypeIdentifiers

/// Reads local workout material; never sends attachments to a server.
enum WorkoutSourceReader {
    static let maximumBytes = 20_000_000
    static let maximumCharacters = 6_000
    static var contentTypes: [UTType] {
        [.image, .movie, .video, .pdf, .plainText, .json, .commaSeparatedText, .rtf, .xml,
         UTType(filenameExtension: "md") ?? .plainText,
         UTType(filenameExtension: "gpx") ?? .xml,
         UTType(filenameExtension: "tcx") ?? .xml]
    }

    static func validateText(_ text: String) throws -> String {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw AppError.message("No readable workout text was found. Try a clearer photo, or type the workout below.")
        }
        guard text.count <= maximumCharacters else {
            throw AppError.message("This source is too long. Choose one workout with up to 6,000 characters, or shorten the extracted text.")
        }
        return text
    }

    static func readSourceFile(_ url: URL, locale: Locale = .current) async throws -> WorkoutVideoReader.Extraction {
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true {
            return try await WorkoutVideoReader.read(url, locale: locale)
        }
        let text = try await Task.detached(priority: .userInitiated) { try readFile(url) }.value
        try Task.checkCancellation()
        return .init(instructions: text, warnings: [])
    }

    static func readFile(_ url: URL) throws -> String {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > maximumBytes {
            throw AppError.message("Choose a file smaller than 20 MB.")
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let type = UTType(filenameExtension: url.pathExtension)
        return try read(data, type: type)
    }

    static func read(_ data: Data, type: UTType?) throws -> String {
        guard data.count <= maximumBytes else { throw AppError.message("Choose a file smaller than 20 MB.") }
        try Task.checkCancellation()
        if type?.conforms(to: .image) == true || (type == nil && UIImage(data: data) != nil) {
            return try recognizeImage(data)
        }
        if type?.conforms(to: .pdf) == true {
            guard let document = PDFDocument(data: data), !document.isLocked else {
                throw AppError.message("This PDF can’t be read. Use an unlocked PDF or a photo of the workout.")
            }
            guard document.pageCount <= 10 else { throw AppError.message("Choose a PDF with at most 10 pages containing one workout.") }
            var pages: [String] = []
            for index in 0..<document.pageCount {
                try Task.checkCancellation()
                guard let page = document.page(at: index) else { continue }
                let embedded = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !embedded.isEmpty { pages.append(embedded) }
                else {
                    let image = page.thumbnail(of: CGSize(width: 2000, height: 2600), for: .mediaBox)
                    guard let jpeg = image.jpegData(compressionQuality: 0.9) else { continue }
                    pages.append(try recognizeImage(jpeg, allowEmpty: true))
                }
            }
            return try nonempty(pages.joined(separator: "\n\n"))
        }
        if type?.conforms(to: .rtf) == true {
            let text = try NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil).string
            return try nonempty(text)
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw AppError.message("This file isn’t readable text. Use an image, PDF, TXT, Markdown, JSON, CSV, RTF, or XML (GPX/TCX) file.")
        }
        return try nonempty(text)
    }

    private static func nonempty(_ text: String) throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return try validateText(text) }
        // Keep the full source available for editing; generation rejects oversized text.
        return text
    }

    private static func recognizeImage(_ data: Data, allowEmpty: Bool = false) throws -> String {
        guard let image = UIImage(data: data), let cgImage = image.cgImage else {
            throw AppError.message("This image can’t be read. Try a JPEG, PNG, or HEIC photo.")
        }
        let orientation: CGImagePropertyOrientation
        switch image.imageOrientation {
        case .up: orientation = .up
        case .down: orientation = .down
        case .left: orientation = .left
        case .right: orientation = .right
        case .upMirrored: orientation = .upMirrored
        case .downMirrored: orientation = .downMirrored
        case .leftMirrored: orientation = .leftMirrored
        case .rightMirrored: orientation = .rightMirrored
        @unknown default: orientation = .up
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        request.customWords = ["AMRAP", "EMOM", "HIIT", "cooldown", "warmup", "send-off"]
        try VNImageRequestHandler(cgImage: cgImage, orientation: orientation).perform([request])
        try Task.checkCancellation()
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        return allowEmpty ? text : try nonempty(text)
    }
}
