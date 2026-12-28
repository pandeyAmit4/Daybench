import AppKit
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Blur / redaction engine

enum BlurStyle: String, CaseIterable, Identifiable, Codable {
    case blur = "Blur"
    case pixelate = "Pixelate"
    var id: String { rawValue }
}

/// Normalized rectangle (0…1) in top-left image coordinates.
struct BlurRegion: Identifiable, Hashable, Codable {
    var id = UUID()
    var rect: CGRect

    init(id: UUID = UUID(), rect: CGRect) {
        self.id = id
        let minX = max(0, min(1, rect.minX))
        let minY = max(0, min(1, rect.minY))
        let maxX = max(minX, min(1, rect.maxX))
        let maxY = max(minY, min(1, rect.maxY))
        self.rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

enum ScreenshotBlur {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    /// Applies Gaussian blur or pixelation only inside the requested normalized regions.
    nonisolated static func render(_ image: CGImage, regions: [BlurRegion], style: BlurStyle, strength: Double = 0.6) -> CGImage? {
        guard !regions.isEmpty else { return image }
        let base = CIImage(cgImage: image)
        let extent = base.extent
        let minDim = min(extent.width, extent.height)
        let clampedStrength = max(0.0, min(1.0, strength))

        let filtered: CIImage
        switch style {
        case .blur:
            // Strong floor so small text (like API keys in tight crops) is unreadable even at the lowest strength.
            let radius = max(18.0, minDim * 0.04) * (1.0 + clampedStrength * 1.2)
            guard let f = CIFilter(name: "CIGaussianBlur") else { return nil }
            f.setValue(base.clampedToExtent(), forKey: kCIInputImageKey)
            f.setValue(radius, forKey: kCIInputRadiusKey)
            guard let out = f.outputImage?.cropped(to: extent) else { return nil }
            filtered = out
        case .pixelate:
            let scale = max(16.0, minDim * 0.035) * (1.0 + clampedStrength * 1.1)
            guard let f = CIFilter(name: "CIPixellate") else { return nil }
            f.setValue(base.clampedToExtent(), forKey: kCIInputImageKey)
            f.setValue(scale, forKey: kCIInputScaleKey)
            f.setValue(CIVector(x: extent.midX, y: extent.midY), forKey: kCIInputCenterKey)
            guard let out = f.outputImage?.cropped(to: extent) else { return nil }
            filtered = out
        }

        var composed = base
        for r in regions where r.rect.width > 0.002 && r.rect.height > 0.002 {
            // Convert top-left normalized coordinates to CoreImage bottom-left pixel coordinates.
            let px = extent.origin.x + r.rect.minX * extent.width
            let py = extent.origin.y + (1.0 - r.rect.maxY) * extent.height
            let pw = r.rect.width * extent.width
            let ph = r.rect.height * extent.height
            let patchRect = CGRect(x: px, y: py, width: pw, height: ph).intersection(extent).integral
            guard !patchRect.isEmpty else { continue }
            let patch = filtered.cropped(to: patchRect)
            composed = patch.composited(over: composed)
        }
        return context.createCGImage(composed, from: extent)
    }

    nonisolated static func pngData(of image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dst = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, image, nil)
        guard CGImageDestinationFinalize(dst) else { return nil }
        return out as Data
    }
}

// MARK: - Floating pinned screenshots

struct PinnedShot: Identifiable {
    let id = UUID()
    var image: NSImage
    var pixelWidth: Int
    var pixelHeight: Int
    var pinnedAt = Date()
}

private final class PinnedShotPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var onEscape: (() -> Void)?

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

@MainActor @Observable
final class ScreenshotPinStore {
    static let shared = ScreenshotPinStore()

    private(set) var pins: [PinnedShot] = []
    @ObservationIgnored private var panels: [UUID: PinnedShotPanel] = [:]

    func pin(_ image: NSImage) {
        let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        let pxW = cg?.width ?? max(1, Int(image.size.width))
        let pxH = cg?.height ?? max(1, Int(image.size.height))
        let shot = PinnedShot(image: image, pixelWidth: pxW, pixelHeight: pxH)
        pins.append(shot)

        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        let scale = screen?.backingScaleFactor ?? 2.0
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var w = CGFloat(pxW) / scale
        var h = CGFloat(pxH) / scale
        let maxW = visible.width * 0.62
        let maxH = visible.height * 0.62
        if w > maxW || h > maxH {
            let ratio = min(maxW / max(w, 1), maxH / max(h, 1))
            w *= ratio; h *= ratio
        }
        w = max(160, w)
        h = max(100, h)

        let stagger = CGFloat((pins.count - 1) % 6) * 24
        let origin = NSPoint(
            x: visible.midX - w / 2 + stagger,
            y: visible.midY - h / 2 - stagger
        )

        let panel = PinnedShotPanel(
            contentRect: NSRect(origin: origin, size: NSSize(width: w, height: h)),
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.contentAspectRatio = NSSize(width: max(1, pxW), height: max(1, pxH))
        panel.minSize = NSSize(width: 140, height: 90)
        let id = shot.id
        panel.onEscape = { [weak self] in self?.close(id) }
        panel.contentView = NSHostingView(rootView: PinnedShotView(
            image: image,
            onCopy: { Self.copyImage(image) },
            onBlur: { ScreenshotModel.shared.loadForBlur(image) },
            onOpacity: { [weak panel] translucent in panel?.alphaValue = translucent ? 0.55 : 1.0 },
            onClose: { [weak self] in self?.close(id) }
        ))
        panels[id] = panel
        panel.orderFrontRegardless()
        Toast.shared.show("Screenshot pinned on screen")
    }

    func close(_ id: UUID) {
        panels[id]?.orderOut(nil)
        panels.removeValue(forKey: id)
        pins.removeAll { $0.id == id }
    }

    func closeAll() {
        let count = pins.count
        for p in panels.values { p.orderOut(nil) }
        panels.removeAll()
        pins.removeAll()
        if count > 0 { Toast.shared.show("Closed \(count) pinned screenshot\(count == 1 ? "" : "s")") }
    }

    func focus(_ id: UUID) {
        panels[id]?.orderFrontRegardless()
    }

    func pinFromClipboard() {
        guard let img = NSPasteboard.general.readObjects(forClasses: [NSImage.self])?.first as? NSImage else {
            Toast.shared.show("No image on the clipboard. Press ⌃⇧⌘4 first.")
            return
        }
        pin(img)
    }

    func captureAndPin() {
        let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        guard CGPreflightScreenCaptureAccess() else {
            _ = CGRequestScreenCaptureAccess()
            if !inFront { NudgeCenter.openMain?(); ToolboxStore.shared.show(.screenshots) }
            ScreenshotModel.shared.refreshPermission()
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-pin-\(UUID().uuidString).png")
        let window = inFront ? NSApp.windows.first { $0.title == Brand.name && $0.isVisible } : nil
        window?.orderOut(nil)
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            _ = await Shell.run("/usr/sbin/screencapture", ["-i", "-x", tmp.path])
            if inFront { TextGrabModel.bringBack(window) }
            if let img = NSImage(contentsOf: tmp) {
                try? FileManager.default.removeItem(at: tmp)
                pin(img)
            }
        }
    }

    static func copyImage(_ image: NSImage) {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let png = ScreenshotBlur.pngData(of: cg) else {
            Toast.shared.show("Couldn't copy screenshot")
            return
        }
        ClipboardStore.shared.ignoreNextChange()
        ClipImageProvider.put(png, on: .general)
        Toast.shared.show("Screenshot copied")
    }
}

private struct PinnedShotView: View {
    var image: NSImage
    var onCopy: () -> Void
    var onBlur: () -> Void
    var onOpacity: (Bool) -> Void
    var onClose: () -> Void

    @State private var hover = false
    @State private var translucent = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack(alignment: .topTrailing) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(shape)
                .overlay(shape.strokeBorder(Surface.highContrast ? Theme.current.borderStroke : Color.white.opacity(0.28), lineWidth: Surface.highContrast ? 2 : 1))
                .onTapGesture(count: 2) {
                    translucent.toggle()
                    onOpacity(translucent)
                }

            if hover {
                HStack(spacing: 4) {
                    pinButton(translucent ? "circle.lefthalf.filled" : "circle.fill", help: translucent ? "Full opacity (double-click)" : "See through (double-click)") {
                        translucent.toggle()
                        onOpacity(translucent)
                    }
                    pinButton("drop.halffull", help: "Blur parts of this screenshot") { onBlur() }
                    pinButton("doc.on.doc", help: "Copy screenshot") { onCopy() }
                    pinButton("xmark", help: "Close pin (Esc)") { onClose() }
                }
                .padding(5)
                .background {
                    Capsule().fill(Surface.effectiveGlass ? Color.black.opacity(0.62) : Color.black.opacity(0.88))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(Surface.highContrast ? 0.55 : 0.2), lineWidth: 1))
                }
                .padding(8)
                .transition(.opacity)
            }
        }
        .onHover { h in withAnimation(.easeOut(duration: 0.14)) { hover = h } }
        .contextMenu {
            Button("Copy Screenshot", systemImage: "doc.on.doc") { onCopy() }
            Button("Blur in Daybench", systemImage: "drop.halffull") { onBlur() }
            Button(translucent ? "Full Opacity" : "Translucent (55%)", systemImage: "circle.lefthalf.filled") {
                translucent.toggle()
                onOpacity(translucent)
            }
            Divider()
            Button("Close Pin", role: .destructive) { onClose() }
        }
    }

    private func pinButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Blur editor model & view

@MainActor @Observable
final class ScreenshotModel {
    static let shared = ScreenshotModel()

    private(set) var source: NSImage?
    private(set) var rendered: NSImage?
    @ObservationIgnored private var sourceCG: CGImage?
    @ObservationIgnored private var renderGen = 0

    var regions: [BlurRegion] = [] { didSet { rerender() } }
    var style: BlurStyle = .blur { didSet { rerender() } }
    var strength: Double = 0.6 { didSet { rerender() } }
    var working = false
    var message: String?
    var canCapture = CGPreflightScreenCaptureAccess()

    func refreshPermission() { canCapture = CGPreflightScreenCaptureAccess() }

    func load(_ image: NSImage) {
        source = image
        sourceCG = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        regions = []
        rendered = image
        message = nil
    }

    func loadForBlur(_ image: NSImage) {
        load(image)
        NudgeCenter.openMain?()
        ToolboxStore.shared.show(.screenshots)
        NSApp.activate()
    }

    func captureForBlur() {
        refreshPermission()
        let inFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier
        guard canCapture else {
            _ = CGRequestScreenCaptureAccess()
            refreshPermission()
            if !inFront { NudgeCenter.openMain?(); ToolboxStore.shared.show(.screenshots) }
            return
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("daybench-shot-\(UUID().uuidString).png")
        working = true; message = nil
        let window = inFront ? NSApp.windows.first { $0.title == Brand.name && $0.isVisible } : nil
        window?.orderOut(nil)
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            _ = await Shell.run("/usr/sbin/screencapture", ["-i", "-x", tmp.path])
            TextGrabModel.bringBack(window)
            working = false
            if let img = NSImage(contentsOf: tmp) {
                try? FileManager.default.removeItem(at: tmp)
                load(img)
                ToolboxStore.shared.show(.screenshots)
            } else {
                refreshPermission()
                message = canCapture ? "Nothing was captured. Drag across the area you want, or press Esc to cancel."
                                     : "macOS blocked the capture. Turn on Daybench in Screen Recording settings below."
            }
        }
    }

    func loadFromClipboard() {
        guard let img = NSPasteboard.general.readObjects(forClasses: [NSImage.self])?.first as? NSImage else {
            message = "There's no image on the clipboard. Press ⌃⇧⌘4, drag across an area, then click this again."
            return
        }
        load(img)
    }

    func loadFromFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let img = NSImage(contentsOf: url) else { return }
        load(img)
    }

    func addRegion(_ rect: CGRect) {
        guard rect.width >= 0.008, rect.height >= 0.008 else { return }
        regions.append(BlurRegion(rect: rect))
    }

    func undoRegion() {
        guard !regions.isEmpty else { return }
        regions.removeLast()
    }

    func removeRegion(_ id: UUID) {
        regions.removeAll { $0.id == id }
    }

    func clearRegions() {
        regions = []
    }

    private func rerender() {
        guard let cg = sourceCG else { rendered = source; return }
        if regions.isEmpty { rendered = source; return }
        renderGen += 1
        let gen = renderGen
        let regs = regions, st = style, str = strength
        Task {
            let out = await Task.detached(priority: .userInitiated) {
                ScreenshotBlur.render(cg, regions: regs, style: st, strength: str)
            }.value
            guard gen == renderGen, let out else { return }
            rendered = NSImage(cgImage: out, size: NSSize(width: out.width, height: out.height))
        }
    }

    private func finalCGImage() -> CGImage? {
        guard let cg = sourceCG else { return nil }
        guard !regions.isEmpty else { return cg }
        // Never fall back to the unredacted original if blurring fails.
        return ScreenshotBlur.render(cg, regions: regions, style: style, strength: strength)
    }

    func copyResult() {
        guard sourceCG != nil else { Toast.shared.show("No screenshot loaded"); return }
        guard let cg = finalCGImage(), let png = ScreenshotBlur.pngData(of: cg) else {
            Toast.shared.show("Couldn't blur screenshot — nothing was copied")
            return
        }
        ClipboardStore.shared.ignoreNextChange()
        ClipImageProvider.put(png, on: .general)
        Toast.shared.show(regions.isEmpty ? "Screenshot copied" : "Blurred screenshot copied")
    }

    func saveResult() {
        guard sourceCG != nil else { return }
        guard let cg = finalCGImage(), let png = ScreenshotBlur.pngData(of: cg) else {
            Toast.shared.show("Couldn't blur screenshot — nothing was saved")
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "Screenshot-\(LiveTracker.dayFormatter.string(from: Date())).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if (try? png.write(to: url, options: .atomic)) != nil {
            Toast.shared.show("Saved \(url.lastPathComponent)")
        }
    }

    func pinResult() {
        guard sourceCG != nil else { return }
        guard let cg = finalCGImage() else {
            Toast.shared.show("Couldn't blur screenshot — nothing was pinned")
            return
        }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        ScreenshotPinStore.shared.pin(img)
    }
}

struct ScreenshotsView: View {
    @State private var model = ScreenshotModel.shared
    @State private var pins = ScreenshotPinStore.shared

    var body: some View {
        VStack(spacing: 18) {
            FlowRow(spacing: 10) {
                Button { model.captureForBlur() } label: { Label("Capture to Blur", systemImage: "viewfinder") }
                    .accentButton()
                Button { pins.captureAndPin() } label: { Label("Capture & Pin", systemImage: "pin.fill") }
                    .softButton()
                Button { model.loadFromClipboard() } label: { Label("Blur Copied Image", systemImage: "doc.on.clipboard") }
                    .softButton()
                    .help("Press ⌃⇧⌘4 to copy an area with macOS, then blur sensitive details here")
                Button { pins.pinFromClipboard() } label: { Label("Pin Copied Image", systemImage: "pin") }
                    .softButton()
                Button { model.loadFromFile() } label: { Label("Open Image…", systemImage: "photo") }
                    .softButton()
                if model.working { ProgressView().controlSize(.small) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassCard(padding: 16)
            .dropDestination(for: Data.self) { items, _ in
                guard let d = items.first, let img = NSImage(data: d) else { return false }
                model.load(img)
                return true
            }

            if !model.canCapture {
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: "rectangle.dashed.badge.record").font(.system(size: 22)).foregroundStyle(ToolID.screenshots.tint)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Capturing an area needs Screen Recording permission").font(.system(size: 13.5, weight: .semibold))
                        Text("Daybench only captures the area you drag across. If you'd rather not allow it, press ⌃⇧⌘4 with macOS and use “Blur Copied Image” or “Pin Copied Image”.")
                            .font(.system(size: 12)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            Button("Open Screen Recording Settings") {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                            }
                            .accentButton(compact: true)
                            Button("Relaunch Daybench") { Relauncher.relaunch() }.softButton(compact: true)
                        }
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                }
                .glassCard(padding: 18)
            }

            if let m = model.message {
                Label(m, systemImage: "info.circle").font(.system(size: 12.5)).foregroundStyle(Ink.o(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 14)
            }

            if let img = model.rendered ?? model.source {
                ToolCard("Blur sensitive details", symbol: "drop.halffull", accessory: {
                    HStack(spacing: 8) {
                        Picker("Style", selection: $model.style) {
                            ForEach(BlurStyle.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented).tint(Theme.current.accentFill).labelsHidden().frame(width: 150)
                        Button("Undo") { model.undoRegion() }
                            .softButton(compact: true).disabled(model.regions.isEmpty)
                            .keyboardShortcut("z", modifiers: [.command])
                        Button("Clear") { model.clearRegions() }
                            .softButton(compact: true).disabled(model.regions.isEmpty)
                    }
                }) {
                    VStack(spacing: 14) {
                        BlurCanvas(image: img, regions: model.regions, onAdd: { model.addRegion($0) }, onRemove: { model.removeRegion($0) })
                            .frame(minHeight: 320, maxHeight: 500)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Ink.o(0.04)))

                        FlowRow(spacing: 12) {
                            HStack(spacing: 8) {
                                Text("Strength").font(.system(size: 12)).foregroundStyle(Ink.o(0.6))
                                Slider(value: $model.strength, in: 0.2...1.0).frame(width: 120)
                            }
                            Text(model.regions.isEmpty ? "Drag across anything you want to hide." : "\(model.regions.count) hidden area\(model.regions.count == 1 ? "" : "s")")
                                .font(.system(size: 12)).foregroundStyle(Ink.o(0.55))
                            Spacer(minLength: 8)
                            Button { model.pinResult() } label: { Label("Pin on Screen", systemImage: "pin") }
                                .softButton(compact: true)
                            Button { model.saveResult() } label: { Label("Save PNG…", systemImage: "square.and.arrow.down") }
                                .softButton(compact: true)
                            Button { model.copyResult() } label: { Label("Copy", systemImage: "doc.on.doc") }
                                .accentButton(compact: true)
                        }
                    }
                }
            } else {
                ToolCard("Blur and pin", symbol: "camera.viewfinder") {
                    Text("Capture part of the screen, paste a screenshot with ⌃⇧⌘4, or drop an image onto the bar above. Drag boxes over API keys, emails or names to blur them, or pin any screenshot so it floats above your other windows while you work.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6)).fixedSize(horizontal: false, vertical: true)
                }
            }

            if !pins.pins.isEmpty {
                ToolCard("Pinned on screen", symbol: "pin.fill", accessory: {
                    Button("Close All") { pins.closeAll() }.softButton(compact: true)
                }) {
                    VStack(spacing: 8) {
                        ForEach(pins.pins) { p in
                            HStack(spacing: 12) {
                                Image(nsImage: p.image)
                                    .resizable().scaledToFit()
                                    .frame(width: 64, height: 42)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Ink.o(0.06)))
                                    .clipShape(RoundedRectangle(cornerRadius: 6))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Screenshot · \(p.pixelWidth) × \(p.pixelHeight)").font(.system(size: 12.5, weight: .semibold))
                                    Text("Pinned \(p.pinnedAt.formatted(.relative(presentation: .named))) · double-click pin to toggle opacity")
                                        .font(.system(size: 11)).foregroundStyle(Ink.o(0.5))
                                }
                                Spacer()
                                Button("Show") { pins.focus(p.id) }.softButton(compact: true)
                                Button("Blur") { model.load(p.image) }.softButton(compact: true)
                                Button { pins.close(p.id) } label: { Image(systemName: "xmark") }
                                    .softButton(compact: true).help("Close pin")
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Ink.o(0.04)))
                        }
                    }
                }
            }
        }
        .onAppear { model.refreshPermission() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshPermission() }
    }
}

private struct BlurCanvas: View {
    var image: NSImage
    var regions: [BlurRegion]
    var onAdd: (CGRect) -> Void
    var onRemove: (UUID) -> Void

    @State private var dragStart: CGPoint?
    @State private var dragCurrent: CGPoint?
    @State private var hoveredRegion: UUID?
    @State private var cursorPushed = false

    private func imageFrame(in container: CGSize) -> CGRect {
        let imgSize = image.size
        guard imgSize.width > 0, imgSize.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / imgSize.width, container.height / imgSize.height)
        let w = imgSize.width * scale
        let h = imgSize.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }

    var body: some View {
        GeometryReader { geo in
            let frame = imageFrame(in: geo.size)
            ZStack(alignment: .topLeading) {
                Image(nsImage: image)
                    .resizable()
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                ForEach(regions) { region in
                    let r = CGRect(
                        x: frame.minX + region.rect.minX * frame.width,
                        y: frame.minY + region.rect.minY * frame.height,
                        width: region.rect.width * frame.width,
                        height: region.rect.height * frame.height
                    )
                    let isHover = hoveredRegion == region.id
                    ZStack(alignment: .topTrailing) {
                        Rectangle()
                            .strokeBorder(Color.white.opacity(isHover ? 0.9 : 0.45), style: StrokeStyle(lineWidth: isHover ? 1.5 : 1, dash: [4, 3]))
                            .background(Color.black.opacity(isHover ? 0.12 : 0.001))
                        if isHover {
                            Button { onRemove(region.id) } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.white, .black.opacity(0.75))
                            }
                            .buttonStyle(.plain)
                            .padding(3)
                            .help("Remove this blur area")
                        }
                    }
                    .frame(width: max(8, r.width), height: max(8, r.height))
                    .offset(x: r.minX, y: r.minY)
                    .onHover { hoveredRegion = $0 ? region.id : (hoveredRegion == region.id ? nil : hoveredRegion) }
                }

                if let a = dragStart, let b = dragCurrent {
                    let live = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)).intersection(frame)
                    if !live.isEmpty {
                        Rectangle()
                            .fill(Theme.current.accent.opacity(0.18))
                            .overlay(Rectangle().strokeBorder(Theme.current.accent, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
                            .frame(width: live.width, height: live.height)
                            .offset(x: live.minX, y: live.minY)
                            .allowsHitTesting(false)
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        if dragStart == nil { dragStart = value.startLocation }
                        dragCurrent = value.location
                    }
                    .onEnded { value in
                        defer { dragStart = nil; dragCurrent = nil }
                        guard frame.width > 0, frame.height > 0 else { return }
                        let a = value.startLocation, b = value.location
                        let raw = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)).intersection(frame)
                        guard !raw.isEmpty else { return }
                        let norm = CGRect(
                            x: (raw.minX - frame.minX) / frame.width,
                            y: (raw.minY - frame.minY) / frame.height,
                            width: raw.width / frame.width,
                            height: raw.height / frame.height
                        )
                        onAdd(norm)
                    }
            )
            .onHover { inside in
                if inside && !cursorPushed { NSCursor.crosshair.push(); cursorPushed = true }
                else if !inside && cursorPushed { NSCursor.pop(); cursorPushed = false }
            }
            .onDisappear {
                if cursorPushed { NSCursor.pop(); cursorPushed = false }
            }
        }
    }
}
