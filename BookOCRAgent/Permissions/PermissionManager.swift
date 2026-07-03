import AppKit
import ApplicationServices
import CoreGraphics
import CoreServices
import Foundation
import ScreenCaptureKit

@MainActor
final class PermissionManager {
    static let shared = PermissionManager()

    private let screenCaptureContentCache: ScreenCaptureContentCache

    init(screenCaptureContentCache: ScreenCaptureContentCache = .shared) {
        self.screenCaptureContentCache = screenCaptureContentCache
    }

    var hasScreenRecordingPreflightAccess: Bool {
        CGPreflightScreenCaptureAccess()
    }

    func ensureScreenRecordingPermission() async -> Bool {
        if hasScreenRecordingPreflightAccess {
            await screenCaptureContentCache.prefetch()
            return true
        }
        return await requestScreenRecordingPermission()
    }

    func requestScreenRecordingPermission() async -> Bool {
        do {
            let content = try await ScreenCaptureContentCache.fetchFilteredShareableContent()
            screenCaptureContentCache.store(content)
            return true
        } catch {
            screenCaptureContentCache.invalidate()
            return false
        }
    }

    func checkScreenRecordingPermission() async -> Bool {
        if hasScreenRecordingPreflightAccess {
            return true
        }
        return await requestScreenRecordingPermission()
    }

    func recheckScreenRecordingPermission() async -> Bool {
        screenCaptureContentCache.invalidate()
        try? await Task.sleep(nanoseconds: 500_000_000)
        return await requestScreenRecordingPermission()
    }

    private func registerWithLaunchServices() {
        LSRegisterURL(Bundle.main.bundleURL as CFURL, true)
    }

    func registerCurrentAppForScreenRecording() async {
        registerWithLaunchServices()
        CGRequestScreenCaptureAccess()
        _ = await requestScreenRecordingPermission()
    }

    func registerCurrentAppForAccessibility() {
        registerWithLaunchServices()
        _ = promptAccessibilityPermission()
        CGRequestPostEventAccess()
    }

    func autoRegisterScreenRecordingInSystemSettings() async {
        await registerCurrentAppForScreenRecording()
        try? await Task.sleep(nanoseconds: 500_000_000)
        openScreenRecordingSettings()
    }

    func autoRegisterAccessibilityInSystemSettings() {
        registerCurrentAppForAccessibility()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.openAccessibilitySettingsPane()
        }
    }

    func openScreenRecordingSettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    private func openAccessibilitySettingsPane() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    func checkAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    func promptAccessibilityPermission() -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
