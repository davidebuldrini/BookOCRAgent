import AppKit
import SwiftUI

@MainActor
final class ScanTextPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var session: ScanTextSession?

    var isVisible: Bool { panel?.isVisible == true }

    func show(
        beside windowFrame: CGRect,
        session: ScanTextSession,
        loopController: PageLoopController,
        suggestedSaveName: String
    ) {
        self.session = session

        if let panel {
            panel.orderFrontRegardless()
            return
        }

        let frame = ScanTextPanelFrameStore.frame(beside: windowFrame)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.title = "Testo scansione"
        panel.isFloatingPanel = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = ScanTextPanelFrameStore.minSize

        let rootView = ScanTextPanelView(
            session: session,
            loopController: loopController,
            suggestedSaveName: suggestedSaveName
        )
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

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        persistFrameIfNeeded()
        sender.orderOut(nil)
        return false
    }

    func windowDidMove(_ notification: Notification) {
        persistFrameIfNeeded()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        persistFrameIfNeeded()
    }

    private func persistFrameIfNeeded() {
        guard let panel else { return }
        ScanTextPanelFrameStore.save(frame: panel.frame)
    }
}

private struct ScanTextPanelView: View {
    @ObservedObject var session: ScanTextSession
    @ObservedObject var loopController: PageLoopController
    let suggestedSaveName: String

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button("Clear") {
                    session.clear()
                }
                .controlSize(.small)

                Button("Salva...") {
                    session.saveToDisk(suggestedName: suggestedSaveName)
                }
                .controlSize(.small)

                Spacer()

                Text(pageCountLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            Divider()

            AutoScrollTextEditor(
                text: $session.text,
                pageCount: session.pageCount,
                isScanning: loopController.isRunning
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            minWidth: ScanTextPanelFrameStore.minSize.width,
            minHeight: ScanTextPanelFrameStore.minSize.height
        )
    }

    private var pageCountLabel: String {
        session.pageCount == 1 ? "1 pagina" : "\(session.pageCount) pagine"
    }
}

private struct AutoScrollTextEditor: NSViewRepresentable {
    @Binding var text: String
    var pageCount: Int
    var isScanning: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = NSTextView()
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = .systemFont(ofSize: NSFont.systemFontSize)
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 4, height: 8)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: .greatestFiniteMagnitude
        )
        textView.delegate = context.coordinator
        context.coordinator.textView = textView

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }

        if textView.string != text {
            context.coordinator.isUpdatingFromSwiftUI = true
            textView.string = text
            context.coordinator.isUpdatingFromSwiftUI = false
        }

        if isScanning, context.coordinator.lastSeenPageCount != pageCount {
            context.coordinator.lastSeenPageCount = pageCount
            textView.scrollToEndOfDocument(nil)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        weak var textView: NSTextView?
        var lastSeenPageCount = 0
        var isUpdatingFromSwiftUI = false

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromSwiftUI, let textView else { return }
            text.wrappedValue = textView.string
        }
    }
}
