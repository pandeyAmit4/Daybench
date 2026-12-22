import AppKit
import CryptoKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Pictures in clipboard history. Each is a PNG in its own private folder, named after its contents,
/// so copying the same picture twice keeps one file.
struct ClipImage: Codable, Hashable {
    var file: String
    var width: Int
    var height: Int
    var bytes: Int
}

enum ClipImages {
    static let maxPixels = 60_000_000
    static let maxBytes = 25_000_000
    /// Unpinned pictures past these are dropped, oldest first.
    static let keep = 60
    static let keepBytes = 300_000_000

    static var folder = Brand.supportDir.appendingPathComponent("clipboard-images", isDirectory: true)
    static func url(_ i: ClipImage) -> URL { folder.appendingPathComponent(i.file) }

    /// What the clipboard holds as a picture, or nil. Text wins when there is any, because spreadsheets and
    /// editors add a picture of the text; a link that comes along with a copied web picture doesn't count as text.
    static func wanted(types: Set<String>, text: String?) -> NSPasteboard.PasteboardType? {
        guard !types.contains(NSPasteboard.PasteboardType.fileURL.rawValue) else { return nil }   // a file's icon isn't a picture you copied
        if let t = text?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            guard t.hasPrefix("http://") || t.hasPrefix("https://"), !t.contains(where: \.isWhitespace) else { return nil }
        }
        return [.png, .tiff].first { types.contains($0.rawValue) }
    }

    /// Checks the size before decoding, and turns anything else into PNG. Runs off the main thread.
    static func encode(_ data: Data, isPNG: Bool) -> (ClipImage, Data)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
              w > 1, h > 1, w <= maxPixels / h else { return nil }
        var png = data
        if !isPNG {
            let out = NSMutableData()
            guard let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImageFromSource(dst, src, 0, nil)
            guard CGImageDestinationFinalize(dst) else { return nil }
            png = out as Data
        }
        guard png.count <= maxBytes else { return nil }
        let name = SHA256.hash(data: png).prefix(16).map { String(format: "%02x", $0) }.joined() + ".png"
        return (ClipImage(file: name, width: w, height: h, bytes: png.count), png)
    }

    static func write(_ png: Data, _ i: ClipImage) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let to = url(i)
        if fm.fileExists(atPath: to.path) { return true }
        guard (try? png.write(to: to, options: [.atomic, .completeFileProtection])) != nil else { return false }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: to.path)
        return true
    }

    static func remove(_ names: Set<String>) {
        for n in names where isOurs(n) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(n)) }
    }

    static func isOurs(_ name: String) -> Bool { name.range(of: "^[0-9a-f]{32}\\.png$", options: .regularExpression) != nil }

    /// Which unpinned pictures go, given newest first.
    static func excess(_ items: [ClipItem]) -> Set<UUID> {
        var n = 0, total = 0, out: Set<UUID> = []
        for i in items where !i.pinned {
            guard let img = i.image else { continue }
            n += 1; total += img.bytes
            if n > keep || total > keepBytes { out.insert(i.id) }
        }
        return out
    }

    // MARK: Small versions for the lists

    private static let cache: NSCache<NSString, NSImage> = { let c = NSCache<NSString, NSImage>(); c.countLimit = 120; return c }()

    static func cached(_ i: ClipImage) -> NSImage? { cache.object(forKey: i.file as NSString) }

    static func thumbnail(_ i: ClipImage) async -> NSImage? {
        if let hit = cached(i) { return hit }
        let from = url(i)
        let cg = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            guard let src = CGImageSourceCreateWithURL(from as CFURL, nil) else { return nil }
            return CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                                kCGImageSourceThumbnailMaxPixelSize: 260] as CFDictionary)
        }.value
        guard let cg else { return nil }
        let img = NSImage(cgImage: cg, size: .zero)
        cache.setObject(img, forKey: i.file as NSString)
        return img
    }
}

/// Puts a picture on the clipboard as PNG, and as TIFF for older apps, but only makes the TIFF if one asks for it.
final class ClipImageProvider: NSObject, NSPasteboardItemDataProvider {
    private let png: Data
    init(png: Data) { self.png = png }

    static func put(_ png: Data, on pb: NSPasteboard) {
        let item = NSPasteboardItem()
        item.setData(png, forType: .png)
        item.setDataProvider(ClipImageProvider(png: png), forTypes: [.tiff])
        pb.clearContents()
        pb.writeObjects([item])
    }

    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        if type == .tiff, let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { item.setData(tiff, forType: .tiff) }
    }
}

struct ClipThumb: View {
    var image: ClipImage
    @State private var shown: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Ink.o(0.07))
            if let shown { Image(nsImage: shown).resizable().scaledToFit() }
            else if UsageStore.shared.demo {
                LinearGradient(colors: [Theme.hex(0x5E5CE6), Theme.hex(0xE11D48), Theme.hex(0xFFB340)], startPoint: .bottomLeading, endPoint: .topTrailing)
            } else { Image(systemName: "photo").foregroundStyle(Ink.o(0.4)) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .task(id: image.file) { shown = ClipImages.cached(image); if shown == nil { shown = await ClipImages.thumbnail(image) } }
    }
}
