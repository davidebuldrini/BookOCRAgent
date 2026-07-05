import AppKit
import SwiftUI

/// Finestra laterale con preview del testo estratto (solo Test OCR).
@MainActor
final class VisionDebugPreviewPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var session: VisionDebugSession?
    private var onClose: (() -> Void)?

    var isVisible: Bool { panel?.isVisible == true }

    func containsScreenPoint(_ point: CGPoint) -> Bool {
        panel?.frame.contains(point) ?? false
    }

    func show(windowFrame: CGRect, session: VisionDebugSession, onClose: @escaping () -> Void) {
        self.session = session
        self.onClose = onClose

        if let panel {
            panel.orderFrontRegardless()
            return
        }

        let frame = VisionDebugPreviewFrameStore.frame(beside: windowFrame)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Preview OCR"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = VisionDebugPreviewFrameStore.minSize

        let rootView = VisionDebugPreviewView(session: session)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.sizingOptions = [.minSize]
        panel.contentView = hostingView
        panel.setFrame(frame, display: false)
        AppWindowPresenter.configureChromePanel(panel)
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func unhide() {
        panel?.orderFrontRegardless()
    }

    func raise() {
        guard let panel else { return }
        AppWindowPresenter.raiseChromePanels([panel])
    }

    func close(notify: Bool = true) {
        persistFrameIfNeeded()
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

    func windowDidMove(_ notification: Notification) {
        persistFrameIfNeeded()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        persistFrameIfNeeded()
    }

    func windowWillClose(_ notification: Notification) {
        persistFrameIfNeeded()
        panel = nil
        session = nil
        let callback = onClose
        onClose = nil
        callback?()
    }

    private func persistFrameIfNeeded() {
        guard let panel else { return }
        VisionDebugPreviewFrameStore.save(frame: panel.frame)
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .textBackgroundColor))
            .onChange(of: session.boxHoveredID) { _, newID in
                guard let newID else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(newID, anchor: .center)
                }
            }
        }
        .frame(minWidth: VisionDebugPreviewFrameStore.minSize.width,
               minHeight: VisionDebugPreviewFrameStore.minSize.height)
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
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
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
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
