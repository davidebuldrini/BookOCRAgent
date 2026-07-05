import AppKit
import SwiftUI

struct ControlPanelView: View {
    @ObservedObject var appState: AppState
    @State private var showingOptions = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Button {
                        appState.toggleScan()
                    } label: {
                        Image(systemName: appState.loopController.isRunning ? "pause.fill" : "play.fill")
                            .frame(width: 28, height: 22)
                    }
                    .disabled(!appState.canToggleScan)
                    .help(
                        appState.loopController.isRunning
                            ? "Metti in pausa"
                            : "Avvia o riprendi scansione"
                    )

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
                            : "Scansiona e mostra box Vision"
                    )

                    Divider()
                        .frame(height: 18)

                    Button {
                        appState.scanTextSession.clear()
                    } label: {
                        Image(systemName: "xmark")
                            .frame(width: 28, height: 22)
                    }
                    .help("Clear")

                    Button {
                        appState.scanTextSession.saveToDisk(
                            suggestedName: appState.scanTextSuggestedSaveName
                        )
                    } label: {
                        Image(systemName: "internaldrive.fill")
                            .frame(width: 28, height: 22)
                    }
                    .help("Salva...")

                    Spacer()

                    if appState.scanTextSession.pageCount > 0 {
                        Text(pageCountLabel)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .controlSize(.large)

                Text(appState.loopController.state.statusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)

                if !appState.hasScreenRecording || !appState.hasAccessibility {
                    VStack(alignment: .leading, spacing: 6) {
                        if !appState.hasScreenRecording {
                            Button("Abilita registrazione schermo...") {
                                appState.openScreenRecordingSettings()
                            }
                            .controlSize(.small)
                        }

                        if !appState.hasAccessibility {
                            Button("Abilita accessibilità...") {
                                appState.openAccessibilitySettings()
                            }
                            .controlSize(.small)
                        }
                    }
                }

                HStack(spacing: 8) {
                    Button {
                        showingOptions.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(showingOptions ? "Nascondi opzioni" : "Opzioni")
                            Image(systemName: "chevron.down")
                                .rotationEffect(.degrees(showingOptions ? 180 : 0))
                                .font(.caption2)
                        }
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Esci") {
                        NSApplication.shared.terminate(nil)
                    }
                    .controlSize(.small)
                }

                if showingOptions {
                    Divider()
                    OptionsView(
                        profileStore: appState.profileStore,
                        isRunning: appState.loopController.isRunning
                    )
                }
            }
            .padding(12)

            Divider()

            AutoScrollTextEditor(
                text: Binding(
                    get: { appState.scanTextSession.text },
                    set: { appState.scanTextSession.text = $0 }
                ),
                pageCount: appState.scanTextSession.pageCount,
                isScanning: appState.loopController.isRunning
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(
            minWidth: ControlPanelPositionStore.minSize.width,
            minHeight: ControlPanelPositionStore.minSize.height
        )
    }

    private var pageCountLabel: String {
        appState.scanTextSession.pageCount == 1
            ? "1 pagina"
            : "\(appState.scanTextSession.pageCount) pagine"
    }
}
