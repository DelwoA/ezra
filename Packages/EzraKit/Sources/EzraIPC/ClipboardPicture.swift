import Foundation

/// A copied picture, with the bytes as the other app gave them. They stay in their file until somebody needs them, so
/// this may be large.
public struct ClipboardPicture: Equatable, Sendable {
    /// What Ezra keeps, by the name that apps use for it on iOS's clipboard.
    public enum Format: String, CaseIterable, Sendable {
        case png = "public.png"
        case jpeg = "public.jpeg"
        case heic = "public.heic"
        case heif = "public.heif"
        case gif = "com.compuserve.gif"
        case webp = "org.webmproject.webp"
        case tiff = "public.tiff"

        /// The formats of one copy. An app names the best one first, and that order stays.
        public static func known(in types: [String]) -> [Format] { types.compactMap(Format.init(rawValue:)) }
    }

    /// While a picture goes back to iOS's clipboard, all of it can be in the keyboard's memory, and iOS may copy it.
    public static let maxBytes = 5_000_000
    /// Most formats have to be decoded as a whole before there is a small picture, with 4 bytes for each pixel. A
    /// screenshot of the largest iPhone has 3.8 million.
    public static let maxPixels = 4_000_000
    /// JPEG can be decoded at an eighth of its size from the start, and HEIC in tiles. This is the largest photo of an
    /// iPhone.
    public static let maxPixelsOfPhotos = 50_000_000
    /// The long side of the small picture on a card, in pixels.
    public static let smallSide = 400

    public let format: Format
    public let original: Data

    public init(format: Format, original: Data) {
        self.format = format
        self.original = original
    }

    /// Whether the keyboard has the memory to make the small picture. Not for a size that no picture can have.
    ///
    /// - Parameter type: what the file itself is. An app can offer it as something else, which needs less memory.
    public static func canDecode(_ type: String?, width: Int, height: Int) -> Bool {
        let limit =
            switch type.flatMap(Format.init(rawValue:)) {
            case .jpeg, .heic, .heif: maxPixelsOfPhotos
            // It takes 8 bytes for each pixel.
            case .gif: maxPixels / 2
            case .png, .webp, .tiff, nil: maxPixels
            }
        // Divided, because a damaged file can claim sides whose product does not fit into a number.
        return width > 0 && height > 0 && width <= limit / height
    }

    /// Whether a text that was copied together with a picture is what the user wanted.
    ///
    /// The address of the picture is not, and neither is the sign that stands for a picture inside a text.
    public static func isOutweighed(by text: String) -> Bool {
        let sign: Character = "\u{FFFC}"
        return text.contains { !$0.isWhitespace && $0 != sign } && !ClipboardItem.isLink(text)
    }
}
