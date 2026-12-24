import CoreGraphics
import Foundation

/// The grey behind everything with the phone on its side. iOS's own grey goes on at all four edges then, so the
/// surface ends at nothing on all four. A gradient layer fades along one line or around one point, and a mask would need
/// memory for the whole keyboard. So this is a small picture, and only the pixels in its middle are stretched.
public enum SideSurface {
    public typealias Color = (red: Double, green: Double, blue: Double)
    /// - `at`: points from an edge.
    private typealias Stop = (at: Double, share: Double)

    /// How far the edges of the picture go. They keep their size, whatever the size of the keyboard.
    public static let side = 118
    /// Down to the first row, so that the grey is even behind all keys.
    public static let top = 44
    public static let bottom = 54

    /// What the eye sees, from iOS's grey, 0, to the keyboard's own, 1. A shorter way from the side showed as an edge
    /// beside A.
    private static let depthFromSide: [Stop] = [(0, 0), (28, 0.2), (76, 0.75), (Double(side), 1)]
    private static let depthFromTop: [Stop] = [(0, 0), (8, 0.1), (20, 0.45), (34, 0.85), (Double(top), 1)]
    private static let depthFromBottom: [Stop] = [(0, 0), (Double(bottom), 1)]
    /// How much of what lies behind is gone. The app in front shines through iOS's grey, and through this only near the
    /// edges. Nowhere less than the depth.
    private static let cover: [Stop] = [(0, 0), (6, 0.5), (14, 1)]

    /// One pixel for each point, about 90 KB.
    ///
    /// - Parameters:
    ///   - edge: iOS's grey.
    ///   - middle: The keyboard's own.
    public static func picture(edge: Color, middle: Color) -> CGImage? {
        let width = side + 1 + side
        let height = top + 1 + bottom
        let columns = (0..<width).map { x in
            let distance = Double(min(x, width - 1 - x))
            return (depth: share(at: distance, in: depthFromSide), cover: share(at: distance, in: cover))
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(width * height * 4)
        for y in 0..<height {
            let (above, below) = (Double(y), Double(height - 1 - y))
            let depth = share(at: above, in: depthFromTop) * share(at: below, in: depthFromBottom)
            let cover = share(at: min(above, below), in: cover)
            for column in columns {
                let alpha = column.cover * cover
                for (edge, middle) in [
                    (edge.red, middle.red), (edge.green, middle.green), (edge.blue, middle.blue),
                ] {
                    // The colour times the alpha, as the format wants it. iOS's grey fills up what is missing.
                    bytes.append(byte(edge * alpha + (middle - edge) * column.depth * depth))
                }
                bytes.append(byte(alpha))
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
            let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }

    private static func byte(_ share: Double) -> UInt8 { UInt8((min(max(share, 0), 1) * 255).rounded()) }

    /// On the straight line between the two stops around it.
    private static func share(at distance: Double, in stops: [Stop]) -> Double {
        guard let next = stops.firstIndex(where: { $0.at > distance }) else { return stops.last?.share ?? 0 }
        guard next > 0 else { return stops[0].share }
        let (before, after) = (stops[next - 1], stops[next])
        return before.share
            + (after.share - before.share) * (distance - before.at) / (after.at - before.at)
    }
}
