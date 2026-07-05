import AppKit
import SwiftUI

struct OptionsView: View {
    @ObservedObject var profileStore: ProfileStore
    var isRunning: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("OCR")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Altezza minima testo")
                        .font(.caption)
                    Spacer()
                    Text(minimumTextHeightLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                MacSlider(value: minimumTextHeightBinding, in: 0...1)
                    .frame(height: 18)
                    .disabled(isRunning)
                    .help("Valori più bassi rilevano testo più piccolo")
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Voltapagina")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Tasto voltapagina", selection: pageTurnKeyBinding) {
                    ForEach(KeyBinding.presets, id: \.self) { binding in
                        Text(binding.displayName).tag(binding)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Tempi")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("Attesa post-voltapagina")
                        .font(.caption)
                    Spacer()
                    TextField("", value: $profileStore.profile.pageTurnDelayMs, format: .number)
                        .frame(width: 52)
                        .multilineTextAlignment(.trailing)
                        .controlSize(.small)
                    Text("ms")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var minimumTextHeightLabel: String {
        String(format: "%.3f", profileStore.profile.minimumTextHeight)
    }

    private var minimumTextHeightBinding: Binding<Double> {
        Binding(
            get: { profileStore.profile.minimumTextHeight },
            set: {
                profileStore.profile.minimumTextHeight =
                    ReaderProfile.clampedMinimumTextHeight($0)
            }
        )
    }

    private var pageTurnKeyBinding: Binding<KeyBinding> {
        Binding(
            get: { profileStore.profile.pageTurnKey },
            set: { profileStore.profile.pageTurnKey = $0 }
        )
    }
}

/// AppKit slider avoids SwiftUI's double-track rendering on macOS.
private struct MacSlider: NSViewRepresentable {
    @Binding var value: Double
    var range: ClosedRange<Double>

    init(value: Binding<Double>, in range: ClosedRange<Double>) {
        _value = value
        self.range = range
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(value: $value)
    }

    func makeNSView(context: Context) -> NSSlider {
        let slider = NSSlider(
            value: value,
            minValue: range.lowerBound,
            maxValue: range.upperBound,
            target: context.coordinator,
            action: #selector(Coordinator.valueChanged(_:))
        )
        slider.isContinuous = true
        slider.controlSize = .small
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.value = $value
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        if abs(slider.doubleValue - value) > 0.000_001 {
            slider.doubleValue = value
        }
        slider.isEnabled = context.environment.isEnabled
    }

    final class Coordinator: NSObject {
        var value: Binding<Double>

        init(value: Binding<Double>) {
            self.value = value
        }

        @objc func valueChanged(_ sender: NSSlider) {
            value.wrappedValue = sender.doubleValue
        }
    }
}
