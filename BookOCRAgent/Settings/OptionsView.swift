import AppKit
import SwiftUI

struct OptionsView: View {
    @ObservedObject var profileStore: ProfileStore
    var onClose: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section("Voltapagina") {
                Picker("Tasto voltapagina", selection: pageTurnKeyBinding) {
                    ForEach(KeyBinding.presets, id: \.self) { binding in
                        Text(binding.displayName).tag(binding)
                    }
                }
            }

            Section("Tempi") {
                HStack {
                    Text("Attesa prima di scansionare")
                    Spacer()
                    TextField("", value: $profileStore.profile.scanDelaySeconds, format: .number)
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("sec")
                }

                HStack {
                    Text("Attesa post-voltapagina")
                    Spacer()
                    TextField("", value: $profileStore.profile.pageTurnDelayMs, format: .number)
                        .frame(width: 60)
                        .multilineTextAlignment(.trailing)
                    Text("ms")
                }
            }

            Section("OCR") {
                TextField("Lingue (es. it-IT, en-US)", text: languagesBinding)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Sensibilità OCR")
                        Spacer()
                        Text(sensitivityLabel)
                            .foregroundStyle(.secondary)
                    }
                    Slider(
                        value: $profileStore.profile.ocrSensitivity,
                        in: 0...1,
                        step: 0.05
                    )
                    Text("Valori più alti rilevano testo più piccolo (frasi corte, note). Può rallentare l'OCR.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Output") {
                HStack {
                    Text(profileStore.profile.outputDirectory.path)
                        .lineLimit(2)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Scegli...") { chooseOutputDirectory() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 400)
        .navigationTitle("Opzioni")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Chiudi") {
                    if let onClose {
                        onClose()
                    } else {
                        dismiss()
                    }
                }
            }
        }
    }

    private var pageTurnKeyBinding: Binding<KeyBinding> {
        Binding(
            get: { profileStore.profile.pageTurnKey },
            set: { profileStore.profile.pageTurnKey = $0 }
        )
    }

    private var languagesBinding: Binding<String> {
        Binding(
            get: { profileStore.profile.ocrLanguages.joined(separator: ", ") },
            set: {
                profileStore.profile.ocrLanguages = $0
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
            }
        )
    }

    private var sensitivityLabel: String {
        let value = profileStore.profile.ocrSensitivity
        if value < 0.25 {
            return "Bassa"
        }
        if value <= 0.75 {
            return "Predefinita"
        }
        return "Alta"
    }

    private func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Seleziona"

        if panel.runModal() == .OK, let url = panel.url {
            profileStore.profile.outputDirectoryPath = url.path
        }
    }
}
