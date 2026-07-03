import AppKit
import Carbon.HIToolbox

struct KeyBinding: Codable, Equatable, Hashable, Identifiable {
    var id: String { "\(virtualKeyCode)-\(modifiers.rawValue)" }

    var virtualKeyCode: CGKeyCode
    var modifiers: ModifierFlags
    var displayName: String

    struct ModifierFlags: OptionSet, Codable, Hashable {
        let rawValue: UInt

        static let command = ModifierFlags(rawValue: 1 << 0)
        static let shift = ModifierFlags(rawValue: 1 << 1)
        static let option = ModifierFlags(rawValue: 1 << 2)
        static let control = ModifierFlags(rawValue: 1 << 3)

        var cgEventFlags: CGEventFlags {
            var flags: CGEventFlags = []
            if contains(.command) { flags.insert(.maskCommand) }
            if contains(.shift) { flags.insert(.maskShift) }
            if contains(.option) { flags.insert(.maskAlternate) }
            if contains(.control) { flags.insert(.maskControl) }
            return flags
        }
    }

    static let rightArrow = KeyBinding(
        virtualKeyCode: CGKeyCode(kVK_RightArrow),
        modifiers: [],
        displayName: "Freccia destra"
    )

    static let downArrow = KeyBinding(
        virtualKeyCode: CGKeyCode(kVK_DownArrow),
        modifiers: [],
        displayName: "Freccia giù"
    )

    static let space = KeyBinding(
        virtualKeyCode: CGKeyCode(kVK_Space),
        modifiers: [],
        displayName: "Spazio"
    )

    static let pageDown = KeyBinding(
        virtualKeyCode: CGKeyCode(kVK_PageDown),
        modifiers: [],
        displayName: "Page Down"
    )

    static let presets: [KeyBinding] = [.rightArrow, .downArrow, .space, .pageDown]
}
