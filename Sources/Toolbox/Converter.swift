import AVFoundation
import AppKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Converts and shrinks images, PDFs and videos with what macOS already has. The original is never touched.
enum Convert {
    enum ImageFormat: String, CaseIterable, Identifiable, Sendable {
        case jpeg = "JPEG", png = "PNG", heic = "HEIC"
        var id: String { rawValue }
        var type: UTType { self == .jpeg ? .jpeg : self == .png ? .png : .heic }
        var ext: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
    }

    struct Options: Equatable, Sendable {
        var format = ImageFormat.jpeg
        var maxSide: Int?                // nil keeps the size
        var quality = 0.8
        var strip = true                 // leaves out where and when it was taken, and with what
        var video = AVAssetExportPreset1920x1080
    }

    enum Failure: LocalizedError {
        case unreadable, notSmaller, unsupported, locked
        var errorDescription: String? {
            switch self {
            case .unreadable: "Couldn't be read"
            case .notSmaller: "Already as small as it gets"
            case .unsupported: "Not an image, PDF or video"
            case .locked: "Protected with a password"
            }
        }
    }

    static func bytes(_ u: URL) -> Int64 { Int64((try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0) }

    /// "photo.jpg", then "photo 2.jpg": never one that exists.
    static func freeName(_ folder: URL, _ base: String, _ ext: String) -> URL {
        var u = folder.appendingPathComponent(base).appendingPathExtension(ext), n = 2
        while FileManager.default.fileExists(atPath: u.path) { u = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(ext); n += 1 }
        return u
    }

    static func run(_ file: URL, _ o: Options) async throws -> URL {
        let type = (try? file.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: file.pathExtension)
        guard let type else { throw Failure.unsupported }
        let folder = file.deletingLastPathComponent(), base = file.deletingPathExtension().lastPathComponent
        if type.conforms(to: .pdf) { return try pdf(file, to: freeName(folder, base + " small", "pdf")) }
        if type.conforms(to: .image) { return try image(file, to: freeName(folder, base, o.format.ext), o) }
        if type.conforms(to: .audiovisualContent) { return try await video(file, to: freeName(folder, base, "mp4"), o) }
        throw Failure.unsupported
    }

    static func image(_ file: URL, to out: URL, _ o: Options) throws -> URL {
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int else { throw Failure.unreadable }
        let side = min(max(w, h), o.maxSide ?? .max)
        // One call that resizes and turns the picture the right way up.
        let make: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side]
        guard var img = CGImageSourceCreateThumbnailAtIndex(src, 0, make as CFDictionary) else { throw Failure.unreadable }
        if o.format == .jpeg, ![.none, .noneSkipLast, .noneSkipFirst].contains(img.alphaInfo) { img = onWhite(img) ?? img }
        var write: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: o.quality]
        if !o.strip {
            for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyIPTCDictionary] { if let v = props[k] { write[k] = v } }
            if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { tiff[kCGImagePropertyTIFFOrientation] = 1; write[kCGImagePropertyTIFFDictionary] = tiff }
        }
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, o.format.type.identifier as CFString, 1, nil) else { throw Failure.unsupported }
        CGImageDestinationAddImage(dest, img, write as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { try? FileManager.default.removeItem(at: out); throw Failure.unreadable }
        return out
    }

    /// JPEG has no transparency, and see-through parts would turn black.
    private static func onWhite(_ i: CGImage) -> CGImage? {
        guard let c = CGContext(data: nil, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: i.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let r = CGRect(x: 0, y: 0, width: i.width, height: i.height)
        c.setFillColor(.white); c.fill(r); c.draw(i, in: r)
        return c.makeImage()
    }

    static func pdf(_ file: URL, to out: URL) throws -> URL {
        guard let doc = PDFDocument(url: file) else { throw Failure.unreadable }
        guard !doc.isLocked else { throw Failure.locked }
        guard doc.write(to: out, withOptions: [.saveImagesAsJPEGOption: true, .optimizeImagesForScreenOption: true]) else { throw Failure.unreadable }
        if Convert.bytes(out) >= Convert.bytes(file) { try? FileManager.default.removeItem(at: out); throw Failure.notSmaller }
        return out
    }

    static func video(_ file: URL, to out: URL, _ o: Options) async throws -> URL {
        guard let s = AVAssetExportSession(asset: AVURLAsset(url: file), presetName: o.video) else { throw Failure.unreadable }
        s.shouldOptimizeForNetworkUse = true
        if o.strip { s.metadataItemFilter = .forSharing() }
        do { try await s.export(to: out, as: .mp4) } catch { try? FileManager.default.removeItem(at: out); throw Failure.unreadable }
        return out
    }
}

@MainActor @Observable
final class ConverterModel {
    static let shared = ConverterModel()
    struct Job: Identifiable {
        let id = UUID()
        var source: URL
        var before: Int64
        var result: URL?
        var after: Int64 = 0
        var error: String?
        var done: Bool { result != nil || error != nil }
    }
    var options = Convert.Options()
    private(set) var jobs: [Job] = []
    private(set) var working = false

    func add(_ files: [URL]) {
        jobs.insert(contentsOf: files.map { Job(source: $0, before: Convert.bytes($0)) }, at: 0)
        guard !working else { return }
        working = true
        Task {
            while let i = jobs.lastIndex(where: { !$0.done }) {
                let job = jobs[i], o = options
                let r = await Task.detached(priority: .userInitiated) { () -> Result<URL, Error> in
                    do { return .success(try await Convert.run(job.source, o)) } catch { return .failure(error) }
                }.value
                guard let at = jobs.firstIndex(where: { $0.id == job.id }) else { continue }
                switch r {
                case .success(let u): jobs[at].result = u; jobs[at].after = Convert.bytes(u)
                case .failure(let e): jobs[at].error = e.localizedDescription
                }
            }
            working = false
        }
    }
    func clear() { jobs.removeAll(where: \.done) }

    func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.image, .pdf, .movie]
        p.allowsMultipleSelection = true
        p.prompt = "Convert"
        if p.runModal() == .OK { add(p.urls) }
    }
}

struct ConverterView: View {
    @Environment(\.narrowLayout) private var narrow
    @State private var model = ConverterModel.shared
    @State private var over = false

    var body: some View {
        VStack(spacing: 18) {
            AdaptiveColumns(equalHeight: false) {
                VStack(spacing: 12) {
                    Image(systemName: "square.and.arrow.down").font(.system(size: 30, weight: .light)).foregroundStyle(ToolID.converter.tint)
                    Text("Drop images, PDFs or videos").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.c)
                    Text("The new file is saved next to the original, which stays as it is.").font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).multilineTextAlignment(.center)
                    Button("Choose Files…") { model.choose() }.accentButton()
                }
                .frame(maxWidth: .infinity, minHeight: 210)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(over ? ToolID.converter.tint : Ink.o(0.18), style: StrokeStyle(lineWidth: over ? 2 : 1, dash: [6, 5])))
                .glassCard(padding: 16)
                .dropDestination(for: URL.self) { urls, _ in
                    let files = urls.filter(\.isFileURL)
                    model.add(files)
                    return !files.isEmpty
                } isTargeted: { over = $0 }

                ToolCard("Settings", symbol: "slider.horizontal.3") {
                    VStack(alignment: .leading, spacing: 13) {
                        option("Images to") {
                            Picker("Images to", selection: $model.options.format) { ForEach(Convert.ImageFormat.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).tint(Theme.current.accentFill)
                        }
                        option("Longest side") {
                            Picker("Longest side", selection: $model.options.maxSide) {
                                Text("Keep size").tag(Int?.none)
                                ForEach([3840, 2560, 1920, 1280, 640], id: \.self) { Text("\(String($0)) pixels").tag(Int?.some($0)) }
                            }
                        }
                        if model.options.format != .png {
                            option("Quality") {
                                HStack { Slider(value: $model.options.quality, in: 0.3...1); Text("\(Int((model.options.quality * 100).rounded()))%").font(.system(size: 11.5)).monospacedDigit().frame(width: 36) }
                            }
                        }
                        option("Videos to MP4") {
                            Picker("Videos to MP4", selection: $model.options.video) {
                                Text("4K").tag(AVAssetExportPreset3840x2160); Text("1080p").tag(AVAssetExportPreset1920x1080); Text("720p").tag(AVAssetExportPreset1280x720)
                            }.pickerStyle(.segmented).tint(Theme.current.accentFill)
                        }
                        Toggle("Leave out location and camera details", isOn: $model.options.strip).toggleStyle(.switch).controlSize(.small).font(.system(size: 12.5))
                        Text("PDFs are made smaller by compressing the pictures in them.").font(.system(size: 11.5)).foregroundStyle(Ink.o(0.55))
                    }
                }
                .frame(width: narrow ? nil : 380)
            }
            if !model.jobs.isEmpty {
                ToolCard("Files", symbol: "doc", accessory: { Button("Clear List") { model.clear() }.softButton(compact: true) }) {
                    VStack(spacing: 0) { ForEach(model.jobs) { row($0) } }
                }
            }
        }
    }

    private func option<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        HStack { Text(title).font(.system(size: 12.5)).foregroundStyle(Ink.o(0.75)); Spacer(minLength: 12); c().labelsHidden().frame(width: 200) }
    }

    private func row(_ j: ConverterModel.Job) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: (j.result ?? j.source).path)).resizable().frame(width: 26, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text((j.result ?? j.source).lastPathComponent).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.c).lineLimit(1).truncationMode(.middle)
                Text(j.error ?? (j.done ? "\(Fmt.bytes(j.before)) → \(Fmt.bytes(j.after))" : "Converting…")).font(.system(size: 11)).foregroundStyle(j.error == nil ? Ink.o(0.55) : Category.social.color)
            }
            Spacer()
            if let r = j.result {
                if j.before > 0, j.after < j.before { Text("\(Int((1 - Double(j.after) / Double(j.before)) * 100))% smaller").font(.system(size: 12, weight: .semibold)).foregroundStyle(ToolID.converter.tint) }
                Button("Show") { NSWorkspace.shared.activateFileViewerSelecting([r]) }.softButton(compact: true)
            } else if !j.done { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 7)
    }
}
