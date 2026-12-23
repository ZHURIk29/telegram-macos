import Foundation

public struct PluginPanelPlacement: Codable, Equatable {
    public static let minimumSize = CGSize(width: 250, height: 200)
    public static let maximumSize = CGSize(width: 1000, height: 900)

    public var frame: CGRect
    public var pinned: Bool
    public var collapsed: Bool
    public var docked: Bool

    public init(frame: CGRect, pinned: Bool = false, collapsed: Bool = false, docked: Bool = false) {
        self.frame = frame
        self.pinned = pinned
        self.collapsed = collapsed
        self.docked = docked
    }

    public static func initialFrame(beside parent: CGRect, openPanels: Int) -> CGRect {
        let step = CGFloat(openPanels * 18)
        return CGRect(x: parent.maxX - 360 - step, y: parent.maxY - 460 - step, width: 340, height: 420)
    }

    public static func fit(_ frame: CGRect, within screen: CGRect) -> CGRect {
        let least = Self.minimumSize, most = Self.maximumSize
        let w = frame.width.isFinite ? min(max(least.width, frame.width), min(most.width, screen.width)) : 340
        let h = frame.height.isFinite ? min(max(least.height, frame.height), min(most.height, screen.height)) : 420
        let x = frame.minX.isFinite ? min(max(screen.minX, frame.minX), screen.maxX - w) : screen.midX - w / 2
        let y = frame.minY.isFinite ? min(max(screen.minY, frame.minY), screen.maxY - h) : screen.midY - h / 2
        return CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())
    }

    public static func docks(dropAt point: CGPoint, in parent: CGRect) -> Bool {
        parent.contains(point) && point.x >= parent.maxX - 64
    }

    public func snapped(to screen: CGRect, distance: CGFloat = 24) -> CGRect {
        var frame = self.frame
        if abs(frame.minX - screen.minX) < distance { frame.origin.x = screen.minX }
        if abs(screen.maxX - frame.maxX) < distance { frame.origin.x = screen.maxX - frame.width }
        if abs(frame.minY - screen.minY) < distance { frame.origin.y = screen.minY }
        if abs(screen.maxY - frame.maxY) < distance { frame.origin.y = screen.maxY - frame.height }
        return frame
    }

    public func windowFrame(collapsedHeight: @autoclosure () -> CGFloat) -> CGRect {
        guard self.collapsed else { return self.frame }
        let height = collapsedHeight()
        return CGRect(x: self.frame.minX, y: self.frame.maxY - height, width: self.frame.width, height: height)
    }

    public mutating func follow(windowFrame: CGRect) {
        guard self.collapsed else {
            self.frame = windowFrame
            return
        }
        self.frame = CGRect(x: windowFrame.minX, y: windowFrame.maxY - self.frame.height, width: windowFrame.width, height: self.frame.height)
    }
}

public struct PluginPanelPlacements: Equatable {
    public static let limit = 384

    public private(set) var values: [String: PluginPanelPlacement]

    public init(_ values: [String: PluginPanelPlacement] = [:]) {
        self.values = values
    }

    public static func key(plugin: String, entry: String) -> String {
        plugin + ":" + entry
    }

    public subscript(key: String) -> PluginPanelPlacement? {
        self.values[key]
    }

    public mutating func save(_ placement: PluginPanelPlacement, for key: String) {
        if self.values.count >= Self.limit, self.values[key] == nil, let first = self.values.keys.min() {
            self.values.removeValue(forKey: first)
        }
        self.values[key] = placement
    }

    public mutating func remove(plugin: String) {
        let prefix = Self.key(plugin: plugin, entry: "")
        self.values = self.values.filter { !$0.key.hasPrefix(prefix) }
    }
}
