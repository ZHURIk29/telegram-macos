import Foundation
import PluginPanelLayout
import XCTest

final class PluginPanelPlacementTests: XCTestCase {
    private let screen = CGRect(x: -100, y: 40, width: 1440, height: 860)

    func testAFrameIsLimitedAndMovedIntoTheScreen() {
        XCTAssertEqual(PluginPanelPlacement.fit(CGRect(x: 10, y: 60, width: 340, height: 420), within: self.screen), CGRect(x: 10, y: 60, width: 340, height: 420))
        XCTAssertEqual(PluginPanelPlacement.fit(CGRect(x: 5000, y: 5000, width: 10, height: 10), within: self.screen), CGRect(x: 1090, y: 700, width: 250, height: 200))
        XCTAssertEqual(PluginPanelPlacement.fit(CGRect(x: -5000, y: -5000, width: 4000, height: 4000), within: self.screen), CGRect(x: -100, y: 40, width: 1000, height: 860))
        XCTAssertEqual(PluginPanelPlacement.fit(CGRect(x: 10.4, y: 60.6, width: 300.5, height: 299.4), within: self.screen), CGRect(x: 10, y: 61, width: 301, height: 299))
    }

    func testBrokenNumbersGiveAPanelInTheMiddle() {
        for broken in [CGFloat.nan, .infinity] {
            let frame = PluginPanelPlacement.fit(CGRect(x: broken, y: broken, width: broken, height: broken), within: self.screen)
            XCTAssertEqual(frame, CGRect(x: 450, y: 260, width: 340, height: 420))
        }
    }

    func testEachNewPanelStartsLowerAndFurtherLeft() {
        let parent = CGRect(x: 0, y: 0, width: 1000, height: 800)
        XCTAssertEqual(PluginPanelPlacement.initialFrame(beside: parent, openPanels: 0), CGRect(x: 640, y: 340, width: 340, height: 420))
        XCTAssertEqual(PluginPanelPlacement.initialFrame(beside: parent, openPanels: 2), CGRect(x: 604, y: 304, width: 340, height: 420))
    }

    func testOnlyADropAtTheRightEdgeDocks() {
        let parent = CGRect(x: 100, y: 100, width: 800, height: 600)
        for (x, y, docks) in [(836, 300, true), (835, 300, false), (899, 699, true), (900, 300, false), (850, 99, false), (150, 300, false)] as [(CGFloat, CGFloat, Bool)] {
            XCTAssertEqual(PluginPanelPlacement.docks(dropAt: CGPoint(x: x, y: y), in: parent), docks, "\(x) \(y)")
        }
    }

    func testAPanelSnapsToTheEdgesNearIt() {
        func snapped(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            PluginPanelPlacement(frame: CGRect(x: x, y: y, width: 300, height: 400)).snapped(to: self.screen).origin
        }
        XCTAssertEqual(snapped(-77, 63), CGPoint(x: -100, y: 40))
        XCTAssertEqual(snapped(-76, 64), CGPoint(x: -76, y: 64))
        XCTAssertEqual(snapped(1063, 523), CGPoint(x: 1040, y: 500))
        XCTAssertEqual(snapped(1016, 476), CGPoint(x: 1016, y: 476))
        XCTAssertEqual(snapped(-120, 200), CGPoint(x: -100, y: 200))
    }

    func testCollapsingKeepsTheTopEdgeAndTheFullHeight() {
        var placement = PluginPanelPlacement(frame: CGRect(x: 20, y: 100, width: 300, height: 400))
        XCTAssertEqual(placement.windowFrame(collapsedHeight: 72), placement.frame)
        placement.collapsed = true
        XCTAssertEqual(placement.windowFrame(collapsedHeight: 72), CGRect(x: 20, y: 428, width: 300, height: 72))

        placement.follow(windowFrame: CGRect(x: 50, y: 528, width: 360, height: 72))
        XCTAssertEqual(placement.frame, CGRect(x: 50, y: 200, width: 360, height: 400))
        XCTAssertEqual(placement.windowFrame(collapsedHeight: 72), CGRect(x: 50, y: 528, width: 360, height: 72))

        placement.collapsed = false
        placement.follow(windowFrame: CGRect(x: 1, y: 2, width: 260, height: 210))
        XCTAssertEqual(placement.frame, CGRect(x: 1, y: 2, width: 260, height: 210))
    }

    func testSavedPlacementsKeepTheirFileFormat() throws {
        let json = #"{"a:b":{"frame":[[1,2],[300,400]],"pinned":true,"collapsed":false,"docked":true}}"#
        let expected = PluginPanelPlacement(frame: CGRect(x: 1, y: 2, width: 300, height: 400), pinned: true, docked: true)
        let read = try JSONDecoder().decode([String: PluginPanelPlacement].self, from: Data(json.utf8))
        XCTAssertEqual(read, ["a:b": expected])
        XCTAssertEqual(try JSONDecoder().decode([String: PluginPanelPlacement].self, from: JSONEncoder().encode(read)), read)
    }

    func testAFullStoreDropsOnePlacementForANewOne() {
        let placement = PluginPanelPlacement(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
        var store = PluginPanelPlacements()
        for index in 0 ..< PluginPanelPlacements.limit {
            store.save(placement, for: PluginPanelPlacements.key(plugin: "p\(1000 + index)", entry: "main"))
        }
        var moved = placement
        moved.pinned = true
        store.save(moved, for: "p1000:main")
        XCTAssertEqual(store.values.count, PluginPanelPlacements.limit)
        XCTAssertEqual(store["p1000:main"], moved)

        store.save(placement, for: "z:main")
        XCTAssertEqual(store.values.count, PluginPanelPlacements.limit)
        XCTAssertNil(store["p1000:main"])
        XCTAssertEqual(store["z:main"], placement)
        XCTAssertEqual(store["p1001:main"], placement)
    }

    func testRemovingAPluginKeepsOthersWithASimilarName() {
        let placement = PluginPanelPlacement(frame: .zero)
        var store = PluginPanelPlacements(["notes:a": placement, "notes:b": placement, "notes2:a": placement])
        store.remove(plugin: "notes")
        XCTAssertEqual(Array(store.values.keys), ["notes2:a"])
    }
}
