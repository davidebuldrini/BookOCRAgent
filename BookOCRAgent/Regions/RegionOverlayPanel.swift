import AppKit

enum OverlayMode {
    case display
    case select
    case edit
}

@MainActor
final class RegionOverlayController: NSWindowController {
    private let overlayView: RegionOverlayView

    init(
        windowFrame: CGRect,
        regions: [OCRRegion],
        mode: OverlayMode,
        onSelection: ((CGRect) -> Void)? = nil,
        onRegionUpdate: ((UUID, CGRect) -> Void)? = nil
    ) {
        let panel = RegionOverlayPanel(
            contentRect: windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        overlayView = RegionOverlayView(
            regions: regions,
            mode: mode,
            onSelection: onSelection,
            onRegionUpdate: onRegionUpdate
        )

        panel.contentView = overlayView
        panel.isOpaque = false
        switch mode {
        case .select:
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.15)
        case .edit:
            panel.backgroundColor = NSColor.black.withAlphaComponent(0.08)
        case .display:
            panel.backgroundColor = .clear
        }
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        // Edit/select need mouse events; display-only is unused for regions now.
        panel.ignoresMouseEvents = false

        super.init(window: panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(below chrome: NSWindow? = nil) {
        guard let window else { return }
        // Always stay under the control panel so toolbar buttons remain clickable.
        if let chrome, chrome.isVisible {
            window.order(.below, relativeTo: chrome.windowNumber)
        } else {
            window.orderFrontRegardless()
        }
    }

    var isDragging: Bool { overlayView.isDragging }

    func updateRegions(_ regions: [OCRRegion]) {
        guard !overlayView.isDragging else { return }
        overlayView.updateRegions(regions)
    }

    func setFrame(_ frame: CGRect) {
        guard !overlayView.isDragging else { return }
        window?.setFrame(frame, display: true)
    }
}

final class RegionOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class RegionOverlayView: NSView {
    enum ResizeHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    private enum DragOperation {
        case draw(start: NSPoint, current: NSPoint)
        case move(id: UUID, originalRect: CGRect, start: NSPoint)
        case resize(id: UUID, originalRect: CGRect, handle: ResizeHandle, start: NSPoint)
    }

    private static let minNormalizedSize: CGFloat = 0.02
    private static let handleHitRadius: CGFloat = 10
    private static let handleDrawSize: CGFloat = 8

    private var regions: [OCRRegion]
    private let mode: OverlayMode
    private let onSelection: ((CGRect) -> Void)?
    private let onRegionUpdate: ((UUID, CGRect) -> Void)?
    private var drag: DragOperation?

    init(
        regions: [OCRRegion],
        mode: OverlayMode,
        onSelection: ((CGRect) -> Void)?,
        onRegionUpdate: ((UUID, CGRect) -> Void)?
    ) {
        self.regions = regions
        self.mode = mode
        self.onSelection = onSelection
        self.onRegionUpdate = onRegionUpdate
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { mode != .display }

    var isDragging: Bool { drag != nil }

    func updateRegions(_ regions: [OCRRegion]) {
        guard drag == nil else { return }
        self.regions = regions
        needsDisplay = true
    }

    /// Pass clicks through empty areas so the reader stays usable; only regions capture drags.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)

        switch mode {
        case .display:
            return nil
        case .select:
            return bounds.contains(local) ? self : nil
        case .edit:
            for region in regions.reversed() {
                let rect = pixelRect(from: region.rect)
                    .insetBy(dx: -Self.handleHitRadius, dy: -Self.handleHitRadius)
                if rect.contains(local) {
                    return self
                }
            }
            return nil
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for region in regions {
            drawRegion(region.rect, order: region.order, color: .systemBlue, showBadge: mode == .edit)
            if mode == .edit {
                drawHandles(for: pixelRect(from: region.rect), color: .systemBlue)
            }
        }

        if case .draw(let start, let current) = drag {
            drawRegion(normalizedRect(from: start, to: current), order: nil, color: .systemGreen, showBadge: false)
        }
    }

    private func drawRegion(_ normalizedRect: CGRect, order: Int?, color: NSColor, showBadge: Bool) {
        let rect = pixelRect(from: normalizedRect)
        let path = NSBezierPath(rect: rect)
        color.setStroke()
        path.lineWidth = 2
        path.stroke()

        guard showBadge, let order else { return }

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

    private func drawHandles(for rect: NSRect, color: NSColor) {
        for (_, center) in handlePoints(for: rect) {
            let handleRect = NSRect(
                x: center.x - Self.handleDrawSize / 2,
                y: center.y - Self.handleDrawSize / 2,
                width: Self.handleDrawSize,
                height: Self.handleDrawSize
            )
            NSColor.white.setFill()
            NSBezierPath(rect: handleRect).fill()
            color.setStroke()
            let path = NSBezierPath(rect: handleRect)
            path.lineWidth = 1.5
            path.stroke()
        }
    }

    // MARK: - Mouse handling

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch mode {
        case .display:
            return
        case .select:
            drag = .draw(start: point, current: point)
        case .edit:
            if let hit = handleHit(at: point) {
                drag = .resize(id: hit.id, originalRect: hit.rect, handle: hit.handle, start: point)
            } else if let region = regions.reversed().first(where: {
                pixelRect(from: $0.rect).contains(point)
            }) {
                drag = .move(id: region.id, originalRect: region.rect, start: point)
            } else {
                drag = nil
            }
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch drag {
        case .draw(let start, _):
            drag = .draw(start: start, current: point)
        case .move(let id, let originalRect, let start):
            apply(rect: movedRect(original: originalRect, from: start, to: point), to: id)
        case .resize(let id, let originalRect, let handle, let start):
            apply(rect: resizedRect(original: originalRect, handle: handle, from: start, to: point), to: id)
        case nil:
            return
        }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch drag {
        case .draw(let start, _):
            let rect = normalizedRect(from: start, to: point)
            if rect.width > Self.minNormalizedSize, rect.height > Self.minNormalizedSize {
                onSelection?(rect)
            }
        case .move(let id, let originalRect, let start):
            let rect = movedRect(original: originalRect, from: start, to: point)
            apply(rect: rect, to: id)
            onRegionUpdate?(id, rect)
        case .resize(let id, let originalRect, let handle, let start):
            let rect = resizedRect(original: originalRect, handle: handle, from: start, to: point)
            apply(rect: rect, to: id)
            onRegionUpdate?(id, rect)
        case nil:
            break
        }

        drag = nil
        needsDisplay = true
    }

    // MARK: - Geometry

    private func apply(rect: CGRect, to id: UUID) {
        guard let index = regions.firstIndex(where: { $0.id == id }) else { return }
        regions[index].normalizedRect = CodableRect(rect: rect)
    }

    private func movedRect(original: CGRect, from start: NSPoint, to point: NSPoint) -> CGRect {
        let dx = (point.x - start.x) / bounds.width
        let dy = (point.y - start.y) / bounds.height
        var rect = original.offsetBy(dx: dx, dy: dy)
        rect.origin.x = min(max(rect.origin.x, 0), 1 - rect.width)
        rect.origin.y = min(max(rect.origin.y, 0), 1 - rect.height)
        return rect
    }

    private func resizedRect(
        original: CGRect,
        handle: ResizeHandle,
        from start: NSPoint,
        to point: NSPoint
    ) -> CGRect {
        let dx = (point.x - start.x) / bounds.width
        let dy = (point.y - start.y) / bounds.height

        var minX = original.minX
        var maxX = original.maxX
        var minY = original.minY
        var maxY = original.maxY

        switch handle {
        case .topLeft:
            minX += dx
            maxY += dy
        case .top:
            maxY += dy
        case .topRight:
            maxX += dx
            maxY += dy
        case .right:
            maxX += dx
        case .bottomRight:
            maxX += dx
            minY += dy
        case .bottom:
            minY += dy
        case .bottomLeft:
            minX += dx
            minY += dy
        case .left:
            minX += dx
        }

        minX = max(0, min(minX, maxX - Self.minNormalizedSize))
        maxX = min(1, max(maxX, minX + Self.minNormalizedSize))
        minY = max(0, min(minY, maxY - Self.minNormalizedSize))
        maxY = min(1, max(maxY, minY + Self.minNormalizedSize))

        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    private func handlePoints(for rect: NSRect) -> [(handle: ResizeHandle, center: NSPoint)] {
        [
            (.topLeft, NSPoint(x: rect.minX, y: rect.maxY)),
            (.top, NSPoint(x: rect.midX, y: rect.maxY)),
            (.topRight, NSPoint(x: rect.maxX, y: rect.maxY)),
            (.right, NSPoint(x: rect.maxX, y: rect.midY)),
            (.bottomRight, NSPoint(x: rect.maxX, y: rect.minY)),
            (.bottom, NSPoint(x: rect.midX, y: rect.minY)),
            (.bottomLeft, NSPoint(x: rect.minX, y: rect.minY)),
            (.left, NSPoint(x: rect.minX, y: rect.midY))
        ]
    }

    private func handleHit(at point: NSPoint) -> (id: UUID, rect: CGRect, handle: ResizeHandle)? {
        for region in regions.reversed() {
            let rect = pixelRect(from: region.rect)
            for (handle, center) in handlePoints(for: rect) {
                if abs(point.x - center.x) <= Self.handleHitRadius,
                   abs(point.y - center.y) <= Self.handleHitRadius {
                    return (region.id, region.rect, handle)
                }
            }
        }
        return nil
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
