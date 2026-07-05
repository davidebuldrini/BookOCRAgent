import AppKit
import Combine

struct VisionDebugItem: Identifiable, Sendable {
    let id: UUID
    let text: String
    let windowNormalizedBox: CGRect
    let textRange: NSRange?

    init(
        id: UUID = UUID(),
        text: String,
        windowNormalizedBox: CGRect,
        textRange: NSRange? = nil
    ) {
        self.id = id
        self.text = text
        self.windowNormalizedBox = windowNormalizedBox
        self.textRange = textRange
    }

    func withTextRange(_ range: NSRange?) -> VisionDebugItem {
        VisionDebugItem(
            id: id,
            text: text,
            windowNormalizedBox: windowNormalizedBox,
            textRange: range
        )
    }

    func clearingTextRange() -> VisionDebugItem {
        withTextRange(nil)
    }
}

/// Stato condiviso tra overlay box e editor testo.
@MainActor
final class VisionDebugSession: ObservableObject {
    @Published private(set) var items: [VisionDebugItem] = []
    @Published var boxHoveredID: UUID?
    @Published var editorHoveredID: UUID?

    var hoveredID: UUID? { editorHoveredID ?? boxHoveredID }

    func configure(items: [VisionDebugItem]) {
        self.items = items
        boxHoveredID = nil
        editorHoveredID = nil
    }

    func clear() {
        items = []
        boxHoveredID = nil
        editorHoveredID = nil
    }
}

/// Mostra i bounding box Vision come overlay arancione sulla finestra target.
@MainActor
final class VisionDebugOverlayController {
    private var panel: NSPanel?
    private var debugView: VisionDebugView?
    private var mouseMonitor: Any?
    private var localMouseMonitor: Any?
    private var cancellable: AnyCancellable?
    private var windowFrame: CGRect = .zero
    private weak var session: VisionDebugSession?

    /// Se true, il mouse è sull'editor: non azzerare l'hover del box.
    var isMouseOverEditor: (() -> Bool)?

    var isVisible: Bool { panel?.isVisible == true }

    func hide() {
        panel?.orderOut(nil)
    }

    func unhide() {
        panel?.orderFrontRegardless()
    }

    func show(windowFrame: CGRect, session: VisionDebugSession) {
        close()

        self.windowFrame = windowFrame
        self.session = session

        let panel = RegionOverlayPanel(
            contentRect: windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let view = VisionDebugView(session: session)
        panel.contentView = view
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel
        self.debugView = view

        cancellable = session.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak view] _ in
                view?.needsDisplay = true
            }

        startMouseMonitoring()
    }

    func close() {
        stopMouseMonitoring()
        cancellable?.cancel()
        cancellable = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        debugView = nil
        session = nil
        windowFrame = .zero
        isMouseOverEditor = nil
    }

    private func startMouseMonitoring() {
        let handler: (NSEvent) -> Void = { [weak self] _ in
            self?.updateBoxHoverFromMouse()
        }

        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged],
            handler: handler
        )
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        ) { event in
            handler(event)
            return event
        }
    }

    private func stopMouseMonitoring() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
    }

    private func updateBoxHoverFromMouse() {
        guard let session, windowFrame.width > 0, windowFrame.height > 0 else { return }

        let screenPoint = NSEvent.mouseLocation
        guard windowFrame.contains(screenPoint) else {
            // Fuori dal lettore ma sull'editor: mantieni l'ultimo box evidenziato.
            if isMouseOverEditor?() != true, session.boxHoveredID != nil {
                session.boxHoveredID = nil
            }
            return
        }

        let normalized = CGPoint(
            x: (screenPoint.x - windowFrame.minX) / windowFrame.width,
            y: (screenPoint.y - windowFrame.minY) / windowFrame.height
        )

        let hit = session.items
            .filter { $0.windowNormalizedBox.contains(normalized) }
            .min { lhs, rhs in
                let la = lhs.windowNormalizedBox.width * lhs.windowNormalizedBox.height
                let ra = rhs.windowNormalizedBox.width * rhs.windowNormalizedBox.height
                return la < ra
            }

        let newID = hit?.id
        if session.boxHoveredID != newID {
            session.boxHoveredID = newID
        }
    }
}

private final class VisionDebugView: NSView {
    private let session: VisionDebugSession

    init(session: VisionDebugSession) {
        self.session = session
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let hoveredID = session.hoveredID

        for item in session.items {
            let normalized = item.windowNormalizedBox
            let rect = NSRect(
                x: normalized.origin.x * bounds.width,
                y: normalized.origin.y * bounds.height,
                width: normalized.width * bounds.width,
                height: normalized.height * bounds.height
            )
            let path = NSBezierPath(rect: rect)
            let isHighlighted = item.id == hoveredID

            if isHighlighted {
                NSColor.systemYellow.withAlphaComponent(0.45).setFill()
                path.fill()
                NSColor.systemYellow.setStroke()
                path.lineWidth = 2.5
                path.stroke()
            } else {
                NSColor.systemOrange.withAlphaComponent(0.2).setFill()
                path.fill()
                NSColor.systemOrange.setStroke()
                path.lineWidth = 1.5
                path.stroke()
            }
        }
    }
}
