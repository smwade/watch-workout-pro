import XCTest
import UIKit
import PDFKit
import UniformTypeIdentifiers
@testable import WatchWorkoutPro

final class WorkoutSourceTests: XCTestCase {
    func testTextFormatsPreservePrescription() throws {
        for (type, text) in [(UTType.plainText, "Warmup 10 min\n6 x 400m, 90 sec rest"),
                             (.json, "{\"repeats\":6,\"distance\":400,\"rest\":90}"),
                             (.commaSeparatedText, "exercise,reps\nSquat,10"),
                             (.xml, "<TrainingCenterDatabase><Workout>Run 20 min</Workout></TrainingCenterDatabase>")] {
            XCTAssertEqual(try WorkoutSourceReader.read(Data(text.utf8), type: type), text)
        }
    }
    func testEmptyOversizedAndUnreadableSourcesFailWithoutTruncation() throws {
        XCTAssertThrowsError(try WorkoutSourceReader.validateText(" \n"))
        XCTAssertThrowsError(try WorkoutSourceReader.validateText(String(repeating: "x", count: 6001)))
        XCTAssertThrowsError(try WorkoutSourceReader.read(Data(repeating: 0, count: WorkoutSourceReader.maximumBytes + 1), type: .plainText))
        XCTAssertThrowsError(try WorkoutSourceReader.read(Data("not a picture".utf8), type: .image))
        let long = String(repeating: "Run 1 minute\n", count: 600)
        XCTAssertEqual(try WorkoutSourceReader.read(Data(long.utf8), type: .plainText), long)
        XCTAssertThrowsError(try WorkoutSourceReader.validateText(long))
    }
    @MainActor func testPrintedWorkoutImageOCRAndBlankImage() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 600))
        let image = renderer.image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
            ("Warmup 10 minutes\n6 x 400 meters\nRest 90 seconds" as NSString).draw(
                in: CGRect(x: 50, y: 50, width: 1100, height: 500),
                withAttributes: [.font: UIFont.systemFont(ofSize: 48), .foregroundColor: UIColor.black])
        }
        let text = try WorkoutSourceReader.read(XCTUnwrap(image.pngData()), type: .png)
        XCTAssertTrue(text.contains("400"), text)
        XCTAssertTrue(text.contains("90"), text)
        let blank = renderer.image { context in
            UIColor.white.setFill(); context.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
        }
        XCTAssertThrowsError(try WorkoutSourceReader.read(XCTUnwrap(blank.pngData()), type: .png))
    }
    @MainActor func testPDFTextAndScannedPages() throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 800)).pdfData { context in
            context.beginPage()
            ("Run 20 minutes" as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 32)])
            context.beginPage()
            let image = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 800)).image { canvas in
                UIColor.white.setFill(); canvas.fill(CGRect(x: 0, y: 0, width: 600, height: 800))
                ("Rest 90 seconds" as NSString).draw(at: CGPoint(x: 40, y: 40), withAttributes: [.font: UIFont.systemFont(ofSize: 32), .foregroundColor: UIColor.black])
            }
            image.draw(in: CGRect(x: 0, y: 0, width: 600, height: 800))
            context.beginPage() // A blank page must not discard readable workout pages.
        }
        let text = try WorkoutSourceReader.read(data, type: .pdf)
        XCTAssertTrue(text.contains("20"), text)
        XCTAssertTrue(text.contains("90"), text)
    }
}
