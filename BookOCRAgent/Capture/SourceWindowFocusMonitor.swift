import AppKit
import Combine
import Foundation

@MainActor
final class SourceWindowFocusMonitor: ObservableObject {
    @Published private(set) var isSourceWindowFrontmost = false

    /// Called after every focus check (poll / workspace notification).
    var onCheck: (() -> Void)?

    private var targetWindowID: UInt32?
    private var targetBundleID: String?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pollTimer: Timer?

    func start(targetWindowID: UInt32, targetBundleID: String?) {
        let sameTarget = self.targetWindowID == targetWindowID
            && self.targetBundleID == targetBundleID
            && pollTimer != nil
        guard !sameTarget else {
            checkNow()
            return
        }

        stop()
        self.targetWindowID = targetWindowID
        self.targetBundleID = targetBundleID
        registerWorkspaceObservers()
        startPolling()
        checkNow()
    }

    func stop() {
        targetWindowID = nil
        targetBundleID = nil
        isSourceWindowFrontmost = false
        removeWorkspaceObservers()
        stopPolling()
        onCheck?()
    }

    func checkNow() {
        guard let targetWindowID else {
            if isSourceWindowFrontmost {
                isSourceWindowFrontmost = false
            }
            onCheck?()
            return
        }

        let isFrontmost = isTargetFrontmost(windowID: targetWindowID)
        if isSourceWindowFrontmost != isFrontmost {
            isSourceWindowFrontmost = isFrontmost
        }
        onCheck?()
    }

    private func isTargetFrontmost(windowID: UInt32) -> Bool {
        let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let ourBundleID = Bundle.main.bundleIdentifier

        // Another app is active: source is not frontmost.
        // Our control panel may hold key focus without backgrounding the reader.
        if let targetBundleID, let frontmostBundleID, frontmostBundleID != targetBundleID {
            if frontmostBundleID != ourBundleID {
                return false
            }
        }

        // Prefer the frontmost layer-0 window id when available.
        let frontmostIDs = WindowResolver.frontmostWindowIDs()
        if frontmostIDs.first == windowID {
            return true
        }

        // Same app active and target window still on screen (e.g. multi-window reader).
        if let targetBundleID, frontmostBundleID == targetBundleID {
            return WindowResolver.onScreenWindowIDs().contains(windowID)
        }

        return false
    }

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        let handler: (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                self?.checkNow()
            }
        }

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main,
                using: handler
            )
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didDeactivateApplicationNotification,
                object: nil,
                queue: .main,
                using: handler
            )
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification,
                object: nil,
                queue: .main,
                using: handler
            )
        )
    }

    private func removeWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
    }

    private func startPolling() {
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkNow()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
