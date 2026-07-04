import AppKit
import SwiftUI

/// Finestra laterale con preview del testo estratto (solo Test OCR).
@MainActor
final class VisionDebugPreviewPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var session: VisionDebugSession?
    private var onClose: (() -> Void)?

    var isVisible: Bool { panel != nil }

    func containsScreenPoint(_ point: CGPoint) -> Bool {
        panel?.frame.contains(point) ?? false
    }

    func show(windowFrame: CGRect, session: VisionDebugSession, onClose: @escaping () -> Void) {
        close(notify: false)

        self.session = session
        self.onClose = onClose

        let panelWidth: CGFloat = 340
        let panelHeight = min(max(windowFrame.height, 280), 900)
        let gap: CGFloat = 12
        let screen = NSScreen.screens.first { $0.frame.intersects(windowFrame) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? windowFrame

        var originX = windowFrame.maxX + gap
        if originX + panelWidth > visible.maxX {
            originX = windowFrame.minX - panelWidth - gap
        }
        if originX < visible.minX {
            originX = visible.minX + gap
        }

        var originY = windowFrame.midY - panelHeight / 2
        originY = min(max(originY, visible.minY + gap), visible.maxY - panelHeight - gap)

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Preview OCR"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = NSSize(width: 260, height: 200)

        let rootView = VisionDebugPreviewView(session: session)
        panel.contentView = NSHostingView(rootView: rootView)
        AppWindowPresenter.configureChromePanel(panel)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func raise() {
        guard let panel else { return }
        AppWindowPresenter.raiseChromePanels([panel])
    }

    func close(notify: Bool = true) {
        let shouldNotify = notify && panel != nil
        panel?.delegate = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        session = nil
        let callback = onClose
        onClose = nil
        if shouldNotify {
            callback?()
        }
    }

    func windowWillClose(_ notification: Notification) {
        panel = nil
        session = nil
        let callback = onClose
        onClose = nil
        callback?()
    }
}

private struct VisionDebugPreviewView: View {
    @ObservedObject var session: VisionDebugSession

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                FlowTextPreview(session: session)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: session.boxHoveredID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
    }
}

private struct FlowTextPreview: View {
    @ObservedObject var session: VisionDebugSession

    var body: some View {
        // Text continuo: ogni osservazione Vision è un segmento hoverable.
        FlexibleTextFlow(items: session.items, hoveredID: session.hoveredID) { id, hovering in
            if hovering {
                session.previewHoveredID = id
            } else if session.previewHoveredID == id {
                session.previewHoveredID = nil
            }
        }
    }
}

/// Flusso di testo con segmenti individuali (uno per bounding box Vision).
private struct FlexibleTextFlow: View {
    let items: [VisionDebugItem]
    let hoveredID: UUID?
    let onHoverSegment: (UUID, Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items) { item in
                Text(item.text)
                    .font(.body)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(item.id == hoveredID
                                  ? Color.yellow.opacity(0.45)
                                  : Color.clear)
                    )
                    .id(item.id)
                    .onHover { hovering in
                        onHoverSegment(item.id, hovering)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
        }
    }
}
