import AppKit
import SwiftUI

struct OptionsView: View {
    @ObservedObject var profileStore: ProfileStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
                    Text("Attesa prima di scansionare")
                        .font(.caption)
                    Spacer()
                    TextField("", value: $profileStore.profile.scanDelaySeconds, format: .number)
                        .frame(width: 52)
                        .multilineTextAlignment(.trailing)
                        .controlSize(.small)
                    Text("sec")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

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

            VStack(alignment: .leading, spacing: 4) {
                Text("OCR")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Lingue (es. it-IT, en-US)", text: languagesBinding)
                    .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Output")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .top, spacing: 8) {
                    Text(profileStore.profile.outputDirectory.path)
                        .lineLimit(2)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Scegli...") { chooseOutputDirectory() }
                        .controlSize(.small)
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
