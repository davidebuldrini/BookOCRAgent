import AppKit
import CoreGraphics
import Foundation

enum KeySimulatorError: LocalizedError {
    case permissionDenied
    case postFailed

    var errorDescription: String? {
        switch self {
        case .permissionDenied: return "Permesso Accessibilità mancante."
        case .postFailed: return "Invio tasto fallito."
        }
    }
}

final class KeySimulator: @unchecked Sendable {
    func pressKey(_ binding: KeyBinding) throws {
        guard CGPreflightPostEventAccess() else {
            throw KeySimulatorError.permissionDenied
        }

        let source = CGEventSource(stateID: .hidSystemState)

        guard let keyDown = CGEvent(
            keyboardEventSource: source,
            virtualKey: binding.virtualKeyCode,
            keyDown: true
        ), let keyUp = CGEvent(
            keyboardEventSource: source,
            virtualKey: binding.virtualKeyCode,
            keyDown: false
        ) else {
            throw KeySimulatorError.postFailed
        }

        keyDown.flags = binding.modifiers.cgEventFlags
        keyUp.flags = binding.modifiers.cgEventFlags

        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
