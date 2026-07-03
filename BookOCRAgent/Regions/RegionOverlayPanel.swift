import AppKit

@MainActor
final class RegionOverlayController: NSWindowController {
    private let overlayView: RegionOverlayView

    init(
        windowFrame: CGRect,
        regions: [OCRRegion],
        interactive: Bool,
        onSelection: ((CGRect) -> Void)?
    ) {
        let panel = RegionOverlayPanel(
            contentRect: windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        overlayView = RegionOverlayView(
            regions: regions,
            interactive: interactive,
            onSelection: onSelection
        )

        panel.contentView = overlayView
        panel.isOpaque = false
        panel.backgroundColor = interactive ? NSColor.black.withAlphaComponent(0.15) : .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = !interactive

        super.init(window: panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        window?.orderFrontRegardless()
    }
}

final class RegionOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class RegionOverlayView: NSView {
    private var regions: [OCRRegion]
    private let interactive: Bool
    private let onSelection: ((CGRect) -> Void)?
    private var dragStart: NSPoint?
    private var dragCurrent: NSPoint?

    init(
        regions: [OCRRegion],
        interactive: Bool,
        onSelection: ((CGRect) -> Void)?
    ) {
        self.regions = regions
        self.interactive = interactive
        self.onSelection = onSelection
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { interactive }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for region in regions {
            drawRegion(region.normalizedRect.cgRect, order: region.order, color: .systemBlue)
        }

        if interactive, let start = dragStart, let current = dragCurrent {
            let rect = normalizedRect(from: start, to: current)
            drawRegion(rect, order: nil, color: .systemGreen)
        }
    }

    private func drawRegion(_ normalizedRect: CGRect, order: Int?, color: NSColor) {
        let rect = pixelRect(from: normalizedRect)
        let path = NSBezierPath(rect: rect)
        color.withAlphaComponent(0.35).setFill()
        path.fill()
        color.setStroke()
        path.lineWidth = 2
        path.stroke()

        if let order {
            let badgeSize: CGFloat = 24
            let badgeRect = NSRect(
                x: rect.minX + 4,
                y: rect.maxY - badgeSize - 4,
                width: badgeSize,
                height: badgeSize
            )
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: badgeRect).fill()

            let label = "\(order)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 13),
                .foregroundColor: NSColor.white
            ]
            let size = label.size(withAttributes: attrs)
            let point = NSPoint(
                x: badgeRect.midX - size.width / 2,
                y: badgeRect.midY - size.height / 2
            )
            label.draw(at: point, withAttributes: attrs)
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard interactive else { return }
        dragStart = convert(event.locationInWindow, from: nil)
        dragCurrent = dragStart
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard interactive else { return }
        dragCurrent = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        guard interactive, let start = dragStart else { return }
        let end = convert(event.locationInWindow, from: nil)
        let rect = normalizedRect(from: start, to: end)

        dragStart = nil
        dragCurrent = nil
        needsDisplay = true

        if rect.width > 0.02, rect.height > 0.02 {
            onSelection?(rect)
        }
    }

    private func pixelRect(from normalizedRect: CGRect) -> NSRect {
        NSRect(
            x: normalizedRect.origin.x * bounds.width,
            y: normalizedRect.origin.y * bounds.height,
            width: normalizedRect.width * bounds.width,
            height: normalizedRect.height * bounds.height
        )
    }

    private func normalizedRect(from start: NSPoint, to end: NSPoint) -> CGRect {
        let minX = min(start.x, end.x) / bounds.width
        let maxX = max(start.x, end.x) / bounds.width
        let minY = min(start.y, end.y) / bounds.height
        let maxY = max(start.y, end.y) / bounds.height

        return CGRect(
            x: minX,
            y: minY,
            width: maxX - minX,
            height: maxY - minY
        )
    }
}
