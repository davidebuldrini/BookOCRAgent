import AppKit

/// Mostra i bounding box Vision come overlay arancione sulla finestra target.
@MainActor
final class VisionDebugOverlayController {
    private var panel: NSPanel?

    var isVisible: Bool { panel != nil }

    func show(windowFrame: CGRect, boxes: [CGRect]) {
        close()

        let panel = RegionOverlayPanel(
            contentRect: windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = VisionDebugView(boxes: boxes)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

private final class VisionDebugView: NSView {
    private let boxes: [CGRect]

    init(boxes: [CGRect]) {
        self.boxes = boxes
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for normalized in boxes {
            let rect = NSRect(
                x: normalized.origin.x * bounds.width,
                y: normalized.origin.y * bounds.height,
                width: normalized.width * bounds.width,
                height: normalized.height * bounds.height
            )
            let path = NSBezierPath(rect: rect)
            NSColor.systemOrange.withAlphaComponent(0.2).setFill()
            path.fill()
            NSColor.systemOrange.setStroke()
            path.lineWidth = 1.5
            path.stroke()
        }
    }
}
