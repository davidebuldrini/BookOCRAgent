import AppKit

@MainActor
final class RegionOverlayController: NSWindowController {
    private let overlayView: RegionOverlayView
    private var mouseMonitor: Any?
    private var localMouseMonitor: Any?

    init(
        windowFrame: CGRect,
        regions: [OCRRegion],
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
            onRegionUpdate: onRegionUpdate
        )

        panel.contentView = overlayView
        panel.isOpaque = false
        panel.backgroundColor = NSColor.black.withAlphaComponent(0.08)
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        // Start click-through; enabled only while the cursor is over a region.
        panel.ignoresMouseEvents = true

        super.init(window: panel)
        overlayView.onInteractionChange = { [weak self] in
            self?.updateClickThrough()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        // Monitors must be removed off the main-actor-isolated stop path.
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
        }
    }

    func show(below chrome: NSWindow? = nil) {
        guard let window else { return }
        // Always stay under the control panel so toolbar buttons remain clickable.
        if let chrome, chrome.isVisible {
            window.order(.below, relativeTo: chrome.windowNumber)
        } else {
            window.orderFrontRegardless()
        }
        startClickThroughMonitoring()
        updateClickThrough()
    }

    override func close() {
        stopClickThroughMonitoring()
        super.close()
    }

    var isDragging: Bool { overlayView.isDragging }

    func updateRegions(_ regions: [OCRRegion]) {
        guard !overlayView.isDragging else { return }
        overlayView.updateRegions(regions)
        updateClickThrough()
    }

    func setFrame(_ frame: CGRect) {
        guard !overlayView.isDragging else { return }
        window?.setFrame(frame, display: true)
        updateClickThrough()
    }

    /// Outside the selection rect, let clicks reach the reader so it becomes key.
    private func updateClickThrough() {
        guard let window else { return }
        if overlayView.isDragging {
            window.ignoresMouseEvents = false
            return
        }
        window.ignoresMouseEvents = !overlayView.capturesMouse(atScreenPoint: NSEvent.mouseLocation)
    }

    private func startClickThroughMonitoring() {
        stopClickThroughMonitoring()
        let handler: (NSEvent) -> Void = { [weak self] _ in
            self?.updateClickThrough()
        }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp],
            handler: handler
        )
        localMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .leftMouseUp]
        ) { event in
            handler(event)
            return event
        }
    }

    private func stopClickThroughMonitoring() {
        if let mouseMonitor {
            NSEvent.removeMonitor(mouseMonitor)
            self.mouseMonitor = nil
        }
        if let localMouseMonitor {
            NSEvent.removeMonitor(localMouseMonitor)
            self.localMouseMonitor = nil
        }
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

        var cursor: NSCursor {
            if #available(macOS 15.0, *) {
                let position: NSCursor.FrameResizePosition = switch self {
                case .topLeft: .topLeft
                case .top: .top
                case .topRight: .topRight
                case .right: .right
                case .bottomRight: .bottomRight
                case .bottom: .bottom
                case .bottomLeft: .bottomLeft
                case .left: .left
                }
                return NSCursor.frameResize(position: position, directions: .all)
            }

            switch self {
            case .left, .right:
                return .resizeLeftRight
            case .top, .bottom:
                return .resizeUpDown
            case .topLeft, .bottomRight, .topRight, .bottomLeft:
                // No public diagonal cursors before macOS 15.
                return .crosshair
            }
        }
    }

    private enum DragOperation {
        case move(id: UUID, originalRect: CGRect, start: NSPoint)
        case resize(id: UUID, originalRect: CGRect, handle: ResizeHandle, start: NSPoint)
    }

    private static let minNormalizedSize: CGFloat = 0.02
    private static let handleHitRadius: CGFloat = 10
    private static let handleDrawSize: CGFloat = 8

    private var regions: [OCRRegion]
    private let onRegionUpdate: ((UUID, CGRect) -> Void)?
    private var drag: DragOperation?
    var onInteractionChange: (() -> Void)?

    init(
        regions: [OCRRegion],
        onRegionUpdate: ((UUID, CGRect) -> Void)?
    ) {
        self.regions = regions
        self.onRegionUpdate = onRegionUpdate
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    var isDragging: Bool { drag != nil }

    func updateRegions(_ regions: [OCRRegion]) {
        guard drag == nil else { return }
        self.regions = regions
        needsDisplay = true
    }

    /// Whether the selection (or its resize handles) contains the screen point.
    func capturesMouse(atScreenPoint screenPoint: NSPoint) -> Bool {
        guard let window else { return false }
        let windowPoint = window.convertPoint(fromScreen: screenPoint)
        let local = convert(windowPoint, from: nil)
        return hitRegion(at: local) != nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas {
            removeTrackingArea(area)
        }
        // activeAlways: overlay is non-key; still update cursors while control panel is focused.
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [
                    .activeAlways,
                    .mouseMoved,
                    .mouseEnteredAndExited,
                    .cursorUpdate,
                    .inVisibleRect
                ],
                owner: self,
                userInfo: nil
            )
        )
    }

    override func cursorUpdate(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseMoved(with event: NSEvent) {
        updateCursor(at: convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        guard drag == nil else { return }
        NSCursor.arrow.set()
    }

    /// Pass clicks through empty areas so the reader stays usable; only regions capture drags.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return hitRegion(at: local) != nil ? self : nil
    }

    private func hitRegion(at local: NSPoint) -> OCRRegion? {
        for region in regions.reversed() {
            let rect = pixelRect(from: region.rect)
                .insetBy(dx: -Self.handleHitRadius, dy: -Self.handleHitRadius)
            if rect.contains(local) {
                return region
            }
        }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for region in regions {
            drawRegion(region.rect, color: .systemBlue)
            drawHandles(for: pixelRect(from: region.rect), color: .systemBlue)
        }
    }

    private func drawRegion(_ normalizedRect: CGRect, color: NSColor) {
        let rect = pixelRect(from: normalizedRect)
        let path = NSBezierPath(rect: rect)
        color.setStroke()
        path.lineWidth = 2
        path.stroke()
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

        if let hit = handleHit(at: point) {
            drag = .resize(id: hit.id, originalRect: hit.rect, handle: hit.handle, start: point)
        } else if let region = regions.reversed().first(where: {
            pixelRect(from: $0.rect).contains(point)
        }) {
            drag = .move(id: region.id, originalRect: region.rect, start: point)
        } else {
            drag = nil
        }
        onInteractionChange?()
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch drag {
        case .move(let id, let originalRect, let start):
            apply(rect: movedRect(original: originalRect, from: start, to: point), to: id)
        case .resize(let id, let originalRect, let handle, let start):
            apply(rect: resizedRect(original: originalRect, handle: handle, from: start, to: point), to: id)
        case nil:
            return
        }
        updateCursor(at: point)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)

        switch drag {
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
        onInteractionChange?()
        updateCursor(at: point)
        needsDisplay = true
    }

    private func updateCursor(at point: NSPoint) {
        switch drag {
        case .resize(_, _, let handle, _):
            handle.cursor.set()
        case .move:
            NSCursor.closedHand.set()
        case nil:
            if let hit = handleHit(at: point) {
                hit.handle.cursor.set()
            } else if regions.contains(where: { pixelRect(from: $0.rect).contains(point) }) {
                NSCursor.openHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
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
}
