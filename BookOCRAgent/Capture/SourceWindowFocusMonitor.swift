import AppKit
import Combine
import Foundation

@MainActor
final class SourceWindowFocusMonitor: ObservableObject {
    @Published private(set) var isSourceWindowFrontmost = false

    private var targetWindowID: UInt32?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pollTimer: Timer?

    func start(targetWindowID: UInt32) {
        guard self.targetWindowID != targetWindowID || pollTimer == nil else {
            checkNow()
            return
        }

        stop()
        self.targetWindowID = targetWindowID
        registerWorkspaceObservers()
        startPolling()
        checkNow()
    }

    func stop() {
        targetWindowID = nil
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

        let frontmost = WindowResolver.frontmostWindowIDs().first
        let isFrontmost = frontmost == targetWindowID
        if isSourceWindowFrontmost != isFrontmost {
            isSourceWindowFrontmost = isFrontmost
        }
    }

    private func registerWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkNow()
                }
            }
        )

        workspaceObservers.append(
            center.addObserver(
                forName: NSWorkspace.didDeactivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.checkNow()
                }
            }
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
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkNow()
            }
        }
    }

    private func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
