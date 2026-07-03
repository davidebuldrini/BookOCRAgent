import AppKit

/// Mostra un lampo verde sulle regioni OCR nel momento in cui la pagina viene scansionata.
@MainActor
final class ScanFlashController {
    private var panel: NSPanel?

    func flash(windowFrame: CGRect, regions: [OCRRegion]) {
        close()

        let panel = RegionOverlayPanel(
            contentRect: windowFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentView = ScanFlashView(regions: regions)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        self.panel = panel

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor [weak self] in
                if self?.panel === panel {
                    self?.close()
                } else {
                    panel.close()
                }
            }
        }
    }

    func close() {
        panel?.close()
        panel = nil
    }
}

private final class ScanFlashView: NSView {
    private let regions: [OCRRegion]

    init(regions: [OCRRegion]) {
        self.regions = regions
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        for region in regions {
            let normalized = region.rect
            let rect = NSRect(
                x: normalized.origin.x * bounds.width,
                y: normalized.origin.y * bounds.height,
                width: normalized.width * bounds.width,
                height: normalized.height * bounds.height
            )
            let path = NSBezierPath(rect: rect)
            NSColor.systemGreen.withAlphaComponent(0.25).setFill()
            path.fill()
            NSColor.systemGreen.setStroke()
            path.lineWidth = 3
            path.stroke()
        }
    }
}
