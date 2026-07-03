import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        Group {
            if let targetTitle = appState.profileStore.profile.targetWindowTitle, !targetTitle.isEmpty {
                Text("Finestra: \(targetTitle)")
                    .font(.caption)
                    .lineLimit(1)
                    .disabled(true)
            }

            Button("Add") {
                appState.addRegion()
            }
            .disabled(appState.loopController.isRunning)

            if !appState.profileStore.profile.regions.isEmpty {
                Text("Regioni: \(regionSummary)")
                    .disabled(true)

                if !appState.loopController.isRunning && !appState.isSourceWindowFrontmost {
                    Text("Porta in primo piano il lettore per avviare")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .disabled(true)
                }

                Button(
                    appState.regionManager.isEditing
                        ? "Fine modifica regioni"
                        : "Modifica regioni"
                ) {
                    appState.toggleEditRegions()
                }
                .disabled(
                    appState.loopController.isRunning || !appState.isSourceWindowFrontmost
                )

                Button(
                    appState.regionManager.isVisionDebugVisible
                        ? "Nascondi box Vision"
                        : "Test OCR"
                ) {
                    appState.toggleVisionDebug()
                }
                .disabled(
                    appState.loopController.isRunning
                        || (!appState.regionManager.isVisionDebugVisible
                            && !appState.isSourceWindowFrontmost)
                )

                Button("Rimuovi ultima regione") {
                    appState.removeLastRegion()
                }
                .disabled(appState.loopController.isRunning)
            }

            Divider()

            Button("Avvia") {
                appState.start()
            }
            .disabled(!appState.canStart)

            Button("Stop") {
                appState.stop()
            }
            .disabled(!appState.loopController.isRunning)

            Divider()

            Text(appState.loopController.state.statusText)
                .disabled(true)

            if let path = appState.loopController.lastOutputPath {
                Text("Output: \(path)")
                    .font(.caption2)
                    .lineLimit(2)
                    .disabled(true)
            }

            Divider()

            if !appState.hasScreenRecording {
                Button("Abilita registrazione schermo...") {
                    appState.openScreenRecordingSettings()
                }
            }

            if !appState.hasAccessibility {
                Button("Abilita accessibilità...") {
                    appState.openAccessibilitySettings()
                }
            }

            if !appState.hasScreenRecording || !appState.hasAccessibility {
                Divider()
            }

            Button("Opzioni...") {
                AppDelegate.shared?.openOptions(profileStore: appState.profileStore)
            }

            Divider()

            Button("Esci") {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    private var regionSummary: String {
        appState.profileStore.profile.sortedRegions
            .map { "\($0.order)" }
            .joined(separator: ", ")
    }
}
