import BoundedMemory
import DocumentRecords
import Foundation

public struct DocumentLiftedSubject {
    public let image: CGImage
    public let rect: CGRect
}

extension DocumentSubjectWire {
    public static func transport(_ space: CGColorSpace?) -> (space: CGColorSpace, data: Data)? {
        if let space, drawable(space), let data = record(space)?.data {
            return (space, data)
        }
        guard let srgb = CGColorSpace(name: CGColorSpace.sRGB), let data = record(srgb)?.data else { return nil }
        return (srgb, data)
    }

    private static func record(_ space: CGColorSpace) -> DocumentColorSpaceRecord? {
        if CFEqual(space, CGColorSpaceCreateDeviceRGB()) { return .device }
        if let name = space.name as String?, let resolved = CGColorSpace(name: name as CFString), CFEqual(resolved, space) { return .named(name) }
        return (space.copyICCData() as Data?).map(DocumentColorSpaceRecord.profile)
    }

    public static func decode(_ data: Data) -> CGColorSpace? {
        let space: CGColorSpace?
        switch DocumentColorSpaceRecord(data: data) {
        case .device: space = CGColorSpaceCreateDeviceRGB()
        case let .named(name): space = CGColorSpace(name: name as CFString)
        case let .profile(bytes): space = CGColorSpace(iccData: bytes as CFData)
        case nil: space = nil
        }
        return space.flatMap { drawable($0) ? $0 : nil }
    }

    private static func drawable(_ space: CGColorSpace) -> Bool {
        guard space.model == .rgb, space.numberOfComponents == 3, !CGColorSpaceUsesExtendedRange(space) else { return false }
        return CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) != nil
    }

    public static func image(metadata: DocumentSubject, surface: IOSurface) -> CGImage? {
        guard validReply(metadata, width: surface.width, height: surface.height, bytesPerRow: surface.bytesPerRow, maximumBytesPerRow: IOSurfaceAlignProperty(kIOSurfaceBytesPerRow, surface.width * 4), format: surface.pixelFormat), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return DocumentLimits.image(surface, colorSpace: space)
    }
}
