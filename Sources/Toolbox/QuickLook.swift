import AppKit
import Carbon.HIToolbox
import QuickLookUI
import SwiftUI

/// Previews any file or folder in macOS's Quick Look panel, toggled with Space in Cleaner and Storage.
@MainActor
final class FilePreview: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let shared = FilePreview()
    private var url: URL?

    func toggle(_ target: URL) {
        guard let panel = QLPreviewPanel.shared() else { return }
        if panel.isVisible, url == target {
            panel.orderOut(nil)
            return
        }
        url = target
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.makeKeyAndOrderFront(nil)
    }

    /// Updates the panel if it's already open and the user hovers another row.
    func updateIfOpen(_ target: URL) {
        guard QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible, url != target else { return }
        url = target
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func close() {
        if QLPreviewPanel.sharedPreviewPanelExists() { QLPreviewPanel.shared()?.orderOut(nil) }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { url == nil ? 0 : 1 }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { url as NSURL? }
    }
}

private struct QuickLookSpaceModifier: ViewModifier {
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard monitor == nil else { return }
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
                    guard e.keyCode == UInt16(kVK_Space),
                          e.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                          !((NSApp.keyWindow?.firstResponder as? NSTextView)?.isEditable == true) else { return e }
                    let handled = MainActor.assumeIsolated { () -> Bool in
                        guard let url = CleanerStore.shared.previewURL else { return false }
                        FilePreview.shared.toggle(url)
                        return true
                    }
                    return handled ? nil : e
                }
            }
            .onDisappear {
                if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
                FilePreview.shared.close()
            }
    }
}

extension View {
    /// Lets Spacebar toggle Quick Look for whichever file row is currently hovered.
    func quickLookOnSpace() -> some View { modifier(QuickLookSpaceModifier()) }
}
