import SwiftUI

struct ControlPanelView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Button {
                    appState.start()
                } label: {
                    Image(systemName: "play.fill")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canStart)
                .help("Avvia scansione continua")

                Button {
                    appState.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canStop)
                .help("Interrompi e chiudi la sessione")

                Button {
                    appState.step()
                } label: {
                    Image(systemName: "forward.end.fill")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canStep)
                .help("Scansione step by step")

                Divider()
                    .frame(height: 18)

                Button {
                    appState.testOCR()
                } label: {
                    Image(systemName: "text.viewfinder")
                        .frame(width: 28, height: 22)
                }
                .disabled(!appState.canTestOCR)
                .help("Test OCR")

                Button {
                    appState.toggleVisionDebugBoxes()
                } label: {
                    Image(
                        systemName: appState.regionManager.isVisionDebugVisible
                            ? "eye.fill"
                            : "eye"
                    )
                    .frame(width: 28, height: 22)
                }
                .disabled(!appState.canToggleVisionBoxes)
                .help(
                    appState.regionManager.isVisionDebugVisible
                        ? "Nascondi box Vision"
                        : "Mostra box Vision"
                )
            }
            .controlSize(.large)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Altezza minima testo")
                        .font(.caption)
                    Spacer()
                    Text(minimumTextHeightLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Slider(
                    value: minimumTextHeightBinding,
                    in: 0...1,
                    step: 0.001
                )
                .controlSize(.small)
                .disabled(appState.loopController.isRunning)
                .help("Valori più bassi rilevano testo più piccolo")
            }

            Text(appState.loopController.state.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let path = appState.loopController.lastOutputPath {
                Text(path)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path)
            }
        }
        .padding(12)
        .frame(minWidth: 280)
    }

    private var minimumTextHeightLabel: String {
        String(format: "%.3f", appState.profileStore.profile.minimumTextHeight)
    }

    private var minimumTextHeightBinding: Binding<Double> {
        Binding(
            get: { appState.profileStore.profile.minimumTextHeight },
            set: {
                appState.profileStore.profile.minimumTextHeight =
                    ReaderProfile.clampedMinimumTextHeight($0)
            }
        )
    }
}

