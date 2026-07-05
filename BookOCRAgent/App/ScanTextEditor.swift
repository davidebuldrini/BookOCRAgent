import AppKit
import Combine
import SwiftUI

struct AutoScrollTextEditor: NSViewRepresentable {
    @Binding var text: String
    var pageCount: Int
    var debugSession: VisionDebugSession?
    var onManualEdit: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onManualEdit: onManualEdit)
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
        context.coordinator.scrollView = scrollView

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }

        context.coordinator.debugSession = debugSession
        context.coordinator.onManualEdit = onManualEdit
        context.coordinator.rebindSessionIfNeeded()

        if textView.string != text {
            context.coordinator.isUpdatingFromSwiftUI = true
            textView.string = text
            context.coordinator.isUpdatingFromSwiftUI = false
        }

        if pageCount > context.coordinator.lastSeenPageCount {
            context.coordinator.lastSeenPageCount = pageCount
            DispatchQueue.main.async {
                textView.scrollToEndOfDocument(nil)
            }
        } else if pageCount < context.coordinator.lastSeenPageCount {
            context.coordinator.lastSeenPageCount = pageCount
        }

        context.coordinator.syncHighlightFromSession()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var debugSession: VisionDebugSession?
        var onManualEdit: (() -> Void)?
        weak var textView: NSTextView?
        weak var scrollView: NSScrollView?
        var lastSeenPageCount = 0
        var isUpdatingFromSwiftUI = false
        private var cancellable: AnyCancellable?
        private var lastHighlightedID: UUID?
        private weak var boundSession: VisionDebugSession?

        init(text: Binding<String>, onManualEdit: (() -> Void)?) {
            self.text = text
            self.onManualEdit = onManualEdit
        }

        func rebindSessionIfNeeded() {
            guard debugSession !== boundSession else { return }
            boundSession = debugSession
            cancellable?.cancel()
            bindSession()
        }

        private func bindSession() {
            cancellable = debugSession?.objectWillChange
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.syncHighlightFromSession()
                }
        }

        func syncHighlightFromSession() {
            guard let textView, let session = debugSession else {
                clearTemporaryHighlight()
                return
            }

            let hoveredID = session.boxHoveredID
            guard hoveredID != lastHighlightedID else { return }
            lastHighlightedID = hoveredID

            clearTemporaryHighlight()

            guard let hoveredID,
                  let item = session.items.first(where: { $0.id == hoveredID }),
                  let range = item.textRange,
                  NSMaxRange(range) <= textView.string.count else {
                return
            }

            textView.layoutManager?.addTemporaryAttributes(
                [.backgroundColor: NSColor.systemYellow.withAlphaComponent(0.45)],
                forCharacterRange: range
            )
            textView.scrollRangeToVisible(range)
        }

        private func clearTemporaryHighlight() {
            guard let textView, let layoutManager = textView.layoutManager else { return }
            let fullRange = NSRange(location: 0, length: textView.string.count)
            layoutManager.removeTemporaryAttribute(.backgroundColor, forCharacterRange: fullRange)
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingFromSwiftUI, let textView else { return }
            text.wrappedValue = textView.string
            onManualEdit?()
        }
    }
}
