import AppKit
import SwiftUI

/// Clipboard history over whatever app you're in: pick something and it's pasted right there.
final class ClipBar: FloatingBar {
    static let shared = ClipBar(size: NSSize(width: 560, height: 460))
    fileprivate let model = ClipBarModel()

    override func show() { model.reset(); super.show() }
    override func content() -> AnyView { AnyView(ClipBarView(model: model) { self.close() }) }
    override func pressed(digit: Int) -> Bool {
        guard model.results.indices.contains(digit - 1) else { return false }
        choose(model.results[digit - 1])
        return true
    }

    fileprivate func choose(_ item: ClipItem, pasting: Bool = true) {
        close()
        guard ClipboardStore.shared.use(item) else { Toast.shared.show(ClipboardStore.noPicture); return }
        guard pasting else { Toast.shared.show("Copied"); return }
        guard AXIsProcessTrusted() else {
            Toast.shared.show("Copied. Press ⌘V to paste, or allow Accessibility and Daybench does it for you.")
            return
        }
        // Give the app in front a moment to get the keyboard back.
        Task { try? await Task.sleep(for: .milliseconds(90)); Self.pressPaste() }
    }

    private static func pressPaste() {
        let key = Shortcut.keyCode(for: "v") ?? 9
        let source = CGEventSource(stateID: .combinedSessionState)
        // Keys still held from the shortcut (⌃⌥) mustn't turn this into something else.
        source?.setLocalEventsFilterDuringSuppressionState([.permitLocalMouseEvents, .permitSystemDefinedEvents], state: .eventSuppressionStateSuppressionInterval)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cgSessionEventTap)
        }
    }
}

@MainActor @Observable
final class ClipBarModel {
    var query = ""
    var filter: ClipFilter = .all
    var selection = 0
    func reset() { query = ""; filter = .all; selection = 0 }
    var results: [ClipItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        // Newest first while browsing: you usually want the thing from a minute ago. Pins stay findable by typing.
        let all = ClipboardStore.shared.items
        let byKind = filter == .all ? all : all.filter { filter.matches($0) }
        return Array((q.isEmpty ? byKind : byKind.filter { $0.matches(q) }).prefix(60))
    }
}

private struct ClipBarView: View {
    @Bindable var model: ClipBarModel
    var close: () -> Void
    @State private var clip = ClipboardStore.shared
    @State private var perms = Permissions.shared
    @State private var scrollTo = 0
    @State private var lastMouse = NSEvent.mouseLocation
    @FocusState private var focused: Bool

    var body: some View {
        let t = Theme.current
        let results = model.results
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "list.clipboard.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(t.accent)
                TextField("Search what you copied", text: $model.query)
                    .textFieldStyle(.plain).font(.system(size: 18))
                    .focused($focused)
                    .onSubmit { pick(results, NSEvent.modifierFlags.contains(.option)) }
                    .onChange(of: model.query) { model.selection = 0; scrollTo = 0 }
                    .onKeyPress(.downArrow) { move(1, results.count) }
                    .onKeyPress(.upArrow) { move(-1, results.count) }
            }
            .padding(.horizontal, 20).padding(.vertical, 15)
            if clip.enabled {
                HStack(spacing: 6) {
                    ForEach(ClipFilter.allCases) { f in
                        Button(f.rawValue) { model.filter = f; model.selection = 0; scrollTo = 0 }
                            .softButton(compact: true, selected: model.filter == f)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.bottom, 10)
            }
            Divider().opacity(0.4)
            if !clip.enabled {
                VStack(spacing: 12) {
                    Text("Clipboard history is off").font(.system(size: 15, weight: .semibold))
                    Text("Turn it on and what you copy from now on shows up here. It stays on this Mac, and anything a password manager marks as private is never saved.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.o(0.6)).multilineTextAlignment(.center).frame(maxWidth: 380)
                    Button("Turn On") { clip.enabled = true }.accentButton()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if results.isEmpty {
                Text(clip.items.isEmpty ? "Copy something and it shows up here." : "Nothing you copied matches.")
                    .font(.system(size: 13)).foregroundStyle(Ink.o(0.5)).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(results.enumerated()), id: \.element.id) { i, item in
                                row(item, i).id(i)
                                    .onTapGesture { model.selection = i; pick(results, NSEvent.modifierFlags.contains(.option)) }
                                    .onHover { inside in
                                        let now = NSEvent.mouseLocation
                                        if inside && now != lastMouse { model.selection = i }
                                        lastMouse = now
                                    }
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: scrollTo) { proxy.scrollTo(scrollTo) }
                }
                Divider().opacity(0.4)
                HStack(spacing: 14) {
                    Text(perms.accessibility ? "↩ Paste" : "↩ Copy")
                    if perms.accessibility { Text("⌥↩ Copy only") }
                    Spacer()
                    if perms.accessibility { Text("⌘1–9 Quick paste") }
                    else { Button("Allow pasting…") { close(); perms.grant(.accessibility) }.buttonStyle(.plain).foregroundStyle(t.accent) }
                }
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.o(0.55))
                .padding(.horizontal, 20).padding(.vertical, 10)
            }
        }
        .frame(width: 560, height: 460, alignment: .top)
        .background {
            if Surface.glassCards {
                Color.clear.glassEffect(.regular.tint(t.base.opacity(t.isLight ? 0.2 : 0.5)), in: shape)
            } else {
                shape.fill(t.solidFill).background(shape.fill(t.base))
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Surface.highContrast || !Surface.glassCards ? t.borderStroke : Color.white.opacity(0.14), lineWidth: t.borderWidth))
        .onKeyPress(.escape) { close(); return .handled }
        .onAppear { focused = true }
        .tint(t.accent)
    }

    private func move(_ by: Int, _ count: Int) -> KeyPress.Result {
        model.selection = max(0, min(count - 1, model.selection + by)); scrollTo = model.selection
        return .handled
    }

    private func pick(_ results: [ClipItem], _ copyOnly: Bool) {
        guard results.indices.contains(model.selection) else { return }
        ClipBar.shared.choose(results[model.selection], pasting: !copyOnly)
    }

    private func row(_ item: ClipItem, _ i: Int) -> some View {
        HStack(spacing: 12) {
            Group {
                if let img = item.image { ClipThumb(image: img) }
                else if item.isColor, let c = Color(hex: item.text) { RoundedRectangle(cornerRadius: 6).fill(c) }
                else if let app = item.app { AppIcon(id: app, size: 24) }
                else { Image(systemName: item.isLink ? "link" : "text.alignleft").foregroundStyle(Ink.o(0.5)) }
            }
            .frame(width: item.image == nil ? 24 : 72, height: item.image == nil ? 24 : 46)
            Text(item.label.prefix(300).split(whereSeparator: \.isNewline).joined(separator: " ⏎ ").trimmingCharacters(in: .whitespaces))
                .font(.system(size: 13)).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if item.pinned { Image(systemName: "pin.fill").font(.system(size: 10)).foregroundStyle(Theme.current.accent) }
            if i < 9 { Text("⌘\(i + 1)").font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(Ink.o(0.45)) }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(i == model.selection ? Theme.current.accent.opacity(0.18) : .clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}
