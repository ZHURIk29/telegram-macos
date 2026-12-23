import Foundation
import PluginPanelLayout
import XCTest

final class PluginColorContrastTests: XCTestCase {
    private typealias RGB = PluginColorContrast.RGB
    private let black = RGB(red: 0, green: 0, blue: 0)
    private let white = RGB(red: 1, green: 1, blue: 1)

    private func gray(_ value: CGFloat) -> RGB { RGB(red: value, green: value, blue: value) }

    func testRatiosFollowTheAccessibilityFormula() {
        XCTAssertEqual(PluginColorContrast.ratio(self.black, self.white), 21, accuracy: 1e-9)
        XCTAssertEqual(PluginColorContrast.ratio(self.white, self.black), 21, accuracy: 1e-9)
        XCTAssertEqual(PluginColorContrast.ratio(self.gray(0.3), self.gray(0.3)), 1, accuracy: 1e-9)
        XCTAssertEqual(PluginColorContrast.luminance(RGB(red: 1, green: 0, blue: 0)), 0.2126, accuracy: 1e-9)
        XCTAssertEqual(PluginColorContrast.ratio(self.gray(118.0 / 255), self.white), 4.54, accuracy: 0.01)
    }

    func testTheWorstSampleDecides() {
        XCTAssertEqual(PluginColorContrast.worstRatio(self.white, against: [self.black, self.white]), 1, accuracy: 1e-9)
        XCTAssertEqual(PluginColorContrast.worstRatio(nil, against: [self.black]), 0)
        XCTAssertEqual(PluginColorContrast.worstRatio(self.white, against: []), 0)
    }

    func testTextNeedsMoreContrastThanMarks() {
        let mark = self.gray(0.55)
        XCTAssertGreaterThan(PluginColorContrast.ratio(mark, self.white), PluginColorContrast.markRatio)
        XCTAssertLessThan(PluginColorContrast.ratio(mark, self.white), PluginColorContrast.textRatio)
        XCTAssertTrue(PluginColorContrast.isReadable(.init(text: self.black, placeholder: mark, accent: mark), on: [self.white]))
        XCTAssertFalse(PluginColorContrast.isReadable(.init(text: mark, placeholder: mark, accent: mark), on: [self.white]))
        XCTAssertFalse(PluginColorContrast.isReadable(.init(text: self.black, placeholder: mark, accent: nil), on: [self.white]))
    }

    func testDarknessIsTheAverageOfTheSamples() {
        XCTAssertTrue(PluginColorContrast.isDark([self.black]))
        XCTAssertFalse(PluginColorContrast.isDark([self.white]))
        XCTAssertFalse(PluginColorContrast.isDark([self.black, self.white]))
        XCTAssertFalse(PluginColorContrast.isDark([]))
    }

    func testPixelsAreSampledOnAGridWithoutTheirAlpha() {
        var bytes = [UInt8](repeating: 0, count: 6 * 4 * 4)
        for y in 0 ..< 4 {
            for x in 0 ..< 6 {
                bytes.replaceSubrange((y * 6 + x) * 4 ..< (y * 6 + x) * 4 + 4, with: [UInt8(x * 10), UInt8(y * 20), 0, 100])
            }
        }
        let samples = PluginColorContrast.samples(premultipliedRGBA: bytes, width: 6, height: 4, columns: 3, rows: 2)
        XCTAssertEqual(samples, [(0, 0), (0.2, 0), (0.4, 0), (0, 0.4), (0.2, 0.4), (0.4, 0.4)].map { RGB(red: $0.0, green: $0.1, blue: 0) })
        XCTAssertEqual(PluginColorContrast.samples(premultipliedRGBA: [9, 9, 9, 0], width: 1, height: 1, columns: 24, rows: 6), [self.black])
        XCTAssertEqual(PluginColorContrast.samples(premultipliedRGBA: bytes, width: 6, height: 5, columns: 3, rows: 2), [])
        XCTAssertEqual(PluginColorContrast.samples(premultipliedRGBA: [], width: 0, height: 0, columns: 3, rows: 2), [])
    }
}
