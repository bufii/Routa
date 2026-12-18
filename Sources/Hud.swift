import AppKit
import SwiftUI

/// Un avís petit a dalt de la pantalla que diu què ha fet una drecera de teclat.
/// No agafa el focus ni els clics, i desapareix sol.
final class Hud {
    static let shared = Hud()
    private var panel: NSPanel?
    private var hiding: DispatchWorkItem?

    func show(_ symbol: String, _ text: String, shortcut: String) {
        let view = NSHostingView(rootView: HudView(symbol: symbol, text: text, shortcut: shortcut))
        view.layoutSubtreeIfNeeded()
        let size = view.fittingSize
        let panel = self.panel ?? makePanel()
        panel.contentView = view
        if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            panel.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 24,
                                  width: size.width, height: size.height), display: true)
        }
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        hiding?.cancel()
        let hide = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.3; panel?.animator().alphaValue = 0 },
                                                 completionHandler: { panel?.orderOut(nil) })
        }
        hiding = hide
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: hide)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        self.panel = panel
        return panel
    }
}

private struct HudView: View {
    let symbol: String
    let text: String
    let shortcut: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).frame(width: 24)
            Text(text).font(.system(size: 14, weight: .semibold))
            Text(shortcut).font(.system(size: 12).monospaced()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .padding(6)
        .accessibilityElement(children: .combine)
    }
}
