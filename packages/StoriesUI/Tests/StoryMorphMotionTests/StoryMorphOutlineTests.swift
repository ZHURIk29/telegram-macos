import Foundation
import XCTest
import StoryMorphMotion

final class StoryMorphOutlineTests: XCTestCase {
    private func pixels(side: Int, radius: Double, alpha: UInt8 = 255) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: side * side * 4)
        for y in 0 ..< side {
            for x in 0 ..< side {
                let dx = max(0, radius - min(Double(x) + 0.5, Double(side) - Double(x) - 0.5))
                let dy = max(0, radius - min(Double(y) + 0.5, Double(side) - Double(y) - 0.5))
                if dx * dx + dy * dy <= radius * radius {
                    result[(y * side + x) * 4 + 3] = alpha
                }
            }
        }
        return result
    }

    func testFindsTheRadiusOfCirclesForumsAndSquares() {
        let display = CGSize(width: 50, height: 50)
        for (radius, expected) in [(64.0, 25.0), (32.0, 12.5), (0.0, 0.0)] {
            let found = StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 128, radius: radius), side: 128, displaySize: display)
            XCTAssertEqual(Double(found ?? -1), expected, accuracy: 0.8)
        }
    }

    func testTheRadiusFollowsTheShorterDisplaySide() {
        let found = StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 128, radius: 64), side: 128, displaySize: CGSize(width: 80, height: 40))
        XCTAssertEqual(Double(found ?? -1), 20, accuracy: 0.8)
    }

    func testTransparentOrMissingPixelsHaveNoShape() {
        let display = CGSize(width: 50, height: 50)
        XCTAssertNil(StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 16, radius: 0, alpha: 127), side: 16, displaySize: display))
        XCTAssertNotNil(StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 16, radius: 0, alpha: 128), side: 16, displaySize: display))
        XCTAssertNil(StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 16, radius: 0), side: 17, displaySize: display))
        XCTAssertNil(StoryMorphOutline.cornerRadius(rgba: [], side: 0, displaySize: display))
        XCTAssertNil(StoryMorphOutline.cornerRadius(rgba: self.pixels(side: 16, radius: 0), side: 16, displaySize: CGSize(width: 50, height: 0)))
    }
}
