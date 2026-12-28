import SwiftUI
import UIKit
import PDFKit
import XCTest
@testable import TummyTank

final class ArtTests: XCTestCase {
    @MainActor
    func testEveryCatalogImageIsReadableFromTheHostBundle() throws {
        let names = Art.catalog
        XCTAssertEqual(names.count, 90)
        XCTAssertEqual(Set(names).count, names.count)
        let bundle = Bundle(for: TankStore.self)
        for name in names {
            try autoreleasepool {
                let image = try XCTUnwrap(UIImage(named: name, in: bundle, compatibleWith: nil), name)
                let pixels = try XCTUnwrap(image.cgImage, name)
                let longestSide = max(pixels.width, pixels.height)
                XCTAssertGreaterThan(longestSide, 0, name)
                if name.hasSuffix("Mini") {
                    XCTAssertLessThanOrEqual(longestSide, name.hasPrefix("Tank") ? 512 : 112, name)
                }
            }
        }
    }

    @MainActor
    func testEveryCreatureHasDistinctArtAndAFieldGuideEntry() async throws {
        var pictures = Set<Data>()
        var names = Set<String>()
        for id in 0..<24 {
            let view = CreatureView(species: id).frame(width: 120, height: 120)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            let output = try XCTUnwrap(renderer.uiImage)
            XCTAssertEqual(output.size, CGSize(width: 120, height: 120))
            pictures.insert(try XCTUnwrap(output.pngData()))
            names.insert(creatureName(id))
            XCTAssertFalse(creatureDescription(id).isEmpty)
        }
        XCTAssertEqual(names.count, 24)
        XCTAssertEqual(pictures.count, 24)
    }

    @MainActor
    func testStillTankThemesAndClarityAreVisuallyDistinct() async throws {
        var pictures = Set<Data>()
        for theme in 0..<6 {
            for clarity in [Clarity.clear, .hazy, .murky] {
                let art = TankView(species: [0, 2, 3, 10, 21], theme: theme, clarity: clarity, still: true)
                    .frame(width: 280, height: 200)
                    .environment(\.colorScheme, .light)
                let renderer = ImageRenderer(content: art)
                renderer.scale = 1
                pictures.insert(try XCTUnwrap(renderer.uiImage?.pngData()))
            }
        }
        XCTAssertEqual(pictures.count, 18)
    }

    @MainActor
    func testVisitReportExportsOnePageForEachLayout() async throws {
        let sample = Demo.make("report")
        let cal = sample.calendar
        for count in [31, 90, 366] {
            let start = try XCTUnwrap(cal.date(byAdding: .day, value: 1 - count, to: Demo.date))
            let stats = TankStats.evaluate(sample.logs, days: [], from: start, through: Demo.date, calendar: cal)
            let page = ReportPage(name: sample.current.title, dates: Day.key(start, cal), stats: stats, calendar: cal)
            XCTAssertEqual(stats.dates.count, count)
            let bytes = try XCTUnwrap(page.pdf())
            let pdf = try XCTUnwrap(PDFDocument(data: bytes))
            XCTAssertEqual(pdf.pageCount, 1)
            let sheet = try XCTUnwrap(pdf.page(at: 0))
            XCTAssertEqual(sheet.bounds(for: .mediaBox).size, CGSize(width: 595, height: 842))
        }
    }
}
