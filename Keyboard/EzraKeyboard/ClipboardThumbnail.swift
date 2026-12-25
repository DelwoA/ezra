import EzraIPC
import Foundation
import ImageIO

/// Looks into the file of a copied picture and makes the small one for its card.
///
/// This is the only file in the keyboard with ImageIO. It says how large a picture is before it is decoded, and never
/// hands out a decoded photo, for which the keyboard has no memory.
nonisolated enum ClipboardThumbnail {
    /// Deletes the file, which iOS would do later. The original stays readable. Nil if there is no file.
    static func read(_ file: URL, as format: ClipboardPicture.Format) -> PasteboardReading.Content? {
        guard let bytes = try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        guard bytes <= ClipboardPicture.maxBytes else { return .tooLargePicture }
        // Not loaded: iOS reads the parts that somebody asks for, also after the file has lost its name. It loses it here,
        // so that nothing is left on the iPhone if the keyboard dies while it decodes.
        guard let original = try? Data(contentsOf: file, options: .alwaysMapped) else { return nil }
        try? FileManager.default.removeItem(at: file)
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(original as CFData, options) else {
            return .damagedPicture
        }
        // Of a picture that moves, the first one. Some files say that another one is the main one.
        let index = CGImageSourceGetPrimaryImageIndex(source)
        guard
            let facts = CGImageSourceCopyPropertiesAtIndex(source, index, options) as? [CFString: Any],
            let width = facts[kCGImagePropertyPixelWidth] as? Int,
            let height = facts[kCGImagePropertyPixelHeight] as? Int
        else { return .damagedPicture }
        let type = CGImageSourceGetType(source) as String?
        guard ClipboardPicture.canDecode(type, width: width, height: height) else { return .tooLargePicture }
        // Only a picture that can let something through says so.
        let isOpaque = facts[kCGImagePropertyHasAlpha] as? Bool != true
        guard let small = autoreleasepool(invoking: { small(of: source, at: index, isOpaque: isOpaque) })
        else {
            return .damagedPicture
        }
        return .picture(ClipboardPicture(format: format, original: original), small: small)
    }

    private static func small(of source: CGImageSource, at index: Int, isOpaque: Bool) -> Data? {
        let options: [CFString: Any] = [
            // One that is in the file already can be too small, or show something else.
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: ClipboardPicture.smallSide,
            // The right way up.
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCache: false,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
            return nil
        }
        // A sticker lets the card show through, which JPEG cannot store. The small picture of a HEIC photo always claims
        // that it does too, and as PNG it would be many times as large.
        let format = isOpaque ? ClipboardPicture.Format.jpeg : .png
        let data = NSMutableData()
        guard
            let file = CGImageDestinationCreateWithData(data, format.rawValue as CFString, 1, nil)
        else { return nil }
        let quality = [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary
        CGImageDestinationAddImage(file, image, quality)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}
