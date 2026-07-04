import AppKit
import Combine
import Foundation

@MainActor
final class SourceWindowFocusMonitor: ObservableObject {
    @Published private(set) var isSourceWindowFrontmost = false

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
    }

    func checkNow() {
        guard let targetWindowID else {
            if isSourceWindowFrontmost {
                isSourceWindowFrontmost = false
            }
            return
        }

        let isFrontmost = isTargetFrontmost(windowID: targetWindowID)
        if isSourceWindowFrontmost != isFrontmost {
            isSourceWindowFrontmost = isFrontmost
        }
    }

    private func isTargetFrontmost(windowID: UInt32) -> Bool {
        if let targetBundleID,
           let frontmostBundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier {
            guard frontmostBundleID == targetBundleID else {
                return false
            }
            return WindowResolver.onScreenWindowIDs().contains(windowID)
        }

        return WindowResolver.frontmostWindowIDs().first == windowID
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
